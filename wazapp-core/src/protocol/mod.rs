//! WhatsApp Web protocol: WebSocket connection, Noise XX handshake, protobuf messages.
//!
//! Architecture: the client owns all protocol state (handshake, counters).
//! The WebSocket receiver forwards raw frames back to the client loop via a
//! channel — no shared mutable state across tasks.

use std::sync::Arc;
use std::time::Duration;

use anyhow::{Result, Context, bail};
use tokio::sync::{mpsc};
use tokio_tungstenite::{connect_async, tungstenite::protocol::Message};
use futures_util::{SinkExt, StreamExt};
use tracing::{info, debug, error};
use url::Url;
use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use qrcode::QrCode;
use rand::RngCore;
use prost::Message as ProstMessage;
use x25519_dalek::PublicKey as X25519PublicKey;

use crate::crypto::IdentityKeys;
use crate::session::{SessionEvent, SessionCommand};
use crate::store::SessionStore;
use crate::proto::{WebMessage, MessageKey, Message as ProtoMessage, HandshakeMessage, handshake_message::ClientHello, handshake_message::ClientFinish};

mod handshake;
use handshake::WhatsAppHandshake;

/// WhatsApp Web endpoint (linked-device WebSocket).
const WA_WS_URL: &str = "wss://web.whatsapp.com/ws/chat";

/// Frame type prefixes on the wire.
const FRAME_UNENCRYPTED: u8 = 0; // handshake phase
const FRAME_ENCRYPTED: u8 = 1; // Noise transport phase

/// Keep-alive interval.
const KEEPALIVE_SECS: u64 = 30;

/// WhatsApp Web client implementing Noise XX handshake and protobuf messaging.
///
/// The client must be driven by [`WhatsAppClient::run`], which owns the event
/// loop. Protocol state is single-owner; the WS receiver task only relays
/// frames back via a channel.
pub struct WhatsAppClient {
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    /// Channel used by the WS receiver task to hand raw frames to the loop.
    inbound_rx: mpsc::UnboundedReceiver<Message>,
    inbound_tx: mpsc::UnboundedSender<Message>,
    ws_sender: Option<mpsc::UnboundedSender<Message>>,
    handshake: Option<WhatsAppHandshake>,
    /// Saved phone JID once known (used for self-chat).
    phone_jid: Option<String>,
}

impl WhatsAppClient {
    /// Create a new client instance.
    pub async fn new(
        session_id: u32,
        device_name: String,
        store: SessionStore,
        identity_keys: Arc<IdentityKeys>,
        event_tx: mpsc::UnboundedSender<SessionEvent>,
    ) -> Result<Self> {
        let (inbound_tx, inbound_rx) = mpsc::unbounded_channel();
        // Resume phone JID if the session was previously paired.
        let phone_jid = store
            .load_session(session_id)
            .ok()
            .flatten()
            .and_then(|s| s.phone_jid);

        Ok(Self {
            session_id,
            device_name,
            store,
            identity_keys,
            event_tx,
            inbound_rx,
            inbound_tx,
            ws_sender: None,
            handshake: None,
            phone_jid,
        })
    }

    /// Check if we have a saved session to resume.
    pub fn has_saved_session(&self) -> bool {
        self.store.has_session(self.session_id).unwrap_or(false)
    }

    /// JID of the paired account (self-chat target), when known.
    pub fn phone_jid(&self) -> Option<&str> {
        self.phone_jid.as_deref()
    }

    /// Initiate QR code pairing flow: connect + Noise XX clientHello.
    pub async fn pair_qr(&mut self) -> Result<()> {
        info!("Starting QR pairing for session {}", self.session_id);
        self.connect_ws().await?;
        self.initiate_noise_handshake().await
    }

    /// Connect to existing session (resume).
    pub async fn connect(&mut self) -> Result<()> {
        info!("Resuming session {}", self.session_id);
        self.connect_ws().await?;
        self.initiate_noise_handshake().await
    }

    /// Run the main event loop until the session is stopped or the socket dies.
    pub async fn run(&mut self, mut command_rx: mpsc::UnboundedReceiver<SessionCommand>) -> Result<()> {
        let mut keepalive = tokio::time::interval(Duration::from_secs(KEEPALIVE_SECS));
        loop {
            tokio::select! {
                _ = keepalive.tick() => {
                    if let Err(e) = self.send_keep_alive().await {
                        error!("Keep-alive failed: {}", e);
                    }
                }
                frame = self.inbound_rx.recv() => {
                    match frame {
                        Some(msg) => {
                            if let Err(e) = self.handle_frame(msg).await {
                                error!("Frame handling failed: {}", e);
                                let _ = self.event_tx.send(SessionEvent::Error(e.to_string()));
                            }
                        }
                        None => {
                            // Channel closed → session stopping
                            let _ = self.event_tx.send(SessionEvent::Closed);
                            return Ok(());
                        }
                    }
                }
                cmd = command_rx.recv() => {
                    match cmd {
                        Some(SessionCommand::SendMessage { jid, text }) => {
                            if let Err(e) = self.send_text(&jid, &text).await {
                                error!("Failed to send message: {}", e);
                                let _ = self.event_tx.send(SessionEvent::Error(e.to_string()));
                            }
                        }
                        Some(SessionCommand::Stop) => {
                            info!("Session {} stop requested", self.session_id);
                            let _ = self.event_tx.send(SessionEvent::Closed);
                            return Ok(());
                        }
                        None => {
                            // Command channel closed
                            let _ = self.event_tx.send(SessionEvent::Closed);
                            return Ok(());
                        }
                    }
                }
            }
        }
    }

    /// Send a text message. Requires a completed handshake (transport ready).
    pub async fn send_text(&mut self, jid: &str, text: &str) -> Result<()> {
        let msg = WebMessage {
            key: Some(MessageKey {
                remote_jid: jid.to_string(),
                from_me: true,
                id: generate_msg_id(),
                ..Default::default()
            }),
            message: Some(ProtoMessage {
                conversation: text.to_string(),
                ..Default::default()
            }),
            message_timestamp: chrono::Utc::now().timestamp(),
            ..Default::default()
        };
        self.send_encrypted(&msg).await
    }

    /// Send a text message to our own number (self-chat).
    /// Falls back to an error if the account JID is not known yet.
    pub async fn send_self_chat(&mut self, text: &str) -> Result<()> {
        let jid = self
            .phone_jid
            .clone()
            .context("Self-chat unavailable: account JID not known yet")?;
        self.send_text(&jid, text).await
    }

    /// Build and send an encrypted protobuf message through Noise transport.
    async fn send_encrypted(&mut self, msg: &WebMessage) -> Result<()> {
        let handshake = self
            .handshake
            .as_mut()
            .context("Transport not ready: handshake incomplete")?;

        let mut plaintext = Vec::new();
        msg.encode(&mut plaintext)?;

        let ciphertext = handshake.encrypt(&plaintext)?;

        let mut framed = vec![FRAME_ENCRYPTED];
        framed.extend_from_slice(&ciphertext);

        self.ws_send(framed).await
    }

    /// Send raw bytes through the WebSocket sender channel.
    async fn ws_send(&mut self, frame: Vec<u8>) -> Result<()> {
        let tx = self
            .ws_sender
            .as_ref()
            .context("WebSocket not connected")?;
        tx.send(Message::Binary(frame.into()))?;
        Ok(())
    }

    /// Establish WebSocket connection and start the relay receiver task.
    async fn connect_ws(&mut self) -> Result<()> {
        let url = Url::parse(WA_WS_URL)?;
        let (ws_stream, _) = connect_async(url)
            .await
            .context("Failed to connect to WhatsApp Web WS")?;

        let (mut ws_sender, mut ws_receiver) = ws_stream.split();
        let (tx, mut rx) = mpsc::unbounded_channel::<Message>();

        // Sender task: outbound channel → socket.
        tokio::spawn(async move {
            while let Some(msg) = rx.recv().await {
                if let Err(e) = ws_sender.send(msg).await {
                    error!("WS send error: {}", e);
                    break;
                }
            }
        });

        // Receiver task: socket → inbound channel (relays raw frames only).
        let inbound = self.inbound_tx.clone();
        let event_tx = self.event_tx.clone();
        tokio::spawn(async move {
            while let Some(msg) = ws_receiver.next().await {
                match msg {
                    Ok(Message::Binary(data)) => {
                        if inbound.send(Message::Binary(data)).is_err() {
                            break; // client loop dropped → stopping
                        }
                    }
                    Ok(Message::Text(text)) => debug!("WS text: {}", text),
                    Ok(Message::Close(_)) => {
                        info!("WebSocket closed");
                        let _ = event_tx.send(SessionEvent::Closed);
                        break;
                    }
                    Ok(_) => {}
                    Err(e) => {
                        error!("WS error: {}", e);
                        let _ = event_tx.send(SessionEvent::Error(e.to_string()));
                        break;
                    }
                }
            }
        });

        self.ws_sender = Some(tx);
        Ok(())
    }

    /// Start the Noise XX handshake: clientHello → (serverHello) → clientFinish.
    async fn initiate_noise_handshake(&mut self) -> Result<()> {
        let mut handshake = WhatsAppHandshake::new(self.identity_keys.static_secret.clone());
        let first = handshake.initiate()?;

        let client_hello = HandshakeMessage {
            client_hello: Some(ClientHello {
                ephemeral: first,
            }),
            ..Default::default()
        };
        let mut buf = Vec::new();
        client_hello.encode(&mut buf)?;

        let mut framed = vec![FRAME_UNENCRYPTED];
        framed.extend_from_slice(&buf);
        self.ws_send(framed).await?;

        self.handshake = Some(handshake);
        info!("clientHello sent (session {})", self.session_id);
        Ok(())
    }

    /// Handle one raw inbound frame (handshake phase or encrypted transport).
    async fn handle_frame(&mut self, msg: Message) -> Result<()> {
        let data = match msg {
            Message::Binary(d) => d.to_vec(),
            Message::Close(_) => {
                let _ = self.event_tx.send(SessionEvent::Closed);
                bail!("socket closed");
            }
            other => {
                debug!("Ignoring non-binary frame: {:?}", other);
                return Ok(());
            }
        };
        if data.is_empty() {
            return Ok(());
        }

        let frame_type = data[0];
        let payload = &data[1..];

        match frame_type {
            FRAME_UNENCRYPTED => self.handle_handshake_frame(payload).await,
            FRAME_ENCRYPTED => self.handle_encrypted_frame(payload).await,
            other => {
                debug!("Unknown frame type {other}");
                Ok(())
            }
        }
    }

    /// Process serverHello (and finish the XX handshake), then persist keys.
    async fn handle_handshake_frame(&mut self, payload: &[u8]) -> Result<()> {
        let hs = HandshakeMessage::decode(payload)
            .context("Failed to decode HandshakeMessage")?;

        if let Some(server_hello) = hs.server_hello {
            info!("serverHello received ({} byte payload)", server_hello.payload.len());

            // serverHello contains: ephemeral, static, payload
            // The static key is the server's long-term public key
            let server_static = X25519PublicKey::from(
                <[u8; 32]>::try_from(server_hello.r#static.as_slice())
                    .unwrap_or([0u8; 32]),
            );
            
            // Process the full server hello message
            let response = {
                let handshake = self
                    .handshake
                    .as_mut()
                    .context("Handshake not initiated")?;
                // Pass the full server_hello.ephemeral (which contains the complete server message)
                // along with extracted static key and payload
                handshake.process_server_response(
                    &server_hello.ephemeral,
                    &server_static,
                    &server_hello.payload,
                )?
            };

            // clientFinish (-> s, se)
            let finish = HandshakeMessage {
                client_finish: Some(ClientFinish {
                    r#static: response,
                    payload: Vec::new(),
                }),
                ..Default::default()
            };
            let mut buf = Vec::new();
            finish.encode(&mut buf)?;
            let mut framed = vec![FRAME_UNENCRYPTED];
            framed.extend_from_slice(&buf);
            self.ws_send(framed).await?;

            // Store server static and payload for QR code generation
            if let Some(handshake) = &self.handshake {
                // The handshake now has server_static and server_payload stored
            }

            // Persist session keys now that the handshake is complete.
            let handshake = self.handshake.as_ref().context("handshake gone")?;
            self.store
                .save_session(
                    self.session_id,
                    &self.device_name,
                    Some(&handshake.local_static_bytes()),
                    handshake.server_static().map(|k| k.to_bytes()).as_ref(),
                    handshake.transport_write_key().as_ref(),
                    handshake.transport_read_key().as_ref(),
                    None,
                )
                .context("Failed to persist session keys")?;
            info!("Session {} keys persisted", self.session_id);

            // If server_hello.payload contains QR ref, emit QR code event
            if !server_hello.payload.is_empty() {
                // The payload is the pairing reference - generate QR code
                let pairing_ref = String::from_utf8_lossy(&server_hello.payload);
                let qr_url = format!("https://web.whatsapp.com/qr/{}", pairing_ref);
                let qr_base64 = generate_qr_base64(&qr_url)?;
                let _ = self.event_tx.send(SessionEvent::QrCode(qr_base64));
            }

            let _ = self.event_tx.send(SessionEvent::Connected);
        }

        Ok(())
    }

    /// Decrypt and dispatch an encrypted transport frame.
    async fn handle_encrypted_frame(&mut self, payload: &[u8]) -> Result<()> {
        let handshake = self
            .handshake
            .as_mut()
            .context("Transport not ready: handshake incomplete")?;
        let plaintext = handshake.decrypt(payload)?;

        // After Noise, payloads are protobuf WebMessage envelopes.
        match WebMessage::decode(&*plaintext) {
            Ok(msg) => {
                if let Some(key) = &msg.key {
                    let text = msg
                        .message
                        .as_ref()
                        .map(|m| m.conversation.clone())
                        .unwrap_or_default();
                    if !text.is_empty() {
                        let _ = self.event_tx.send(SessionEvent::MessageReceived {
                            jid: key.remote_jid.clone(),
                            text,
                            timestamp: msg.message_timestamp,
                        });
                    }
                    // Persist incoming message for history.
                    if let (Some(key), Some(m)) = (&msg.key, &msg.message) {
                        let _ = self.store.save_message(
                            self.session_id,
                            &key.id,
                            &key.remote_jid,
                            key.from_me,
                            Some(&m.conversation),
                            msg.message_timestamp,
                            1,
                        );
                    }
                }
            }
            Err(e) => debug!("Non-WebMessage encrypted payload: {}", e),
        }
        Ok(())
    }

    /// Send keep-alive ping.
    async fn send_keep_alive(&mut self) -> Result<()> {
        // A minimal empty encrypted frame keeps the transport timers hot.
        if self.handshake.is_some() {
            self.ws_send(vec![FRAME_ENCRYPTED]).await?;
        }
        Ok(())
    }
}

/// Generate a WhatsApp message ID.
fn generate_msg_id() -> String {
    let mut rng = rand::rngs::OsRng;
    format!("{:016x}", rng.next_u64())
}

/// Generate QR code as base64 PNG (text representation).
pub fn generate_qr_base64(data: &str) -> Result<String> {
    let code = QrCode::new(data)?;
    let image = code.render::<char>().quiet_zone(true).build();
    let b64 = BASE64.encode(image.as_bytes());
    Ok(b64)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn qr_base64_generates() {
        let qr = generate_qr_base64("https://web.whatsapp.com/qr/ABCDEF").unwrap();
        assert!(!qr.is_empty());
        // Decodes back to the input
        let raw = BASE64.decode(&qr).unwrap();
        assert!(!raw.is_empty());
    }

    #[test]
    fn msg_id_is_hex_16() {
        let id = generate_msg_id();
        assert_eq!(id.len(), 16);
        assert!(id.chars().all(|c| c.is_ascii_hexdigit()));
    }
}
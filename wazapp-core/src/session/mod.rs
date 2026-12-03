//! Session management: lifecycle, WebSocket connection, event loop.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::ffi::CString;

use anyhow::Result;
use tokio::sync::mpsc;
use tracing::{info, error};

use crate::protocol::{WhatsAppClient};
use crate::store::SessionStore;
use crate::crypto::IdentityKeys;

/// Events sent from the protocol layer to the FFI callback.
#[derive(Debug, Clone)]
pub enum SessionEvent {
    /// QR code ready for pairing (base64 PNG)
    QrCode(String),
    /// Successfully connected and authenticated
    Connected,
    /// Received a message (jid, text, timestamp)
    MessageReceived { jid: String, text: String, timestamp: i64 },
    /// Connection error
    Error(String),
    /// Session closed
    Closed,
}

/// Command sent to the session task.
#[derive(Debug)]
pub enum SessionCommand {
    SendMessage { jid: String, text: String },
    Stop,
}

/// Internal session state
pub struct SessionInner {
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    command_tx: mpsc::UnboundedSender<SessionCommand>,
    _handle: tokio::task::JoinHandle<()>,
}

/// Manages multiple WhatsApp sessions.
pub struct SessionManager {
    pub sessions: Mutex<HashMap<u32, SessionInner>>,
    pub next_id: Mutex<u32>,
    pub store: SessionStore,
    pub identity_keys: Arc<IdentityKeys>,
}

impl SessionManager {
    pub fn new() -> Result<Self> {
        let store = SessionStore::open()?;
        let identity_keys = IdentityKeys::load_or_generate(&store)?;

        Ok(Self {
            sessions: Mutex::new(HashMap::new()),
            next_id: Mutex::new(1),
            store,
            identity_keys,
        })
    }

    /// Start a new session or resume existing one.
    pub fn start_session(
        &self,
        device_name: String,
        callback: extern "C" fn(u32, i32, *const libc::c_char),
    ) -> Result<u32> {
        let mut next_id = self.next_id.lock().unwrap();
        let session_id = *next_id;
        *next_id += 1;
        drop(next_id);

        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<SessionEvent>();
        let (command_tx, command_rx) = mpsc::unbounded_channel::<SessionCommand>();
        let store = self.store.clone();
        let identity_keys = self.identity_keys.clone();
        let callback_ptr = callback as usize;

        // Clone event_tx for the session task
        let event_tx_for_session = event_tx.clone();

        // Spawn the session task
        let handle = tokio::spawn(async move {
            if let Err(e) = run_session(session_id, device_name, store, identity_keys, event_tx_for_session, command_rx).await {
                error!("Session {} error: {}", session_id, e);
            }
        });

        // Store session
        self.sessions.lock().unwrap().insert(session_id, SessionInner {
            event_tx,
            command_tx,
            _handle: handle,
        });

        // Spawn event dispatcher to call FFI callback
        let session_id_for_callback = session_id;
        tokio::spawn(async move {
            while let Some(event) = event_rx.recv().await {
                let (event_code, payload) = match event {
                    SessionEvent::QrCode(b64) => (1u32, b64),
                    SessionEvent::Connected => (2u32, String::new()),
                    SessionEvent::MessageReceived { jid, text, timestamp } => {
                        let payload = format!("{}|{}|{}", jid, text, timestamp);
                        (3u32, payload)
                    }
                    SessionEvent::Error(msg) => (4u32, msg),
                    SessionEvent::Closed => (5u32, String::new()),
                };

                // Call FFI callback (unsafe: callback must be valid C function)
                let c_payload = CString::new(payload).unwrap_or_default();
                unsafe {
                    let cb: extern "C" fn(u32, i32, *const libc::c_char) =
                        std::mem::transmute(callback_ptr);
                    cb(event_code, session_id_for_callback as i32, c_payload.as_ptr());
                }
            }
        });

        info!("Started session {}", session_id);
        Ok(session_id)
    }

    /// Send a text message.
    pub fn send_message(&self, session_id: u32, jid: &str, text: &str) -> Result<()> {
        let sessions = self.sessions.lock().unwrap();
        if let Some(session) = sessions.get(&session_id) {
            session.command_tx.send(SessionCommand::SendMessage {
                jid: jid.to_string(),
                text: text.to_string(),
            })?;
            Ok(())
        } else {
            anyhow::bail!("Session not found")
        }
    }

    /// Stop a session.
    pub fn stop_session(&self, session_id: u32) -> Result<()> {
        let mut sessions = self.sessions.lock().unwrap();
        if let Some(session) = sessions.remove(&session_id) {
            let _ = session.command_tx.send(SessionCommand::Stop);
            let _ = session.event_tx.send(SessionEvent::Closed);
            info!("Stopped session {}", session_id);
            Ok(())
        } else {
            anyhow::bail!("Session not found")
        }
    }

    /// Resume a saved session by ID.
    pub fn resume_session(
        &self,
        session_id: u32,
        device_name: String,
        callback: extern "C" fn(u32, i32, *const libc::c_char),
    ) -> Result<u32> {
        // Verify session exists in store
        if !self.store.has_session(session_id)? {
            anyhow::bail!("Session {} not found in store", session_id);
        }

        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<SessionEvent>();
        let (command_tx, command_rx) = mpsc::unbounded_channel::<SessionCommand>();
        let store = self.store.clone();
        let identity_keys = self.identity_keys.clone();
        let callback_ptr = callback as usize;

        let event_tx_for_session = event_tx.clone();

        // Spawn the session task with resume logic
        let handle = tokio::spawn(async move {
            if let Err(e) = run_session_resume(session_id, device_name, store, identity_keys, event_tx_for_session, command_rx).await {
                error!("Resume session {} error: {}", session_id, e);
            }
        });

        // Store session
        self.sessions.lock().unwrap().insert(session_id, SessionInner {
            event_tx,
            command_tx,
            _handle: handle,
        });

        // Spawn event dispatcher
        let session_id_for_callback = session_id;
        tokio::spawn(async move {
            while let Some(event) = event_rx.recv().await {
                let (event_code, payload) = match event {
                    SessionEvent::QrCode(b64) => (1u32, b64),
                    SessionEvent::Connected => (2u32, String::new()),
                    SessionEvent::MessageReceived { jid, text, timestamp } => {
                        let payload = format!("{}|{}|{}", jid, text, timestamp);
                        (3u32, payload)
                    }
                    SessionEvent::Error(msg) => (4u32, msg),
                    SessionEvent::Closed => (5u32, String::new()),
                };

                let c_payload = CString::new(payload).unwrap_or_default();
                unsafe {
                    let cb: extern "C" fn(u32, i32, *const libc::c_char) =
                        std::mem::transmute(callback_ptr);
                    cb(event_code, session_id_for_callback as i32, c_payload.as_ptr());
                }
            }
        });

        info!("Resuming session {}", session_id);
        Ok(session_id)
    }
}

/// Run a single WhatsApp Web session.
async fn run_session(
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    command_rx: mpsc::UnboundedReceiver<SessionCommand>,
) -> Result<()> {
    info!("Running session {}", session_id);

    // Try to load existing session from store
    let mut client = WhatsAppClient::new(
        session_id,
        device_name,
        store,
        identity_keys,
        event_tx.clone(),
    ).await?;

    // If we have saved credentials, try to resume; otherwise show QR
    if client.has_saved_session() {
        info!("Resuming saved session for {}", session_id);
        client.connect().await?;
    } else {
        info!("No saved session, initiating QR pairing for {}", session_id);
        client.pair_qr().await?;
    }

    // Run client with command handling
    let run_result = client.run(command_rx).await;

    let _ = event_tx.send(SessionEvent::Closed);
    run_result
}

/// Run a session with explicit resume (for wz_resume_session).
async fn run_session_resume(
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    command_rx: mpsc::UnboundedReceiver<SessionCommand>,
) -> Result<()> {
    info!("Running resume session {}", session_id);

    // Try to load existing session from store - MUST have saved data
    let mut client = WhatsAppClient::new(
        session_id,
        device_name,
        store,
        identity_keys,
        event_tx.clone(),
    ).await?;

    // Force resume - load saved session keys
    if client.has_saved_session() {
        info!("Resuming saved session for {}", session_id);
        client.connect().await?;
    } else {
        anyhow::bail!("No saved session data to resume");
    }

    // Run client with command handling
    let run_result = client.run(command_rx).await;

    let _ = event_tx.send(SessionEvent::Closed);
    run_result
}
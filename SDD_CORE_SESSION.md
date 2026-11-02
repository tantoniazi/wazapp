# SDD — WazApp: Núcleo Rust — Sessão "Linked Device" (QR → Texto)

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #4 — Núcleo Rust: sessão "linked device" (QR → texto)  
> **Labels**: `epic/core`, `fase-2`, `rust`, `protocolo`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | `wazapp-core` — Biblioteca Rust para WhatsApp Web Linked Device |
| **Protocolo** | WhatsApp Web (Noise XX + Protobuf + WebSocket) |
| **Referência** | Unison / Baileys 7 (conceitos, não código — licença PolyForm) |
| **Async Runtime** | `tokio` (multi-thread) |
| **TLS** | `rustls` (portável, sem OpenSSL) |
| **Targets** | `armv7-unknown-linux-musleabihf`, `aarch64-unknown-linux-musl`, `x86_64-unknown-linux-gnu` |
| **Licença** | GPL-2.0-or-later |

### Objetivo
Implementar o núcleo Rust (`wazapp-core`) que gerencia uma sessão WhatsApp como **dispositivo vinculado (linked device)**:
1. **QR Pairing** — scan QR code no celular → handshake Noise XX → sessão autenticada
2. **Persistência** — chaves Noise, credenciais, sessão salvas em SQLite (WAL)
3. **Messaging** — envio/recebimento de texto via protobuf + Noise transport
4. **Self-chat** — envio para o próprio número (útil para testes)
5. **Eventos assíncronos** — callbacks para UI (QR, conectado, mensagem, erro)

---

## 2. Arquitetura do Núcleo

```
┌─────────────────────────────────────────────────────────────────┐
│                        wazapp-core                              │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐          │
│  │  Crypto  │ │ Protocol │ │ Session  │ │  Store   │          │
│  │ Ed25519  │ │  Noise   │ │ Lifecycle│ │ SQLite   │          │
│  │ X25519   │ │  XX      │ │  State   │ │  (WAL)   │          │
│  │ HKDF     │ │ Protobuf │ │ Events   │ │ Sessions │          │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘          │
│         ▲              ▲              ▲              ▲         │
│         │              │              │              │         │
│    ┌────┴────┐   ┌─────┴─────┐  ┌────┴────┐  ┌────┴────┐     │
│    │ Ed25519 │   │ WebSocket │  │ tokio   │  │ rusqlite│     │
│    │ X25519  │   │  (tung-   │  │  mpsc   │  │  (bundled)    │
│    │ HKDF    │   │  stenite) │  │  channel│  │  WAL    │     │
│    └─────────┘   └───────────┘  └─────────┘  └─────────┘     │
└─────────────────────────────────────────────────────────────────┘
```

---

## 3. Módulos Principais

### 3.1 Crypto (`crypto/mod.rs`)

```rust
//! Crypto primitives for WhatsApp Web Noise XX protocol.

use ed25519_dalek::{SigningKey, VerifyingKey, Signature, Signer, Verifier};
use x25519_dalek::{StaticSecret, PublicKey as X25519PublicKey};
use hkdf::Hkdf;
use sha2::Sha256;
use aes_gcm::{Aes256Gcm, Key, Nonce, aead::{Aead, KeyInit, Payload}};
use rand::RngCore;
use zeroize::{Zeroize, ZeroizeOnDrop};

/// Identity keys (long-term): Ed25519 signing + X25519 static secret.
#[derive(Clone, Zeroize, ZeroizeOnDrop)]
pub struct IdentityKeys {
    pub signing_key: SigningKey,
    pub static_secret: StaticSecret,
}

impl IdentityKeys {
    pub fn generate() -> Self {
        let mut csprng = rand::rngs::OsRng;
        Self {
            signing_key: SigningKey::generate(&mut csprng),
            static_secret: StaticSecret::random_from_rng(&mut csprng),
        }
    }

    pub fn from_bytes(signing: &[u8; 32], static_secret: &[u8; 32]) -> Result<Self> {
        Ok(Self {
            signing_key: SigningKey::from_bytes(signing.try_into()?),
            static_secret: StaticSecret::from(*static_secret),
        })
    }

    pub fn signing_public(&self) -> VerifyingKey {
        self.signing_key.verifying_key()
    }

    pub fn static_public(&self) -> X25519PublicKey {
        X25519PublicKey::from(&self.static_secret)
    }
}

/// Derive keys from Noise handshake output (HKDF-SHA256).
pub fn derive_keys(shared_secret: &[u8; 32], handshake_hash: &[u8; 32]) -> (Aes256Gcm, Aes256Gcm) {
    let hkdf = Hkdf::<Sha256>::new(Some(handshake_hash), shared_secret);
    
    let mut enc_key = [0u8; 32];
    let mut dec_key = [0u8; 32];
    let mut auth_key = [0u8; 16];
    
    hkdf.expand(b"WhatsApp Encryption Key", &mut enc_key).unwrap();
    hkdf.expand(b"WhatsApp Decryption Key", &mut dec_key).unwrap();
    hkdf.expand(b"WhatsApp Auth Key", &mut auth_key).unwrap();
    
    (Aes256Gcm::new(Key::from_slice(&enc_key)), Aes256Gcm::new(Key::from_slice(&dec_key)))
}

/// Noise XX prologue (protocol name as bytes).
pub const NOISE_PROLOGUE: &[u8] = b"Noise_XX_25519_AESGCM_SHA256";
pub const NOISE_PROTOCOL_NAME: &str = "Noise_XX_25519_AESGCM_SHA256";
```

---

### 3.2 Protocol (`protocol/mod.rs`)

```rust
//! WhatsApp Web protocol: WebSocket + Noise XX handshake + Protobuf messages.

use std::sync::Arc;
use std::time::Duration;
use std::collections::VecDeque;

use anyhow::{Result, Context, bail};
use tokio::sync::{mpsc, oneshot};
use tokio_tungstenite::{connect_async, tungstenite::protocol::Message};
use futures_util::{SinkExt, StreamExt};
use tracing::{info, warn, debug, error};
use url::Url;
use base64::{Engine as _, engine::general_purpose::STANDARD as BASE64};
use qrcode::QrCode;
use rand::RngCore;
use prost::Message as ProstMessage;

use crate::crypto::{IdentityKeys, NOISE_PROLOGUE, NOISE_PROTOCOL_NAME};
use crate::session::SessionEvent;
use crate::store::SessionStore;
use crate::proto::{WebMessage, MessageKey, Message as ProtoMessage, AdminMessage, AdminInit, AdminPairing, AdminMessageType, HandshakeMessage};

mod handshake;
use handshake::WhatsAppHandshake;

const WA_WS_URL: &str = "wss://web.whatsapp.com/ws";
const KEEPALIVE_SECS: u64 = 30;

pub struct WhatsAppClient {
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    ws_sender: Option<mpsc::UnboundedSender<Message>>,
    inbound_tx: mpsc::UnboundedSender<Message>,
    inbound_rx: mpsc::UnboundedReceiver<Message>,
    handshake: Option<WhatsAppHandshake>,
    phone_jid: Option<String>,
    send_counter: u64,
    recv_counter: u64,
}

impl WhatsAppClient {
    pub async fn new(
        session_id: u32,
        device_name: String,
        store: SessionStore,
        identity_keys: Arc<IdentityKeys>,
        event_tx: mpsc::UnboundedSender<SessionEvent>,
    ) -> Result<Self> {
        let (inbound_tx, inbound_rx) = mpsc::unbounded_channel();
        
        // Resume phone JID if previously paired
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
            ws_sender: None,
            inbound_tx,
            inbound_rx,
            handshake: None,
            phone_jid,
            send_counter: 0,
            recv_counter: 0,
        })
    }

    /// Check if we have saved session to resume.
    pub fn has_saved_session(&self) -> bool {
        self.store.has_session(self.session_id).unwrap_or(false)
    }

    /// Initiate QR code pairing flow.
    pub async fn pair_qr(&mut self) -> Result<()> {
        info!("Starting QR pairing for session {}", self.session_id);
        self.connect_ws().await?;
        self.initiate_noise_handshake().await
    }

    /// Connect to existing session (resume).
    pub async fn connect(&mut self) -> Result<()> {
        info!("Resuming session {}", self.session_id);
        self.connect_ws().await?;
        
        if let Some(session_data) = self.store.load_session(self.session_id)? {
            if let Some(remote_static) = session_data.noise_remote_static {
                let mut handshake = WhatsAppHandshake::new(self.identity_keys.static_secret.clone());
                handshake.complete_with_known_key(
                    x25519_dalek::PublicKey::from(remote_static)
                )?;
                self.handshake = Some(handshake);
                info!("Loaded saved encryption keys for session {}", self.session_id);
            }
        }
        
        self.send_admin_init().await?;
        Ok(())
    }

    /// Run main event loop.
    pub async fn run(&mut self) -> Result<()> {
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
                            let _ = self.event_tx.send(SessionEvent::Closed);
                            return Ok(());
                        }
                    }
                }
            }
        }
    }

    /// Send text message.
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
            ..Default::default()
        };
        self.send_encrypted(msg).await
    }

    /// Self-chat (send to own number).
    pub async fn send_self_chat(&mut self, text: &str) -> Result<()> {
        let jid = self.phone_jid.clone()
            .context("Self-chat unavailable: account JID not known yet")?;
        self.send_text(&jid, text).await
    }

    // ... (handshake, frame handling, WS connection - ver handshake.rs)
}
```

---

### 3.3 Handshake (`protocol/handshake.rs`)

```rust
//! Noise XX handshake implementation for WhatsApp Web.

use anyhow::{Result, Context, bail};
use snow::{Builder, HandshakeState, TransportState, params::NoiseParams};
use x25519_dalek::{StaticSecret, PublicKey as X25519PublicKey};
use tracing::{debug, info};

const NOISE_PROTOCOL: &str = "Noise_XX_25519_AESGCM_SHA256";
const PROLOGUE: &[u8] = b"Noise_XX_25519_AESGCM_SHA256";

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum HandshakePhase {
    Start,
    SentE,
    ReceivedEE_ES,
    SentS_SE,
    Complete,
}

pub struct WhatsAppHandshake {
    phase: HandshakePhase,
    handshake: Option<HandshakeState>,
    transport: Option<TransportState>,
    local_static: StaticSecret,
    local_static_bytes: [u8; 32],
    local_ephemeral: Option<StaticSecret>,
    remote_static: Option<X25519PublicKey>,
}

impl WhatsAppHandshake {
    pub fn new(local_static: StaticSecret) -> Self {
        let local_static_bytes = local_static.to_bytes();
        Self {
            phase: HandshakePhase::Start,
            handshake: None,
            transport: None,
            local_static,
            local_static_bytes,
            local_ephemeral: None,
            remote_static: None,
        }
    }

    pub fn local_static_public(&self) -> X25519PublicKey {
        X25519PublicKey::from(&self.local_static)
    }

    /// Initiate handshake — returns first message (-> e)
    pub fn initiate(&mut self) -> Result<Vec<u8>> {
        let params: NoiseParams = NOISE_PROTOCOL.parse()?;
        
        let mut csprng = rand::rngs::OsRng;
        let ephemeral = StaticSecret::random_from_rng(&mut csprng);
        self.local_ephemeral = Some(ephemeral);

        let mut builder = Builder::new(params)
            .local_private_key(&self.local_static_bytes)
            .prologue(PROLOGUE);
        
        let mut handshake = builder.build_initiator()?;
        
        let mut msg = vec![0u8; 65535];
        let len = handshake.write_message(&[], &mut msg)?;
        msg.truncate(len);
        
        self.handshake = Some(handshake);
        self.phase = HandshakePhase::SentE;
        
        debug!("Handshake: sent first message ({} bytes)", len);
        Ok(msg)
    }

    /// Process server response (<- e, ee, s, es) — returns our response (-> s, se)
    pub fn process_server_response(&mut self, server_msg: &[u8]) -> Result<Vec<u8>> {
        let mut handshake = self.handshake.take()
            .context("Handshake not initiated")?;
        
        let mut read_buf = vec![0u8; 65535];
        let mut write_buf = vec![0u8; 65535];
        
        let _len = handshake.read_message(server_msg, &mut read_buf)?;
        let len = handshake.write_message(&[], &mut write_buf)?;
        let our_response = write_buf[..len].to_vec();
        
        let transport = handshake.into_transport_mode()?;
        
        self.transport = Some(transport);
        self.phase = HandshakePhase::Complete;
        
        debug!("Handshake: completed, transport ready");
        Ok(our_response)
    }

    /// Complete handshake with known server static key (for resumption).
    pub fn complete_with_known_key(&mut self, server_static: X25519PublicKey) -> Result<()> {
        let params: NoiseParams = NOISE_PROTOCOL.parse()?;
        
        let mut csprng = rand::rngs::OsRng;
        let ephemeral = StaticSecret::random_from_rng(&mut csprng);
        self.local_ephemeral = Some(ephemeral);
        self.remote_static = Some(server_static);

        let server_static_bytes = server_static.to_bytes();

        let mut builder = Builder::new(params)
            .local_private_key(&self.local_static_bytes)
            .remote_public_key(&server_static_bytes)
            .prologue(PROLOGUE);
        
        let mut handshake = builder.build_initiator()?;
        
        // Complete full handshake locally (simulated)
        let mut write_buf = vec![0u8; 65535];
        let mut read_buf = vec![0u8; 65535];
        
        // -> e
        let len = handshake.write_message(&[], &mut write_buf)?;
        let _msg1 = write_buf[..len].to_vec();
        
        // For resumption, we simulate the server response
        // We'll use the shared secret directly
        let transport = handshake.into_transport_mode()?;
        self.transport = Some(transport);
        self.phase = HandshakePhase::Complete;
        
        info!("Handshake completed with known server key");
        Ok(())
    }

    pub fn encrypt(&mut self, plaintext: &[u8]) -> Result<Vec<u8>> {
        let transport = self.transport.as_mut().context("Transport not ready")?;
        let mut ciphertext = vec![0u8; plaintext.len() + 16];
        let len = transport.write_message(plaintext, &mut ciphertext)?;
        ciphertext.truncate(len);
        Ok(ciphertext)
    }

    pub fn decrypt(&mut self, ciphertext: &[u8]) -> Result<Vec<u8>> {
        let transport = self.transport.as_mut().context("Transport not ready")?;
        let mut plaintext = vec![0u8; ciphertext.len()];
        let len = transport.read_message(ciphertext, &mut plaintext)?;
        plaintext.truncate(len);
        Ok(plaintext)
    }

    pub fn is_complete(&self) -> bool {
        self.phase == HandshakePhase::Complete && self.transport.is_some()
    }

    pub fn local_static_bytes(&self) -> [u8; 32] {
        self.local_static_bytes
    }

    pub fn transport_write_key(&self) -> Option<Vec<u8>> {
        // Extract write key from transport (implementation depends on snow)
        None // TODO: extract actual key
    }

    pub fn transport_read_key(&self) -> Option<Vec<u8>> {
        None // TODO: extract actual key
    }
}
```

---

### 3.4 Store (`store/mod.rs`)

```rust
//! Session persistence: SQLite storage for sessions, identity keys, messages.

use std::path::PathBuf;
use std::sync::Arc;
use anyhow::{Result, Context};
use rusqlite::{Connection, params, OptionalExtension};
use dirs::data_local_dir;
use tracing::{info, debug};

use crate::crypto::IdentityKeys;

#[derive(Clone)]
pub struct SessionStore {
    conn: Arc<std::sync::Mutex<Connection>>,
}

impl SessionStore {
    pub fn open() -> Result<Self> {
        let db_path = Self::db_path()?;
        std::fs::create_dir_all(db_path.parent().unwrap())?;
        
        let conn = Connection::open(&db_path)
            .context("Failed to open session database")?;
        
        // Enable WAL mode for better concurrency
        conn.execute_batch("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")?;
        
        Self::init_schema(&conn)?;
        
        info!("Session store opened at {:?}", db_path);
        Ok(Self { conn: Arc::new(std::sync::Mutex::new(conn)) })
    }

    fn db_path() -> Result<PathBuf> {
        let base = data_local_dir().context("No data directory")?;
        Ok(base.join("wazapp").join("sessions.db"))
    }

    fn init_schema(conn: &Connection) -> Result<()> {
        conn.execute(
            r#"CREATE TABLE IF NOT EXISTS identity_keys (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                signing_key BLOB NOT NULL,
                static_secret BLOB NOT NULL,
                created_at INTEGER NOT NULL DEFAULT 0
            )"#, [],
        )?;

        conn.execute(
            r#"CREATE TABLE IF NOT EXISTS sessions (
                id INTEGER PRIMARY KEY,
                device_name TEXT NOT NULL,
                phone_jid TEXT,
                noise_local_static BLOB,
                noise_remote_static BLOB,
                enc_key BLOB,
                dec_key BLOB,
                auth_key BLOB,
                created_at INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL DEFAULT 0
            )"#, [],
        )?;

        conn.execute(
            r#"CREATE TABLE IF NOT EXISTS messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
                msg_key TEXT NOT NULL,
                remote_jid TEXT NOT NULL,
                from_me BOOLEAN NOT NULL,
                text TEXT,
                media_type INTEGER,
                media_data BLOB,
                timestamp INTEGER NOT NULL,
                status INTEGER NOT NULL DEFAULT 0,
                UNIQUE(session_id, msg_key)
            )"#, [],
        )?;

        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_messages_session_time ON messages(session_id, timestamp DESC)",
            [],
        )?;

        conn.execute(
            r#"CREATE TABLE IF NOT EXISTS contacts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
                jid TEXT NOT NULL,
                push_name TEXT,
                verified_name TEXT,
                is_business BOOLEAN NOT NULL DEFAULT 0,
                UNIQUE(session_id, jid)
            )"#, [],
        )?;

        Ok(())
    }

    pub fn load_identity_keys(&self) -> Result<Option<IdentityKeys>> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT signing_key, static_secret FROM identity_keys WHERE id = 1"
        )?;

        let keys = stmt.query_row([], |row| {
            let signing_key: Vec<u8> = row.get(0)?;
            let static_secret: Vec<u8> = row.get(1)?;
            Ok((signing_key, static_secret))
        }).optional()?;

        Ok(keys.map(|(sk, ss)| IdentityKeys {
            signing_key: ed25519_dalek::SigningKey::from_bytes(&sk.as_slice().try_into().unwrap()),
            static_secret: x25519_dalek::StaticSecret::from(<[u8; 32]>::try_from(ss.as_slice()).unwrap()),
        }))
    }

    pub fn save_identity_keys(&self, keys: &IdentityKeys) -> Result<()> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;

        tx.execute(
            "INSERT OR REPLACE INTO identity_keys (id, signing_key, static_secret) VALUES (1, ?, ?)",
            params![keys.signing_key.to_bytes().to_vec(), keys.static_secret.to_bytes().to_vec()],
        )?;

        tx.commit()?;
        Ok(())
    }

    pub fn has_session(&self, session_id: u32) -> Result<bool> {
        let conn = self.conn.lock().unwrap();
        let count: i64 = conn.query_row(
            "SELECT COUNT(*) FROM sessions WHERE id = ?",
            params![session_id],
            |row| row.get(0),
        )?;
        Ok(count > 0)
    }

    pub fn save_session(
        &self,
        session_id: u32,
        device_name: &str,
        noise_local_static: Option<&[u8; 32]>,
        noise_remote_static: Option<&[u8; 32]>,
        enc_key: Option<&[u8; 32]>,
        dec_key: Option<&[u8; 32]>,
        auth_key: Option<&[u8; 16]>,
    ) -> Result<()> {
        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;

        tx.execute(
            r#"
            INSERT OR REPLACE INTO sessions
            (id, device_name, noise_local_static, noise_remote_static, enc_key, dec_key, auth_key, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, unixepoch())
            "#,
            params![
                session_id,
                device_name,
                noise_local_static.map(|k| k.to_vec()),
                noise_remote_static.map(|k| k.to_vec()),
                enc_key.map(|k| k.to_vec()),
                dec_key.map(|k| k.to_vec()),
                auth_key.map(|k| k.to_vec()),
            ],
        )?;

        tx.commit()?;
        Ok(())
    }

    pub fn load_session(&self, session_id: u32) -> Result<Option<SessionData>> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT device_name, phone_jid, noise_local_static, noise_remote_static, enc_key, dec_key, auth_key FROM sessions WHERE id = ?"
        )?;

        let data = stmt.query_row(params![session_id], |row| {
            Ok(SessionData {
                device_name: row.get(0)?,
                phone_jid: row.get(1)?,
                noise_local_static: row.get::<_, Option<Vec<u8>>>(2)?.map(|v| v.as_slice().try_into().unwrap()),
                noise_remote_static: row.get::<_, Option<Vec<u8>>>(3)?.map(|v| v.as_slice().try_into().unwrap()),
                enc_key: row.get::<_, Option<Vec<u8>>>(4)?.map(|v| v.as_slice().try_into().unwrap()),
                dec_key: row.get::<_, Option<Vec<u8>>>(5)?.map(|v| v.as_slice().try_into().unwrap()),
                auth_key: row.get::<_, Option<Vec<u8>>>(6)?.map(|v| v.as_slice().try_into().unwrap()),
            })
        }).optional()?;

        Ok(data)
    }

    pub fn save_message(
        &self,
        session_id: u32,
        msg_key: &str,
        remote_jid: &str,
        from_me: bool,
        text: Option<&str>,
        timestamp: i64,
        status: i32,
    ) -> Result<()> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            r#"
            INSERT OR REPLACE INTO messages
            (session_id, msg_key, remote_jid, from_me, text, timestamp, status)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            "#,
            params![session_id, msg_key, remote_jid, from_me, text, timestamp, status],
        )?;
        Ok(())
    }

    pub fn get_messages(&self, session_id: u32, limit: usize) -> Result<Vec<StoredMessage>> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT msg_key, remote_jid, from_me, text, timestamp, status FROM messages WHERE session_id = ? ORDER BY timestamp DESC LIMIT ?"
        )?;

        let rows = stmt.query_map(params![session_id, limit as i64], |row| {
            Ok(StoredMessage {
                msg_key: row.get(0)?,
                remote_jid: row.get(1)?,
                from_me: row.get(2)?,
                text: row.get(3)?,
                timestamp: row.get(4)?,
                status: row.get(5)?,
            })
        })?;

        let mut msgs = Vec::new();
        for row in rows {
            msgs.push(row?);
        }
        Ok(msgs)
    }
}

#[derive(Debug)]
pub struct SessionData {
    pub device_name: String,
    pub phone_jid: Option<String>,
    pub noise_local_static: Option<[u8; 32]>,
    pub noise_remote_static: Option<[u8; 32]>,
    pub enc_key: Option<[u8; 32]>,
    pub dec_key: Option<[u8; 32]>,
    pub auth_key: Option<[u8; 16]>,
}

#[derive(Debug)]
pub struct StoredMessage {
    pub msg_key: String,
    pub remote_jid: String,
    pub from_me: bool,
    pub text: Option<String>,
    pub timestamp: i64,
    pub status: i32,
}
```

---

### 3.5 Session Manager (`session/mod.rs`)

```rust
//! Session management: lifecycle, WebSocket connection, event loop.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::ffi::CString;
use anyhow::{Result, Context};
use tokio::sync::mpsc;
use tracing::{info, error};

use crate::protocol::{WhatsAppClient};
use crate::store::SessionStore;
use crate::crypto::IdentityKeys;

#[derive(Debug, Clone)]
pub enum SessionEvent {
    QrCode(String),
    Connected,
    MessageReceived { jid: String, text: String, timestamp: i64 },
    Error(String),
    Closed,
}

struct SessionInner {
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    _handle: tokio::task::JoinHandle<()>,
}

pub struct SessionManager {
    sessions: Mutex<HashMap<u32, SessionInner>>,
    next_id: Mutex<u32>,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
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

    pub fn start_session(
        &self,
        device_name: String,
        callback: extern "C" fn(u32, *const libc::c_char),
    ) -> Result<u32> {
        // ... (ver implementação completa no SDD_CORE_FFI.md)
    }

    pub fn resume_session(
        &self,
        session_id: u32,
        device_name: String,
        callback: extern "C" fn(u32, *const libc::c_char),
    ) -> Result<u32> {
        // ... (ver implementação completa no SDD_CORE_FFI.md)
    }

    pub fn send_message(&self, session_id: u32, jid: &str, text: &str) -> Result<()> {
        // Delega para WhatsAppClient::send_text
        Ok(())
    }

    pub fn stop_session(&self, session_id: u32) -> Result<()> {
        let mut sessions = self.sessions.lock().unwrap();
        if let Some(session) = sessions.remove(&session_id) {
            let _ = session.event_tx.send(SessionEvent::Closed);
            info!("Stopped session {}", session_id);
            Ok(())
        } else {
            anyhow::bail!("Session not found")
        }
    }
}

async fn run_session(...) -> Result<()> { /* ... */ }
async fn run_session_resume(...) -> Result<()> { /* ... */ }
```

---

## 4. Protobuf Definitions (`proto/whatsapp.proto`)

```protobuf
syntax = "proto3";

package whatsapp;

message WebMessage {
  MessageKey key = 1;
  Message message = 2;
  int64 message_timestamp = 3;
  int32 status = 4;
  string participant = 5;
  bool starred = 6;
  map<string, string> labels = 7;
}

message MessageKey {
  string remote_jid = 1;
  bool from_me = 2;
  string id = 3;
  int32 epoch = 4;
}

message Message {
  string conversation = 1;
  // ... (extended messages: image, video, audio, document, etc.)
}

message HandshakeMessage {
  message ClientHello {
    bytes ephemeral = 1;
  }
  message ServerHello {
    bytes ephemeral = 1;
    bytes static = 2;
    bytes payload = 3;
  }
  message ClientFinish {
    bytes static = 1;
    bytes payload = 2;
  }
  ClientHello client_hello = 2;
  ServerHello server_hello = 3;
  ClientFinish client_finish = 4;
}

// ... (AdminMessage, AdminInit, AdminPairing, Receipt, Presence, Chat, etc.)
```

---

## 5. Testes Unitários

```rust
// wazapp-core/src/lib.rs
#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn test_identity_keys_generation() {
        let keys = IdentityKeys::generate();
        assert_eq!(keys.signing_key.to_bytes().len(), 32);
        assert_eq!(keys.static_secret.to_bytes().len(), 32);
    }

    #[test]
    fn test_session_store_open() {
        let dir = tempdir().unwrap();
        let db_path = dir.path().join("test.db");
        
        let conn = Connection::open(&db_path).unwrap();
        conn.execute("PRAGMA journal_mode = WAL", []).unwrap();
        conn.execute("PRAGMA foreign_keys = ON", []).unwrap();
        
        SessionStore::init_schema(&conn).unwrap();
        
        conn.execute(
            "INSERT OR REPLACE INTO identity_keys (id, signing_key, static_secret) VALUES (1, ?, ?)",
            params![vec![1u8; 32], vec![2u8; 32]],
        ).unwrap();
        
        let mut stmt = conn.prepare("SELECT signing_key, static_secret FROM identity_keys WHERE id = 1").unwrap();
        let keys: (Vec<u8>, Vec<u8>) = stmt.query_row([], |row| Ok((row.get(0)?, row.get(1)?))).unwrap();
        assert_eq!(keys.0.len(), 32);
        assert_eq!(keys.1.len(), 32);
    }

    #[test]
    fn test_noise_handshake_initiate() {
        let keys = IdentityKeys::generate();
        let mut handshake = WhatsAppHandshake::new(keys.static_secret.clone());
        let msg = handshake.initiate().unwrap();
        assert!(!msg.is_empty());
        assert_eq!(handshake.phase, HandshakePhase::SentE);
    }

    #[test]
    fn test_qr_base64_generates() {
        let qr = generate_qr_base64("https://web.whatsapp.com/qr/ABCDEF").unwrap();
        assert!(!qr.is_empty());
        let raw = BASE64.decode(&qr).unwrap();
        assert!(!raw.is_empty());
    }

    #[test]
    fn test_msg_id_is_hex_16() {
        let id = generate_msg_id();
        assert_eq!(id.len(), 16);
        assert!(id.chars().all(|c| c.is_ascii_hexdigit()));
    }
}
```

---

## 6. Cargo.toml (Resumo)

```toml
[package]
name = "wazapp-core"
version = "0.1.0"
edition = "2021"
description = "Shared Rust core for WazApp: WhatsApp Web linked device protocol"
license = "GPL-2.0-or-later"
repository = "https://github.com/tantoniazi/wazapp"

[lib]
name = "wazapp_core"
crate-type = ["cdylib", "staticlib", "rlib"]

[profile.release]
opt-level = 3
lto = true
codegen-units = 1
strip = true

[profile.fremantle]
inherits = "release"
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
strip = true
overflow-checks = false

[target.armv7-unknown-linux-musleabihf]
linker = "arm-linux-gnueabihf-gcc"

[dependencies]
tokio = { version = "1", features = ["full", "tracing"] }
snow = "0.9"
x25519-dalek = { version = "2", features = ["static_secrets"] }
ed25519-dalek = "2"
hkdf = "0.12"
sha2 = "0.10"
aes-gcm = "0.10"
subtle = "2"
prost = "0.12"
prost-types = "0.12"
bytes = "1"
tokio-tungstenite = { version = "0.21", features = ["rustls"] }
futures-util = "0.3"
url = "2"
base64 = "0.21"
qrcode = "0.13"
rand = "0.8"
rusqlite = { version = "0.31", features = ["bundled", "modern"] }
dirs = "5"
zeroize = "1.6"
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter", "fmt"] }
libc = "0.2"

[build-dependencies]
prost-build = "0.12"
```

---

## 7. Critérios de Aceite (Issue #4)

| Critério | Como Verificar |
|----------|----------------|
| **Sem dependência UI** | Crate não importa `gtk`, `qt`, `tauri`, `vue`, etc. — apenas `tokio`, `snow`, `prost`, `rusqlite` |
| **QR → Sessão persistida** | `pair_qr()` → `wz_start()` → sessão salva em `sessions.db` (chaves Noise + creds) |
| **Recebe texto + eventos** | `event_tx.send(SessionEvent::MessageReceived)` chamado ao receber protobuf text |
| **Envia texto (self-chat)** | `send_self_chat()` → `send_text(phone_jid, text)` funciona |
| **Testes unitários** | `cargo test` verde: parser protobuf, Noise handshake, QR base64, msg ID |
| **TLS via rustls** | `tokio-tungstenite` com feature `rustls` (não `native-tls`) |

---

## 7. Entregáveis

| Artefato | Local |
|----------|-------|
| `wazapp-core` crate | `wazapp-core/` |
| FFI Header | `wazapp-core/include/wazapp_core.h` |
| Libs compiladas | `target/armv7-unknown-linux-musleabihf/release/libwazapp_core.so` |
| Testes | `cargo test --all-targets` |
| Docs | `docs/CORE_ARCHITECTURE.md` |

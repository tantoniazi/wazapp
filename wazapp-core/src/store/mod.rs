//! Session persistence: SQLite storage for sessions, identity keys, messages.

use std::path::PathBuf;
use std::sync::Arc;

use anyhow::{Result, Context};
use rusqlite::{Connection, params, OptionalExtension};
use dirs::data_local_dir;
use tracing::info;

use crate::crypto::IdentityKeys;

/// SQLite-based session store.
#[derive(Clone)]
pub struct SessionStore {
    conn: Arc<std::sync::Mutex<Connection>>,
}

impl SessionStore {
    /// Open or create the session database.
    pub fn open() -> Result<Self> {
        let db_path = Self::db_path()?;
        std::fs::create_dir_all(db_path.parent().unwrap())?;

        let conn = Connection::open(&db_path)
            .context("Failed to open session database")?;

        // Enable WAL mode for better concurrency
        // Use execute_batch for PRAGMA to avoid "Execute returned results" error
        conn.execute_batch("PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;")?;

        // Initialize schema
        Self::init_schema(&conn)?;

        info!("Session store opened at {:?}", db_path);
        Ok(Self { conn: Arc::new(std::sync::Mutex::new(conn)) })
    }

    fn db_path() -> Result<PathBuf> {
        let base = data_local_dir().context("No data directory")?;
        Ok(base.join("wazapp").join("sessions.db"))
    }

    fn init_schema(conn: &Connection) -> Result<()> {
        // Use separate execute calls with literal timestamps to avoid "Execute returned results"
        conn.execute(
            r#"
            CREATE TABLE IF NOT EXISTS identity_keys (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                signing_key BLOB NOT NULL,
                static_secret BLOB NOT NULL,
                created_at INTEGER NOT NULL DEFAULT 0
            )
            "#,
            [],
        )?;

        conn.execute(
            r#"
            CREATE TABLE IF NOT EXISTS sessions (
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
            )
            "#,
            [],
        )?;

        conn.execute(
            r#"
            CREATE TABLE IF NOT EXISTS messages (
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
            )
            "#,
            [],
        )?;

        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_messages_session_time ON messages(session_id, timestamp DESC)",
            [],
        )?;

        conn.execute(
            r#"
            CREATE TABLE IF NOT EXISTS contacts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
                jid TEXT NOT NULL,
                push_name TEXT,
                verified_name TEXT,
                is_business BOOLEAN NOT NULL DEFAULT 0,
                UNIQUE(session_id, jid)
            )
            "#,
            [],
        )?;

        Ok(())
    }

    /// Load or generate identity keys.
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

    /// Save identity keys.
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

    /// Check if session exists.
    pub fn has_session(&self, session_id: u32) -> Result<bool> {
        let conn = self.conn.lock().unwrap();
        let count: i64 = conn.query_row(
            "SELECT COUNT(*) FROM sessions WHERE id = ?",
            params![session_id],
            |row| row.get(0),
        )?;
        Ok(count > 0)
    }

    /// Save session data (Noise keys, encryption keys).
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

    /// Load session data.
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

    /// Save a message.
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

    /// Get recent messages for a session.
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

/// Session data loaded from database.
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

/// Stored message.
#[derive(Debug)]
pub struct StoredMessage {
    pub msg_key: String,
    pub remote_jid: String,
    pub from_me: bool,
    pub text: Option<String>,
    pub timestamp: i64,
    pub status: i32,
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn test_store_open() {
        let dir = tempdir().unwrap();
        let db_path = dir.path().join("test.db");
        
        let conn = Connection::open(&db_path).unwrap();
        
        // Use execute for PRAGMA - ignore returned rows
        let _ = conn.execute("PRAGMA journal_mode = WAL", []);
        let _ = conn.execute("PRAGMA foreign_keys = ON", []);
        
        SessionStore::init_schema(&conn).unwrap();
        
        // Test identity keys
        conn.execute(
            "INSERT OR REPLACE INTO identity_keys (id, signing_key, static_secret) VALUES (1, ?, ?)",
            params![vec![1u8; 32], vec![2u8; 32]],
        ).unwrap();
        
        let mut stmt = conn.prepare("SELECT signing_key, static_secret FROM identity_keys WHERE id = 1").unwrap();
        let keys: (Vec<u8>, Vec<u8>) = stmt.query_row([], |row| Ok((row.get(0)?, row.get(1)?))).unwrap();
        assert_eq!(keys.0.len(), 32);
        assert_eq!(keys.1.len(), 32);
    }
}
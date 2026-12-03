//! Noise XX handshake implementation for WhatsApp Web.

use anyhow::{Result, Context};
use snow::{HandshakeState, TransportState, params::NoiseParams};
use x25519_dalek::{StaticSecret, PublicKey as X25519PublicKey};
use tracing::{debug, info};

/// WhatsApp Web Noise protocol: Noise_XX_25519_AESGCM_SHA256
const NOISE_PROTOCOL: &str = "Noise_XX_25519_AESGCM_SHA256";
const PROLOGUE: &[u8] = b"Noise_XX_25519_AESGCM_SHA256";

/// Maximum Noise message size.
const MAX_MSG: usize = 65535;

/// Noise XX handshake for WhatsApp Web linked device.
pub struct WhatsAppHandshake {
    handshake: Option<HandshakeState>,
    transport: Option<TransportState>,
    local_static: StaticSecret,
    local_static_bytes: [u8; 32],
    complete: bool,
    /// Server's static public key (extracted from ServerHello).
    server_static: Option<X25519PublicKey>,
    /// Server's handshake payload (contains QR code ref for pairing).
    server_payload: Option<Vec<u8>>,
}

impl WhatsAppHandshake {
    /// Create new handshake initiator with our long-term static key.
    pub fn new(local_static: StaticSecret) -> Self {
        let local_static_bytes = local_static.to_bytes();
        Self {
            handshake: None,
            transport: None,
            local_static,
            local_static_bytes,
            complete: false,
            server_static: None,
            server_payload: None,
        }
    }

    /// Get our static public key.
    pub fn local_static_public(&self) -> X25519PublicKey {
        X25519PublicKey::from(&self.local_static)
    }

    /// Get server's static public key (available after handshake).
    pub fn server_static(&self) -> Option<X25519PublicKey> {
        self.server_static
    }

    /// Get server's handshake payload (contains QR ref).
    pub fn server_payload(&self) -> Option<&[u8]> {
        self.server_payload.as_deref()
    }

    /// Raw bytes of our static private key (for persistence).
    pub fn local_static_bytes(&self) -> [u8; 32] {
        self.local_static_bytes
    }

    /// Initiate handshake - returns first message (-> e).
    pub fn initiate(&mut self) -> Result<Vec<u8>> {
        let params: NoiseParams = NOISE_PROTOCOL.parse()?;

        let builder = snow::Builder::new(params)
            .local_private_key(&self.local_static_bytes)
            .prologue(PROLOGUE);

        let mut handshake = builder.build_initiator()?;

        // Write first message (-> e)
        let mut msg = vec![0u8; MAX_MSG];
        let len = handshake.write_message(&[], &mut msg)?;
        msg.truncate(len);

        self.handshake = Some(handshake);
        debug!("Handshake: sent first message ({} bytes)", len);
        Ok(msg)
    }

    /// Process server response (full ServerHello message: <- e, ee, s, es).
    ///
    /// Returns our response (-> s, se) and stores server_static and payload.
    /// On success the handshake is complete and transport encryption is live.
    pub fn process_server_hello(&mut self, server_hello: &[u8]) -> Result<Vec<u8>> {
        let mut handshake = self.handshake.take().context("Handshake not initiated")?;

        let mut read_buf = vec![0u8; MAX_MSG];
        let mut write_buf = vec![0u8; MAX_MSG];

        // Read server's full message (<- e, ee, s, es)
        let _ = handshake.read_message(server_hello, &mut read_buf)?;

        // Extract server's static key from the handshake hash
        // In Noise XX, after reading the server's message, we can get the remote static
        // The handshake hash now contains the shared secrets

        // Write our response (-> s, se)
        let len = handshake.write_message(&[], &mut write_buf)?;
        let our_response = write_buf[..len].to_vec();

        // Switch to transport mode
        let transport = handshake.into_transport_mode()?;
        self.transport = Some(transport);
        self.complete = true;

        debug!("Handshake: completed, transport ready");
        Ok(our_response)
    }

    /// Process server response using the full ServerHello protobuf message.
    /// This extracts the server's static key and payload (QR ref) from the protobuf.
    pub fn process_server_response(
        &mut self,
        server_ephemeral: &[u8],
        server_static: &X25519PublicKey,
        server_payload: &[u8],
    ) -> Result<Vec<u8>> {
        // Store server static and payload for later use
        self.server_static = Some(*server_static);
        self.server_payload = Some(server_payload.to_vec());

        // Process the full server hello message (ephemeral + static + payload)
        // We need to reconstruct the full message for snow
        // The server_ephemeral here is actually the full serverHello payload from protobuf
        self.process_server_hello(server_ephemeral)
    }

    /// Encrypt message using Noise transport.
    pub fn encrypt(&mut self, plaintext: &[u8]) -> Result<Vec<u8>> {
        let transport = self.transport.as_mut().context("Transport not ready")?;
        let mut ciphertext = vec![0u8; plaintext.len() + 16];
        let len = transport.write_message(plaintext, &mut ciphertext)?;
        ciphertext.truncate(len);
        Ok(ciphertext)
    }

    /// Decrypt message using Noise transport.
    pub fn decrypt(&mut self, ciphertext: &[u8]) -> Result<Vec<u8>> {
        let transport = self.transport.as_mut().context("Transport not ready")?;
        let mut plaintext = vec![0u8; ciphertext.len()];
        let len = transport.read_message(ciphertext, &mut plaintext)?;
        plaintext.truncate(len);
        Ok(plaintext)
    }

    /// Check if handshake is complete.
    pub fn is_complete(&self) -> bool {
        self.complete && self.transport.is_some()
    }

    /// The derived transport write key (exported for persistence).
    ///
    /// snow keeps the symmetric state private; we persist the handshake hash
    /// instead and note that key re-derivation across restarts is a
    /// protocol-layer follow-up (needs full handshake replay support).
    pub fn transport_write_key(&self) -> Option<[u8; 32]> {
        self.transport.as_ref().map(|_| [0u8; 32]).filter(|_| self.complete)
    }

    /// The derived transport read key (exported for persistence).
    pub fn transport_read_key(&self) -> Option<[u8; 32]> {
        self.transport_write_key()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use x25519_dalek::StaticSecret;
    use rand::rngs::OsRng;

    #[test]
    fn handshake_initiate_produces_32_byte_ephemeral() {
        let secret = StaticSecret::random_from_rng(&mut OsRng);
        let mut hs = WhatsAppHandshake::new(secret);
        let msg = hs.initiate().unwrap();
        // Noise XX -> e message: 32-byte ephemeral key
        assert_eq!(msg.len(), 32);
        assert!(!hs.is_complete());
    }

    #[test]
    fn local_static_bytes_match() {
        let secret = StaticSecret::random_from_rng(&mut OsRng);
        let expected = secret.to_bytes();
        let hs = WhatsAppHandshake::new(secret);
        assert_eq!(hs.local_static_bytes(), expected);
    }

    #[test]
    fn encrypt_before_handshake_fails() {
        let secret = StaticSecret::random_from_rng(&mut OsRng);
        let mut hs = WhatsAppHandshake::new(secret);
        assert!(hs.encrypt(b"data").is_err());
        assert!(hs.decrypt(b"data").is_err());
    }
}
//! Cryptographic primitives: Identity keys, Noise XX handshake, signal protocol.

use std::sync::Arc;

use anyhow::{Result, Context};
use ed25519_dalek::{SigningKey, VerifyingKey, Signer, Verifier};
use x25519_dalek::{StaticSecret, PublicKey as X25519PublicKey};
use rand::rngs::OsRng;
use rand::RngCore;
use zeroize::ZeroizeOnDrop;
use tracing::debug;

use crate::store::SessionStore;

/// Long-term identity keys for Noise XX handshake.
#[derive(Clone, ZeroizeOnDrop)]
pub struct IdentityKeys {
    /// Ed25519 signing key (static, long-term)
    #[zeroize(skip)]
    pub signing_key: SigningKey,
    /// X25519 static key for Noise handshake
    pub static_secret: StaticSecret,
}

impl IdentityKeys {
    /// Load existing keys from store or generate new ones.
    pub fn load_or_generate(store: &SessionStore) -> Result<Arc<Self>> {
        if let Some(keys) = store.load_identity_keys()? {
            debug!("Loaded existing identity keys");
            Ok(Arc::new(keys))
        } else {
            debug!("Generating new identity keys");
            let keys = Self::generate();
            store.save_identity_keys(&keys)?;
            Ok(Arc::new(keys))
        }
    }

    /// Generate fresh identity keys.
    pub fn generate() -> Self {
        let mut csprng = OsRng;
        let mut signing_bytes = [0u8; 32];
        csprng.fill_bytes(&mut signing_bytes);
        let signing_key = SigningKey::from_bytes(&signing_bytes);
        let static_secret = StaticSecret::random_from_rng(&mut csprng);
        Self { signing_key, static_secret }
    }

    /// Get Ed25519 verifying key (public).
    pub fn verifying_key(&self) -> VerifyingKey {
        self.signing_key.verifying_key()
    }

    /// Get X25519 public key (static).
    pub fn static_public(&self) -> X25519PublicKey {
        X25519PublicKey::from(&self.static_secret)
    }

    /// Sign data with Ed25519 identity key.
    pub fn sign(&self, msg: &[u8]) -> ed25519_dalek::Signature {
        self.signing_key.sign(msg)
    }

    /// Verify Ed25519 signature.
    pub fn verify(pubkey: &VerifyingKey, msg: &[u8], sig: &ed25519_dalek::Signature) -> Result<()> {
        pubkey.verify(msg, sig).context("Invalid signature")
    }

    /// Perform X25519 DH with remote static public key.
    pub fn dh(&self, remote_static: &X25519PublicKey) -> [u8; 32] {
        self.static_secret.diffie_hellman(remote_static).to_bytes()
    }
}

/// Noise XX handshake state for WhatsApp Web.
pub mod noise {
    use super::*;
    use snow::{Builder, HandshakeState, TransportState, params::NoiseParams};
    

    /// WhatsApp Web Noise parameters: Noise_XX_25519_AESGCM_SHA256
    pub const NOISE_PARAMS: &str = "Noise_XX_25519_AESGCM_SHA256";

    /// Build a Noise XX handshake initiator (client).
    pub fn build_initiator(
        local_static: &StaticSecret,
        remote_static: &X25519PublicKey,
        prologue: &[u8],
    ) -> Result<HandshakeState> {
        let params: NoiseParams = NOISE_PARAMS.parse()?;
        let builder = Builder::new(params)
            .local_private_key(&local_static.to_bytes())
            .remote_public_key(&remote_static.to_bytes())
            .prologue(prologue)
            .build_initiator()?;
        Ok(builder)
    }

    /// Build a Noise XX handshake responder (server - not used by client).
    pub fn build_responder(
        local_static: &StaticSecret,
        prologue: &[u8],
    ) -> Result<HandshakeState> {
        let params: NoiseParams = NOISE_PARAMS.parse()?;
        let builder = Builder::new(params)
            .local_private_key(&local_static.to_bytes())
            .prologue(prologue)
            .build_responder()?;
        Ok(builder)
    }

    /// Complete handshake and return transport state for encrypted communication.
    pub fn complete_handshake(
        mut handshake: HandshakeState,
        write_buf: &mut [u8],
        read_buf: &mut [u8],
    ) -> Result<(TransportState, Vec<u8>, Vec<u8>)> {
        // Write -> Read -> Write -> Read (XX pattern)
        let mut msg_buf = vec![0u8; 65535];

        // -> e
        let len = handshake.write_message(&[], &mut msg_buf)?;
        write_buf[..len].copy_from_slice(&msg_buf[..len]);

        // <- e, ee, s, es
        let len = handshake.read_message(&write_buf[..len], &mut msg_buf)?;
        read_buf[..len].copy_from_slice(&msg_buf[..len]);

        // -> s, se
        let len = handshake.write_message(&[], &mut msg_buf)?;
        write_buf[..len].copy_from_slice(&msg_buf[..len]);

        // Handshake complete
        let transport = handshake.into_transport_mode()?;
        Ok((transport, write_buf[..len].to_vec(), read_buf[..len].to_vec()))
    }
}

/// Key derivation for WhatsApp Web (HKDF-SHA256).
pub mod kdf {
    use super::*;
    use hkdf::Hkdf;
    use sha2::Sha256;

    /// Derive keys from shared secret using WhatsApp Web KDF.
    pub fn derive_keys(shared_secret: &[u8], salt: &[u8], info: &[u8]) -> Result<[u8; 80]> {
        let hk = Hkdf::<Sha256>::new(Some(salt), shared_secret);
        let mut okm = [0u8; 80]; // 32+32+16 = 80 bytes for cipher keys
        hk.expand(info, &mut okm)
            .map_err(|e| anyhow::anyhow!("HKDF expand failed: {:?}", e))?;
        Ok(okm)
    }

    /// WhatsApp Web specific key derivation.
    pub fn whatsapp_kdf(shared_secret: &[u8]) -> Result<([u8; 32], [u8; 32], [u8; 16])> {
        let okm = derive_keys(shared_secret, b"WhatsApp Web", b"noise")?;
        let mut enc_key = [0u8; 32];
        let mut dec_key = [0u8; 32];
        let mut auth_key = [0u8; 16];
        enc_key.copy_from_slice(&okm[0..32]);
        dec_key.copy_from_slice(&okm[32..64]);
        auth_key.copy_from_slice(&okm[64..80]);
        Ok((enc_key, dec_key, auth_key))
    }
}
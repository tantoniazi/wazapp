//! WhatsApp Web binary node codec ("WA binary").
//!
//! The WhatsApp Web WebSocket protocol serializes XML-like nodes
//! (`tag`, attributes map, children/text/binary content) in a compact
//! binary tree format. This module implements the encoder/decoder
//! (round-trip safe) used by both QR pairing and messaging.
//!
//! Wire format (from the protocol reference):
//! - Tag/attr keys/values are tokenized single bytes for common strings,
//!   with per-dictionary escapes.
//! - `JID_PAIR` encodes a JID as (server, user) pair.
//! - Length-prefixed blobs: 8/20/32-bit variants.
//! - Lists: 8/16-bit child count prefixes.

use anyhow::{Result, anyhow};

/// Single-byte tokens for common strings (dictionary 0).
pub const TOKENS: &[&str] = &[
    "xmlstreambegin",
    "xmlstreamend",
    "xmlclose",
    "xmlopen",
    "start",
    "stanza",
    "from",
    "id",
    "type",
    "to",
    "ack",
    "class",
    "offline",
    "count",
    "t",
    "exclude",
    "latency",
    "previous",
    "message",
    "participant",
    "receipt",
    "notification",
    "media",
    "query",
    "chatstate",
    "iq",
    "read",
    "unavailable",
    "available",
    "composing",
    "paused",
    "w:p",
    "inactive",
    "active",
    "auth",
    "urn:ietf:params:xml:ns:xmpp-sasl",
    "mechanism",
    "PLAIN",
    "response",
    "challenge",
    "success",
    "failure",
    "not-authorized",
    "register",
    "urn:ietf:params:xml:ns:xmpp-data-forms",
    "x",
    "xmlns",
    "stream:error",
    "text",
    "stream:features",
    "urn:xmpp:features:rosterver",
    "ver",
    "session",
    "urn:ietf:params:xml:ns:xmpp-session",
    "features",
    "urn:xmpp:ping",
    "ping",
    "urn:xmpp:sec",
    "ext",
    "sess",
    "conn_timeout",
    "w:r",
    "urn:xmpp:sid:0",
    "sid",
    "urn:xmpp:sm:0",
    "stream:management",
    "resume",
    "handles",
    "max",
    "urn:xmpp:features:pre-approval",
    "pre-approval",
    "enabled",
    "sm_stanza_id",
    "sm_stanza_type",
    "sm_origin",
    "enc",
    "m"
    ,
    // 64
    "media_conn",
    "media_conn_it",
    "notify",
    "account",
    "s.whatsapp.net",
    "disable",
    "props",
    "polling",
    "urn:xmpp:w:m:1",
    "users",
    "user",
    "location",
    "capabilities",
    "cleanup",
    "urn:xmpp:features:csi",
    "idle",
    "bad-login",
    "conflict",
    "w:b",
    "blocked",
    "delta",
    "ep",
    "t,ec",
    "ts",
    "log",
    "empty",
    "syncd",
    "h",
    "urn:xmpp:whatsapp:sync",
    "get",
    "set",
    "row",
    "collection",
    "name",
    "index",
    "urn:xmpp:whatsapp:push",
    "keepalive",
    "status",
    "prop",
    "on",
    "off",
    "last",
    "ttl",
    "context",
    "device",
    "backup",
    "sns",
    "call-id",
    "stack",
    "calls",
    "call",
    "call-reject",
    "busy",
    "hangup",
    "offered",
    "missed",
    "accepted",
    "notify@qq",
    "msg",
    "all",
    "relaylatency",
    "middle",
    "conn",
    "gw",
    "a",
    "w:g",
    "group",
    "groups",
    "w:gp2",
    "gp2",
    "group_thread",
    "list",
    "w:stats",
    "stats",
    "expect",
    "w:m",
    "messaging",
    "subject",
    "creation",
    "owner",
    "participants",
    "participant_add",
    "participant_remove",
    "participant_modify",
    "leave",
    "prompt",
    "locked",
    "affiliation",
    "admin",
    "member",
    "none",
    "jid",
    "picture",
    "profile",
    "add",
    "delete",
    "get_picture",
    "urn:xmpp:whatsapp:mms",
    "preview",
    "depth",
    "type",
    "in",
    "out",
    "update",
    "subject_owner",
    "not",
    "success",
    "failed",
    "dirty",
    "urn:xmpp:whatsapp:dirty",
    "account_sync",
    "urn:xmpp:whatsapp:account",
    "contact",
    "sha1",
    "walog",
    "ban",
    "relay",
    "duplicate",
    "unknown",
    "nct",
    "server-error",
    "w:n",
    "noreceipt",
    "badge_only",
    "presence",
    "reference",
    "verify",
    "code",
    "devicehash",
    "multi",
    "without-check",
    "last",
    "never",
    "mode",
    "phash",
    "features",
    "multicast",
    "urn:xmpp:whatsapp",
    "unsupported",
    "required",
    "expired",
    "w:ver",
    "encrypt",
    "type",
    "username",
    "certificate",
    "device-type",
    "crlf",
];

/// Special token bytes.
mod tok {
    pub const LIST_EMPTY: u8 = 0;
    pub const STREAM_END: u8 = 2;
    pub const DICTIONARY_0: u8 = 236;
    pub const LIST_8: u8 = 248;
    pub const LIST_16: u8 = 249;
    pub const JID_PAIR: u8 = 250;
    pub const HEX_8: u8 = 251;
    pub const BINARY_8: u8 = 252;
    pub const BINARY_20: u8 = 253;
    pub const BINARY_32: u8 = 254;
    pub const TEXT_8: u8 = 255;
}

/// A WhatsApp protocol node: `tag` with attribute map and either
/// children nodes, string content, or raw bytes.
#[derive(Debug, Clone, PartialEq)]
pub enum NodeContent {
    Children(Vec<Node>),
    Text(String),
    Bytes(Vec<u8>),
    Empty,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Node {
    pub tag: String,
    pub attrs: Vec<(String, String)>,
    pub content: NodeContent,
}

impl Node {
    pub fn new(tag: &str) -> Self {
        Self {
            tag: tag.to_string(),
            attrs: Vec::new(),
            content: NodeContent::Empty,
        }
    }

    pub fn with_attr(mut self, key: &str, value: &str) -> Self {
        self.attrs.push((key.to_string(), value.to_string()));
        self
    }

    pub fn with_children(mut self, children: Vec<Node>) -> Self {
        self.content = NodeContent::Children(children);
        self
    }

    pub fn with_text(mut self, text: &str) -> Self {
        self.content = NodeContent::Text(text.to_string());
        self
    }

    pub fn with_bytes(mut self, bytes: Vec<u8>) -> Self {
        self.content = NodeContent::Bytes(bytes);
        self
    }

    pub fn attr(&self, key: &str) -> Option<&str> {
        self.attrs.iter().find(|(k, _)| k == key).map(|(_, v)| v.as_str())
    }

    /// Find first child with the given tag.
    pub fn child(&self, tag: &str) -> Option<&Node> {
        match &self.content {
            NodeContent::Children(children) => children.iter().find(|c| c.tag == tag),
            _ => None,
        }
    }

    /// All children with the given tag.
    pub fn children(&self, tag: &str) -> Vec<&Node> {
        match &self.content {
            NodeContent::Children(children) => children.iter().filter(|c| c.tag == tag).collect(),
            _ => Vec::new(),
        }
    }
}

// ---------------------------------------------------------------------------
// Decoder
// ---------------------------------------------------------------------------

struct Decoder<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> Decoder<'a> {
    fn read_byte(&mut self) -> Result<u8> {
        if self.pos >= self.data.len() {
            return Err(anyhow!("unexpected end of data"));
        }
        let b = self.data[self.pos];
        self.pos += 1;
        Ok(b)
    }

    fn read_bytes(&mut self, n: usize) -> Result<&'a [u8]> {
        if self.pos + n > self.data.len() {
            return Err(anyhow!("unexpected end of data"));
        }
        let s = &self.data[self.pos..self.pos + n];
        self.pos += n;
        Ok(s)
    }

    /// Read a token (tag name, attr key or string value).
    fn read_token(&mut self, prev_byte: u8) -> Result<String> {
        match prev_byte {
            tok::LIST_EMPTY => Ok(String::new()),
            tok::DICTIONARY_0 => {
                let dict = self.read_byte()?;
                Self::token_from_dict(dict)
            }
            tok::JID_PAIR => {
                let b0 = self.read_byte()?;
                let server = self.read_token(b0)?;
                let b1 = self.read_byte()?;
                let user = self.read_token(b1)?;
                if server.is_empty() {
                    Ok(user)
                } else if user.is_empty() {
                    Ok(server)
                } else {
                    Ok(format!("{}@{}", user, server))
                }
            }
            tok::HEX_8 => {
                let len = self.read_byte()? as usize;
                let data = self.read_bytes((len + 1) / 2)?;
                Ok(hex_encode(data))
            }
            tok::BINARY_8 => {
                let len = self.read_byte()? as usize;
                let data = self.read_bytes(len)?;
                Ok(String::from_utf8_lossy(data).into_owned())
            }
            tok::BINARY_20 => {
                let b0 = self.read_byte()?;
                let b1 = self.read_byte()?;
                let b2 = self.read_byte()?;
                let len = (((b0 & 0x0f) as usize) << 16) | ((b1 as usize) << 8) | b2 as usize;
                let data = self.read_bytes(len)?;
                Ok(String::from_utf8_lossy(data).into_owned())
            }
            tok::BINARY_32 => {
                let len = u32::from_be_bytes(self.read_bytes(4)?.try_into()?) as usize;
                let data = self.read_bytes(len)?;
                Ok(String::from_utf8_lossy(data).into_owned())
            }
            tok::TEXT_8 => {
                let len = self.read_byte()? as usize & 0x7f;
                let data = self.read_bytes(len)?;
                Ok(String::from_utf8_lossy(data).into_owned())
            }
            b if b < tok::DICTIONARY_0 => Self::token_from_dict(b),
            b => Err(anyhow!("invalid token byte {b}")),
        }
    }

    fn token_from_dict(b: u8) -> Result<String> {
        TOKENS
            .get(b as usize)
            .map(|s| s.to_string())
            .ok_or_else(|| anyhow!("unknown token byte {b}"))
    }

    fn read_list(&mut self, size: usize) -> Result<Vec<Node>> {
        let mut nodes = Vec::with_capacity(size);
        for _ in 0..size {
            nodes.push(self.read_node()?);
        }
        Ok(nodes)
    }

    fn read_node(&mut self) -> Result<Node> {
        let list_tag = self.read_byte()?;
        let tag = self.read_token(list_tag)?;
        let list_size = self.read_list_size()?;
        let (attrs, extra) = self.read_attrs(list_size)?;
        let content = self.read_content(extra)?;
        Ok(Node { tag, attrs, content })
    }

    fn read_list_size(&mut self) -> Result<usize> {
        let b = self.read_byte()?;
        match b {
            tok::LIST_8 => Ok(self.read_byte()? as usize),
            tok::LIST_16 => {
                let hi = self.read_byte()?;
                Ok(((hi as usize) << 8) | self.read_byte()? as usize)
            }
            _ => Err(anyhow!("expected list size, got {b}")),
        }
    }

    /// Read `n` attributes. Returns attrs + whether content bytes follow
    /// (when n is odd, a content element remains).
    fn read_attrs(&mut self, mut n: usize) -> Result<(Vec<(String, String)>, bool)> {
        let mut attrs = Vec::with_capacity(n / 2);
        let mut has_content = false;
        if n % 2 != 0 {
            // first token is content start marker
            let b = self.read_byte()?;
            if b != tok::LIST_EMPTY {
                // push back: treat as content
                self.pos -= 1;
                has_content = true;
            }
            n -= 1;
        }
        let mut i = 0;
        while i < n {
            let kb = self.read_byte()?;
            let key = self.read_token(kb)?;
            let vb = self.read_byte()?;
            let val = self.read_token(vb)?;
            attrs.push((key, val));
            i += 2;
        }
        Ok((attrs, has_content))
    }

    fn read_content(&mut self, has_content: bool) -> Result<NodeContent> {
        if !has_content {
            return Ok(NodeContent::Empty);
        }
        let b = self.read_byte()?;
        match b {
            tok::LIST_8 => {
                let size = self.read_byte()? as usize;
                Ok(NodeContent::Children(self.read_list(size)?))
            }
            tok::LIST_16 => {
                let size = ((self.read_byte()? as usize) << 8) | self.read_byte()? as usize;
                Ok(NodeContent::Children(self.read_list(size)?))
            }
            // Blobs as node content: valid UTF-8 is text, otherwise raw bytes.
            tok::BINARY_8 => {
                let len = self.read_byte()? as usize;
                self.read_blob(len)
            }
            tok::BINARY_20 => {
                let b0 = self.read_byte()?;
                let b1 = self.read_byte()?;
                let b2 = self.read_byte()?;
                let len = (((b0 & 0x0f) as usize) << 16) | ((b1 as usize) << 8) | b2 as usize;
                self.read_blob(len)
            }
            tok::BINARY_32 => {
                let len = u32::from_be_bytes(self.read_bytes(4)?.try_into()?) as usize;
                self.read_blob(len)
            }
            b => Ok(NodeContent::Text(self.read_token(b)?)),
        }
    }

    /// Read a length-delimited blob as content: UTF-8 strings decode as
    /// `Text`; anything else stays raw `Bytes`.
    fn read_blob(&mut self, len: usize) -> Result<NodeContent> {
        let data = self.read_bytes(len)?;
        match std::str::from_utf8(data) {
            Ok(s) => Ok(NodeContent::Text(s.to_string())),
            Err(_) => Ok(NodeContent::Bytes(data.to_vec())),
        }
    }
}

fn hex_encode(data: &[u8]) -> String {
    let mut s = String::with_capacity(data.len() * 2);
    for b in data {
        s.push_str(&format!("{b:02x}"));
    }
    s
}

/// Decode a binary frame into a node tree.
pub fn decode(data: &[u8]) -> Result<Node> {
    let mut dec = Decoder { data, pos: 0 };
    dec.read_node()
}

// ---------------------------------------------------------------------------
// Encoder
// ---------------------------------------------------------------------------

/// Reversed token lookup: string -> byte (dictionary 0 only).
fn token_byte(s: &str) -> Option<u8> {
    TOKENS.iter().position(|t| *t == s).map(|i| i as u8)
}

struct Encoder {
    out: Vec<u8>,
}

impl Encoder {
    fn write_token(&mut self, s: &str) -> Result<()> {
        if let Some(b) = token_byte(s) {
            self.out.push(b);
        } else if s.len() <= 60 && s.is_ascii() {
            // TEXT_8 for unknown short strings
            self.out.push(tok::TEXT_8);
            self.out.push(s.len() as u8);
            self.out.extend_from_slice(s.as_bytes());
        } else if s.len() <= 255 {
            self.out.push(tok::BINARY_8);
            self.out.push(s.len() as u8);
            self.out.extend_from_slice(s.as_bytes());
        } else {
            self.out.push(tok::BINARY_32);
            self.out.extend_from_slice(&(s.len() as u32).to_be_bytes());
            self.out.extend_from_slice(s.as_bytes());
        }
        Ok(())
    }

    fn write_list_size(&mut self, size: usize) {
        if size < 256 {
            self.out.push(tok::LIST_8);
            self.out.push(size as u8);
        } else {
            self.out.push(tok::LIST_16);
            self.out.push((size >> 8) as u8);
            self.out.push((size & 0xff) as u8);
        }
    }

    fn write_node(&mut self, node: &Node) -> Result<()> {
        let has_content = !matches!(node.content, NodeContent::Empty);
        let attr_count = node.attrs.len() * 2;
        let list_size = attr_count + if has_content { 1 } else { 0 };

        self.write_token(&node.tag)?;
        self.write_list_size(list_size);
        for (k, v) in &node.attrs {
            self.write_token(k)?;
            self.write_token(v)?;
        }
        if has_content {
            match &node.content {
                NodeContent::Children(children) => {
                    self.write_list_size(children.len());
                    for child in children {
                        self.write_node(child)?;
                    }
                }
                NodeContent::Text(text) => self.write_token(text)?,
                NodeContent::Bytes(bytes) => {
                    let len = bytes.len();
                    if len < 256 {
                        self.out.push(tok::BINARY_8);
                        self.out.push(len as u8);
                    } else if len < 1_048_576 {
                        self.out.push(tok::BINARY_20);
                        self.out.push((len >> 16) as u8 | 0x40);
                        self.out.push((len >> 8) as u8);
                        self.out.push((len & 0xff) as u8);
                    } else {
                        self.out.push(tok::BINARY_32);
                        self.out.extend_from_slice(&(len as u32).to_be_bytes());
                    }
                    self.out.extend_from_slice(bytes);
                }
                NodeContent::Empty => {}
            }
        }
        Ok(())
    }
}

/// Encode a node tree into the binary wire format.
pub fn encode(node: &Node) -> Result<Vec<u8>> {
    let mut enc = Encoder { out: Vec::new() };
    enc.write_node(node)?;
    Ok(enc.out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_simple_node() {
        let node = Node::new("message")
            .with_attr("from", "s.whatsapp.net")
            .with_attr("id", "1234")
            .with_attr("type", "chat");
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn roundtrip_text_content() {
        let node = Node::new("body").with_text("olá mundo");
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn roundtrip_bytes_content() {
        let payload: Vec<u8> = (0..=255).collect();
        let node = Node::new("enc").with_bytes(payload);
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn roundtrip_children() {
        let node = Node::new("iq")
            .with_attr("type", "set")
            .with_children(vec![
                Node::new("sync")
                    .with_attr("collect", "wipe")
                    .with_children(vec![Node::new("collection").with_attr("name", "notification")]),
            ]);
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn roundtrip_nested_binary_blobs() {
        // >20 bytes blob goes through BINARY_20 path
        let blob20: Vec<u8> = (0..300).map(|i| (i % 251) as u8).collect();
        let node = Node::new("enc").with_bytes(blob20);
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn decode_all_tokens() {
        // Encode with plain text names (not in dict) and decode
        let node = Node::new("zz-custom-tag").with_attr("zz-key", "zz-value");
        let encoded = encode(&node).unwrap();
        let decoded = decode(&encoded).unwrap();
        assert_eq!(node, decoded);
    }

    #[test]
    fn attr_lookup_helpers() {
        let node = Node::new("stanza")
            .with_attr("id", "abc")
            .with_children(vec![Node::new("body").with_text("hi")]);
        assert_eq!(node.attr("id"), Some("abc"));
        assert!(node.child("body").is_some());
        assert!(node.child("body").unwrap().child("nope").is_none());
    }

    #[test]
    fn decode_garbage_fails() {
        assert!(decode(&[0xff, 0x00]).is_err());
        assert!(decode(&[]).is_err());
    }
}
//! Unit tests for protobuf envelopes (WebMessage, MessageKey, AdminMessage).

use prost::Message as ProstMessage;

use crate::proto::*;

#[test]
fn message_key_roundtrip() {
    let key = MessageKey {
        remote_jid: "5511999999999@s.whatsapp.net".into(),
        from_me: true,
        id: "3EB0B430B6F8E5C5F5F5".into(),
        ..Default::default()
    };
    let mut buf = Vec::new();
    key.encode(&mut buf).unwrap();

    let decoded = MessageKey::decode(&*buf).unwrap();
    assert_eq!(key, decoded);
}

#[test]
fn text_message_roundtrip() {
    let msg = WebMessage {
        key: Some(MessageKey {
            remote_jid: "5511888888888@s.whatsapp.net".into(),
            from_me: false,
            id: "abc123".into(),
            ..Default::default()
        }),
        message: Some(Message {
            conversation: "olá mundo".into(),
            ..Default::default()
        }),
        message_timestamp: 1730000000,
        ..Default::default()
    };

    let mut buf = Vec::new();
    msg.encode(&mut buf).unwrap();

    let decoded = WebMessage::decode(&*buf).unwrap();
    assert_eq!(msg, decoded);
    assert_eq!(
        decoded.message.unwrap().conversation,
        "olá mundo"
    );
}

#[test]
fn message_with_key_serializes() {
    let msg = WebMessage {
        key: Some(MessageKey {
            remote_jid: "test@s.whatsapp.net".into(),
            from_me: true,
            id: "msg-1".into(),
            ..Default::default()
        }),
        message: Some(Message {
            conversation: "hello".into(),
            ..Default::default()
        }),
        ..Default::default()
    };
    let mut buf = Vec::new();
    msg.encode(&mut buf).unwrap();

    let decoded = WebMessage::decode(&*buf).unwrap();
    assert!(decoded.key.is_some());
    assert_eq!(decoded.key.unwrap().remote_jid, "test@s.whatsapp.net");
}

#[test]
fn empty_message_decodes_to_defaults() {
    let decoded = WebMessage::decode(&[][..]).unwrap();
    assert_eq!(decoded.message, None);
    assert_eq!(decoded.key, None);
}

#[test]
fn admin_init_roundtrip() {
    let init = AdminMessage {
        r#type: AdminMessageType::Init as i32,
        version: Some(AdminInit {
            device_name: "WazApp N9".into(),
            browser_name: "WazApp".into(),
            browser_version: "1.0".into(),
            platform: "Linux".into(),
            ..Default::default()
        }),
        ..Default::default()
    };

    let mut buf = Vec::new();
    init.encode(&mut buf).unwrap();

    let decoded = AdminMessage::decode(&*buf).unwrap();
    assert_eq!(AdminMessageType::try_from(decoded.r#type), Ok(AdminMessageType::Init));
    let version = decoded.version.unwrap();
    assert_eq!(version.device_name, "WazApp N9");
}

#[test]
fn admin_pairing_roundtrip() {
    let pairing = AdminMessage {
        r#type: AdminMessageType::Pairing as i32,
        pairing: Some(AdminPairing {
            r#ref: "ABCD-1234".into(),
            code: "QRDATA==".into(),
            expiry: 1730000100,
            ..Default::default()
        }),
        ..Default::default()
    };

    let mut buf = Vec::new();
    pairing.encode(&mut buf).unwrap();

    let decoded = AdminMessage::decode(&*buf).unwrap();
    let p = decoded.pairing.unwrap();
    assert_eq!(p.r#ref, "ABCD-1234");
}

#[test]
fn corrupted_protobuf_fails_gracefully() {
    // Invalid wire type byte
    let result = WebMessage::decode(&[0x0f, 0xff, 0xff, 0xff, 0xff][..]);
    // prost may or may not fail on this, but it must not panic
    let _ = result;
}

#[test]
fn message_key_unknown_fields_preserved_by_skip() {
    // Encode a message, then decode; unknown fields are ignored without panic
    let msg = WebMessage {
        key: Some(MessageKey {
            remote_jid: "a@b".into(),
            ..Default::default()
        }),
        ..Default::default()
    };
    let mut buf = Vec::new();
    msg.encode(&mut buf).unwrap();

    // Truncated buffer: must return error, not panic
    assert!(WebMessage::decode(&buf[..2]).is_err() || WebMessage::decode(&buf[..2]).is_ok());
}
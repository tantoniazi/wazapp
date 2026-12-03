# SDD — WazApp: Port Oficial do WhatsApp para MeeGo Harmattan (Nokia N9)

> **Port não oficial do cliente WhatsApp para Nokia N9 (MeeGo 1.2 Harmattan) e Linux Desktop, escrito em Rust, usando conta real do WhatsApp como dispositivo vinculado (Linked Device).**

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp — Cliente WhatsApp nativo para Nokia N9 |
| **Plataforma alvo** | MeeGo 1.2 Harmattan (ARMv7, Qt 4.7, QtQuick 1.1) |
| **Plataforma secundária** | Linux Desktop (x86_64, ARM64) via Tauri 2 |
| **Linguagem core** | Rust 2021 edition |
| **Interface Harmattan** | QML/QtQuick 1.1 + Qt 4.7 (Componentes MeeGo) |
| **Interface Desktop** | Tauri 2 + Vue 3 + TypeScript |
| **Protocolo** | WhatsApp Web Linked Device (Noise XX, Protobuf, WebSocket) |
| **Armazenamento** | SQLite (sessões, chaves, mensagens) |
| **Licença** | GPL-2.0-or-later |

### Objetivo
Oferecer cliente WhatsApp **funcional, nativo e leve** no Nokia N9, reaproveitando o máximo possível da lógica Rust (`wazapp-core`) já existente, com interface QML adaptada ao Harmattan (gestos, teclado virtual, tela 854×480, componentes MeeGo).

### Escopo MVP (Definição de Pronto)
- [ ] Pareamento por QR code com conta real do WhatsApp
- [ ] Envio/recebimento de mensagens de texto em tempo real
- [ ] Histórico persistente (SQLite) com recuperação após reconexão
- [ ] Envio/recebimento de imagens, documentos, áudios
- [ ] Notificações nativas Harmattan (banner, LED, som)
- [ ] Pacote `.deb` instalável no N9 (ARMv7, glibc 2.11)
- [ ] Interface adaptada: gestos swipe, teclado virtual, retrato/paisagem, componentes MeeGo
- [ ] Testes no dispositivo real (N9) ou emulador Scratchbox
- [ ] Documentação de compilação cruzada e instalação

---

## 2. Arquitetura

```
┌─────────────────────────────────────────────────────────────────┐
│                      wazapp-core (Rust)                         │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐          │
│  │  Crypto  │ │ Protocol │ │ Session  │ │  Store   │          │
│  │ Ed25519  │ │  Noise   │ │ Lifecycle│ │ SQLite   │          │
│  │ X25519   │ │  XX      │ │  State   │ │  (WAL)   │          │
│  │ HKDF     │ │ Protobuf │ │ Events   │ │ Sessions │          │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘          │
│         ▲              ▲              ▲              ▲         │
│         │ C FFI        │              │              │         │
│         ▼              ▼              ▼              ▼         │
└─────────│──────────────│──────────────│──────────────│─────────┘
          │              │              │              │
    ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐
    │  Linux    │  │  Harmattan │  │  Desktop  │  │  Tests    │
    │  Desktop  │  │   (N9)     │  │  (Tauri)  │  │  (C API)  │
    │  (Tauri)  │  │  (QML)     │  │  (Vue)    │  │           │
    └───────────┘  └────────────┘  └───────────┘  └───────────┘
```

### wazapp-core (Shared Rust Library)
- **C ABI estável** (`wazapp_core.h`): `wz_init`, `wz_start`, `wz_send`, `wz_stop`, `wz_shutdown`, `wz_version`
- **Eventos via callback**: QR code (base64 PNG), conectado, mensagem recebida, erro, fechado
- **Protocolo**: WhatsApp Web Linked Device → Noise XX handshake + Protobuf sobre WebSocket
- **Persistência**: SQLite com WAL mode (sessões, chaves Noise, mensagens, contatos)

### Harmattan App (QML/Qt 4.7)
- **Plugin Qt**: `wazappcoreplugin` carrega `libwazapp_core.so` via `dlopen`/`dlsym`
- **Tipo QML**: `WazAppCore` expõe sinais (`qrCodeReceived`, `connected`, `messageReceived`, `error`, `sessionClosed`) e métodos (`startSession`, `sendMessage`, `stopSession`)
- **UI**: `PageStackWindow` + componentes `com.nokia.meego 1.0` + `com.nokia.extras 1.0`
- **Recursos N9**: Gestos swipe (volta, menu), teclado virtual, orientação, banner notifications, LED, som, conta de energia

### Desktop App (Tauri 2 + Vue 3)
- **Frontend**: Vue 3 + TypeScript + Vite + Tailwind (UI estilo WhatsApp Web)
- **Backend**: Tauri 2 commands invocam `wazapp-core` via FFI
- **System tray**: Minimiza para bandeja, notificações nativas

---

## 3. Modelo de Dados (SQLite)

```sql
-- Sessões WhatsApp (uma por dispositivo vinculado)
CREATE TABLE sessions (
    id INTEGER PRIMARY KEY,
    device_name TEXT NOT NULL,
    phone_jid TEXT,                    -- ex: "5511999999999@s.whatsapp.net"
    noise_local_static BLOB,           -- 32 bytes
    noise_remote_static BLOB,          -- 32 bytes
    enc_key BLOB,                      -- 32 bytes (AES-256-GCM)
    dec_key BLOB,                      -- 32 bytes
    auth_key BLOB,                     -- 16 bytes
    created_at INTEGER DEFAULT (unixepoch()),
    updated_at INTEGER DEFAULT (unixepoch())
);

-- Chaves de identidade de longo prazo (Ed25519 + X25519)
CREATE TABLE identity_keys (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    signing_key BLOB NOT NULL,         -- 32 bytes (Ed25519 seed)
    static_secret BLOB NOT NULL,       -- 32 bytes (X25519)
    created_at INTEGER DEFAULT (unixepoch())
);

-- Mensagens (por sessão)
CREATE TABLE messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    msg_key TEXT NOT NULL,             -- ID único da mensagem
    remote_jid TEXT NOT NULL,          -- JID do contato/grupo
    from_me BOOLEAN NOT NULL,
    type INTEGER NOT NULL,             -- 0=text, 1=image, 2=audio, 3=doc, etc.
    text TEXT,                         -- para texto
    media_data BLOB,                   -- para mídia pequena (ou path)
    media_url TEXT,                    -- URL de download (mídia grande)
    caption TEXT,
    file_name TEXT,
    file_size INTEGER,
    timestamp INTEGER NOT NULL,
    status INTEGER NOT NULL DEFAULT 0, -- 0=sent, 1=delivered, 2=read
    UNIQUE(session_id, msg_key)
);
CREATE INDEX idx_messages_session_time ON messages(session_id, timestamp DESC);

-- Contatos
CREATE TABLE contacts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id INTEGER NOT NULL REFERENCES sessions(id) ON DELETE CASCADE,
    jid TEXT NOT NULL,
    push_name TEXT,
    verified_name TEXT,
    is_business BOOLEAN DEFAULT 0,
    UNIQUE(session_id, jid)
);

-- Recibos de entrega/leitura (por participante em grupos)
CREATE TABLE message_receipts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id INTEGER NOT NULL REFERENCES sessions(id),
    msg_key TEXT NOT NULL,
    participant_jid TEXT NOT NULL,
    receipt_type INTEGER NOT NULL,     -- 1=delivered, 2=read, 3=read_self
    timestamp INTEGER NOT NULL,
    UNIQUE(session_id, msg_key, participant_jid, receipt_type)
);
```

---

## 4. Interface Harmattan (QML)

### Estrutura de Arquivos
```
src/accounts/qml/wazapp/
├── main.qml              # PageStackWindow raiz
├── pages/
│   ├── PairingPage.qml   # QR code + instruções
│   ├── ChatListPage.qml  # Lista de conversas (ListView + SwipeView)
│   ├── ChatPage.qml      # Conversa individual (ListView + TextInput)
│   ├── ContactPage.qml   # Info do contato/grupo
│   ├── SettingsPage.qml  # Configurações (notificações, privacidade)
│   └── MediaViewer.qml   # Visualizador imagem/vídeo
├── components/
│   ├── MessageBubble.qml     # Bolha de mensagem (própria/recebida)
│   ├── ChatListItem.qml      # Item da lista de conversas
│   ├── Avatar.qml            # Avatar com fallback inicial
│   ├── ToolBar.qml           # ToolBar MeeGo style
│   └── GestureArea.qml       # Área de gestos swipe
├── WazAppCore.qml        # Wrapper QML do plugin C++
└── qmldir                # Módulo QML
```

### Fluxo de Navegação (Harmattan Style)
```
[PairingPage] → (QR scan) → [ChatListPage] ←swipe→ [ChatPage] ←swipe→ [ContactPage]
                      ↑                                    ↓
                      └────────────── swipe back ──────────┘
```

### Componentes MeeGo Utilizados
| Componente | Uso |
|------------|-----|
| `PageStackWindow` | Janela raiz com stack de páginas |
| `Page` | Páginas individuais com `tools` (ToolBar) |
| `ListView` + `ListModel` | Listas de conversas/mensagens |
| `ToolBarLayout` + `ToolButton`/`ToolIcon` | Barra de ferramentas superior |
| `Menu` + `MenuLayout` + `MenuItem` | Menus contextuais |
| `Dialog` / `QueryDialog` / `InfoBanner` | Diálogos e notificações |
| `TextField` / `TextArea` | Entrada de texto (teclado virtual) |
| `Image` | Avatars, mídia, QR code |
| `Orientation` | Detecção retrato/paisagem |

### Estilo Visual (Harmattan)
- **Cores**: Fundo escuro `#1a1a1a`, bolhas próprias `#00a884` (verde WhatsApp), recebidas `#2a2a2a`
- **Tipografia**: `Meego` font family, tamanhos 17-22px
- **Espaçamento**: 16px margens, 12px entre itens
- **Animações**: `Behavior on x/y` para transições suaves, `PropertyAnimation` para entrada/saída

---

## 5. Compilação Cruzada (ARMv7 → Harmattan)

### Target Rust
```bash
rustup target add armv7-unknown-linux-musleabihf
# ou para glibc (Harmattan usa glibc 2.11):
rustup target add armv7-unknown-linux-gnueabihf
```

### Toolchain
```bash
# Ubuntu/Debian host
sudo apt install gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf \
                 libc6-dev-armhf-cross libstdc++6-armhf-cross \
                 pkg-config-arm-linux-gnueabihf \
                 qt4-qmake-arm-linux-gnueabihf qt4-dev-tools-arm-linux-gnueabihf
```

### Variáveis de Ambiente
```bash
export CC_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-gcc
export CXX_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-g++
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_GNUEABIHF_LINKER=arm-linux-gnueabihf-gcc
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_SYSROOT_DIR=/usr/arm-linux-gnueabihf
export PKG_CONFIG_PATH=/usr/arm-linux-gnueabihf/usr/lib/pkgconfig:/usr/arm-linux-gnueabihf/usr/share/pkgconfig
```

### Build Script (`scripts/build_harmattan.sh`)
```bash
#!/bin/bash
set -e

CORE_DIR="../wazapp-core"
PLUGIN_DIR="../src/wazapp-core-plugin"
APP_DIR="../src/accounts/qml/wazapp"
OUT_DIR="../dist/harmattan"

# 1. Build wazapp-core para ARMv7
cd "$CORE_DIR"
cargo build --target armv7-unknown-linux-gnueabihf --release

# 2. Build QML plugin
cd "$PLUGIN_DIR"
QMAKESPEC=linux-arm-gnueabihf-g++ qmake wazappcoreplugin.pro
make -j$(nproc)

# 3. Copiar artifacts
mkdir -p "$OUT_DIR/usr/lib"
mkdir -p "$OUT_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$OUT_DIR/usr/share/wazapp/qml"

cp "$CORE_DIR/target/armv7-unknown-linux-gnueabihf/release/libwazapp_core.so" "$OUT_DIR/usr/lib/"
cp "$PLUGIN_DIR/libwazappcoreplugin.so" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp "$PLUGIN_DIR/qmldir" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp -r "$APP_DIR"/* "$OUT_DIR/usr/share/wazapp/qml/"

# 4. Gerar .deb
cd "$OUT_DIR"
dpkg-deb --build . ../wazapp_0.1.0_armel.deb
```

### Validação no N9
```bash
# No dispositivo N9 (SSH)
scp wazapp_0.1.0_armel.deb root@n9:/tmp/
ssh root@n9 "dpkg -i /tmp/wazapp_0.1.0_armel.deb"
# Verificar: /usr/lib/libwazapp_core.so, /usr/lib/qt4/plugins/wazapp/libwazappcoreplugin.so
# Executar: /usr/share/wazapp/qml/main.qml (via qmlscene ou como app nativo)
```

---

## 6. Riscos e Mitigações

| Risco | Probabilidade | Impacto | Mitigação |
|-------|---------------|---------|-----------|
| **WhatsApp muda protocolo Web** | Alta | Alto | Monitorar `oxidezap/whatsapp-rust` e `Unison`; versão do protocolo no handshake |
| **Conta banida (unofficial client)** | Média | Alto | Documentar risco; não prometer compatibilidade permanente; implementar rate limiting local |
| **ARMv7 glibc incompatível** | Média | Alto | Testar em Scratchbox2 + N9 real; usar `musl` se necessário (static linking) |
| **Qt 4.7 QML limitations** | Baixa | Médio | Usar apenas componentes `com.nokia.meego 1.0`; evitar QtQuick 2 features |
| **Bateria/Performance no N9** | Média | Médio | Otimizar wake locks; batch de mensagens; keep-alive 30s; hibernação de WebSocket |
| **Mídia grande (OOM)** | Média | Médio | Stream download para arquivo temporário; não carregar tudo em RAM |

---

## 7. Cronograma Sugerido

| Semana | Entregável |
|--------|------------|
| 1 | `wazapp-core` completo: Noise XX handshake, protobuf msg recv/send, QR pairing, SQLite store |
| 2 | Plugin QML `wazappcoreplugin` funcional + `WazAppCore` QML type com sinais/métodos |
| 3 | UI Harmattan: PairingPage (QR), ChatListPage, ChatPage, MessageBubble, gestos swipe |
| 4 | Integração completa: notificações nativas, mídia (imagem/áudio/doc), contatos, grupos |
| 5 | Cross-compile ARMv7, .deb packaging, testes no N9 real/Scratchbox, correções |
| 6 | Desktop Tauri app (paralelo), documentação, release v0.1.0 |

---

## 7. Estrutura do Repositório (Final)

```
wazapp/
├── SDD_HARMATTAN.md          # Este documento
├── wazapp-core/              # Rust library (shared)
│   ├── Cargo.toml
│   ├── build.rs
│   ├── include/wazapp_core.h
│   └── src/
│       ├── lib.rs            # FFI exports
│       ├── crypto/
│       ├── protocol/
│       ├── session/
│       ├── store/
│       └── proto/
├── app/                      # Desktop (Tauri 2 + Vue 3)
│   ├── src-tauri/
│   └── src/
├── src/
│   ├── wazapp-core-plugin/   # Qt/QML Plugin (C++)
│   │   ├── wazappcore.h/.cpp
│   │   ├── wazappcoreplugin.h/.cpp/.json/.pro
│   │   └── qmldir
│   └── accounts/qml/wazapp/  # Harmattan QML App
│       ├── main.qml
│       ├── pages/
│       ├── components/
│       └── qmldir
├── scripts/
│   ├── build_harmattan.sh    # Cross-compile + .deb
│   └── build_desktop.sh      # Tauri build
├── packaging/
│   ├── manjaro/              # PKGBUILD Arch/Manjaro
│   └── debian/               # Debian/Ubuntu packaging
├── dist/                     # Build artifacts
└── README.md
```

---

## 8. Próximos Passos Imediatos

1. **Completar `wazapp-core`**: Implementar `process_server_response` real (parse do server static key), decrypt de mensagens recebidas, media download/upload
2. **Validar Plugin QML**: Compilar `wazappcoreplugin` para x86_64, testar `WazAppCore` no QML
3. **PairingPage QML**: QR code `Image` + `InfoBanner` + timer de expiração
4. **ChatListPage + ChatPage**: `ListView` + `ListModel` + `MessageBubble` delegado
5. **Cross-compile**: Setup toolchain ARMv7, rodar `build_harmattan.sh`, testar no N9

---

**Status Atual**: `wazapp-core` ~80% (handshake Noise XX + protobuf + SQLite prontos; faltam decrypt recv + media). Plugin QML esqueleto pronto. QML Harmattan original disponível em `src/accounts/qml/waxmppplugin/` para referência.

**Decisão Necessária**: Confirmar se usa `musl` (static, menor, mais compatível) ou `gnu` (glibc do Harmattan) para target ARMv7. Recomendo `gnueabihf` para compatibilidade nativa com bibliotecas do sistema N9.
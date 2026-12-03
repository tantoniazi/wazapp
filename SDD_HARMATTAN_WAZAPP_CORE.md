# SDD — WazApp: Harmattan QML Consumindo wazapp-core (Nokia N9)

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #6 — Harmattan: QML atual consumindo o núcleo Rust  
> **Labels**: `epic/harmattan`, `fase-3`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp — Cliente WhatsApp nativo para Nokia N9 |
| **Plataforma Alvo** | MeeGo 1.2 Harmattan (ARMv7, Qt 4.7.4, QtQuick 1.1, 256-512 MB RAM) |
| **Backend Atual** | Python + Yowsup (legacy) |
| **Novo Backend** | **`wazapp-core` (Rust) via FFI C ABI** |
| **Interface** | QML/QtQuick 1.1 + `com.nokia.meego 1.0` |
| **Armazenamento** | SQLite (WAL) — sessões, chaves, mensagens |
| **Licença** | GPL-2.0-or-later |

### Arquitetura Atual vs Nova

```
ANTES (Python/Yowsup)                    DEPOIS (wazapp-core via FFI)
┌─────────────────────┐                  ┌─────────────────────┐
│   QML UI (N9)       │                  │   QML UI (N9)       │
│   ──────────────    │                  │   ──────────────    │
│   Python/Yowsup     │   ──────►        │   WazAppCore QML    │
│   (processo ext.)   │     FFI          │   Plugin (C++)      │
└─────────────────────┘                  │   ──────────────    │
                                         │   wazapp-core (Rust)│
                                         └─────────────────────┘
```

---

## 2. wazapp-core (Rust) — FFI para Harmattan

### 2.1 C ABI Estável (`wazapp_core.h`)

```c
// Eventos passados ao callback
typedef enum {
    WZ_EVENT_QR_CODE      = 1,  // payload: base64 PNG
    WZ_EVENT_CONNECTED    = 2,  // payload: empty
    WZ_EVENT_MESSAGE      = 3,  // payload: "jid|text|timestamp"
    WZ_EVENT_ERROR        = 4,  // payload: error string
    WZ_EVENT_CLOSED       = 5,  // payload: empty
} wz_event_type_t;

typedef void (*wz_event_callback_t)(uint32_t event_type, const char* payload);

// Inicialização
int wz_init(void);

// Inicia sessão (QR pairing ou resume)
// callback: recebe eventos (QR, connected, message, error, closed)
// device_name: nome do device para WhatsApp Web (ex: "WazApp N9")
// Retorna: session_id (>=0) ou erro negativo
int wz_start(wz_event_callback_t callback, const char* device_name);

// Envia mensagem de texto
int wz_send(int session_id, const char* jid, const char* text);

// Para sessão
int wz_stop(int session_id);

// Shutdown
int wz_shutdown(void);

// Versão
const char* wz_version(void);

// NOVO: Verifica se sessão salva existe
int wz_has_session(int session_id);

// NOVO: Resume sessão salva (carrega Noise keys, reconecta sem QR)
int wz_resume_session(wz_event_callback_t callback, const char* device_name, int session_id);
```

### 2.2 SessionManager — Resume Logic

```rust
// wazapp-core/src/session/mod.rs
impl SessionManager {
    /// Resume a saved session by ID (loads Noise keys, reconnects without QR)
    pub fn resume_session(
        &self,
        session_id: u32,
        device_name: String,
        callback: extern "C" fn(u32, *const libc::c_char),
    ) -> Result<u32> {
        if !self.store.has_session(session_id)? {
            anyhow::bail!("Session {} not found in store", session_id);
        }
        // ... spawn task with run_session_resume
    }
}

async fn run_session_resume(...) -> Result<()> {
    // Force resume - MUST have saved session data
    if client.has_saved_session() {
        client.connect().await?;  // Uses saved Noise keys
    } else {
        anyhow::bail!("No saved session data to resume");
    }
    client.run().await?;
}
```

### 2.3 Persistência de Sessão (SQLite)

```rust
// wazapp-core/src/store/mod.rs — Chaves salvas no handshake completo
pub fn save_session(
    &self,
    session_id: u32,
    device_name: &str,
    noise_local_static: Option<&[u8; 32]>,
    noise_remote_static: Option<&[u8; 32]>,
    enc_key: Option<&[u8; 32]>,
    dec_key: Option<&[u8; 32]>,
    auth_key: Option<&[u8; 16]>,
) -> Result<()> { ... }

pub fn load_session(&self, session_id: u32) -> Result<Option<SessionData>> { ... }
```

---

## 3. WazAppCore QML Plugin (C++)

### 3.1 API QML (`WazAppCore`)

```cpp
// src/wazapp-core-plugin/wazappcore.h
class WazAppCore : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool initialized READ initialized NOTIFY initializedChanged)
    Q_PROPERTY(QString version READ version CONSTANT)

public:
    explicit WazAppCore(QObject *parent = nullptr);
    ~WazAppCore();

    bool initialized() const;
    QString version() const;

    // Inicia nova sessão (QR pairing)
    Q_INVOKABLE int startSession(QJSValue callback, QString deviceName = "WazApp N9");

    // NOVO: Resume sessão salva
    Q_INVOKABLE int resumeSession(QJSValue callback, QString deviceName = "WazApp N9", int sessionId = 1);

    // NOVO: Verifica se sessão salva existe
    Q_INVOKABLE bool hasSession(int sessionId = 1);

    Q_INVOKABLE bool sendMessage(int sessionId, QString jid, QString text);
    Q_INVOKABLE bool stopSession(int sessionId);
    Q_INVOKABLE void shutdown();

signals:
    void qrCodeReceived(QString base64Png);
    void connected(int sessionId);
    void messageReceived(int sessionId, QString jid, QString text, qint64 timestamp);
    void error(int sessionId, QString error);
    void sessionClosed(int sessionId);
    void initializedChanged();
};
```

### 3.2 Implementação do Callback FFI

```cpp
// src/wazapp-core-plugin/wazappcore.cpp
static WazAppCore *g_instance = nullptr;

WazAppCore::WazAppCore(QObject *parent) : QObject(parent) {
    g_instance = this;
    int result = wz_init();
    if (result == 0) {
        m_initialized = true;
        emit initializedChanged();
    }
}

int WazAppCore::startSession(const QJSValue &callback, QString deviceName) {
    if (!m_initialized) return -1;
    if (!callback.isCallable()) return -2;

    QByteArray deviceNameUtf8 = deviceName.toUtf8();
    int sessionId = wz_start(staticEventCallback, deviceNameUtf8.constData());
    
    if (sessionId >= 0) {
        m_callbacks[sessionId] = callback;
    }
    return sessionId;
}

int WazAppCore::resumeSession(const QJSValue &callback, QString deviceName, int sessionId) {
    if (!m_initialized) return -1;
    if (!callback.isCallable()) return -2;

    QByteArray deviceNameUtf8 = deviceName.toUtf8();
    int result = wz_resume_session(staticEventCallback, deviceNameUtf8.constData(), sessionId);
    
    if (result >= 0) {
        m_callbacks[result] = callback;
    }
    return result;
}

bool WazAppCore::hasSession(int sessionId) {
    if (!m_initialized) return false;
    return wz_has_session(sessionId) > 0;
}

static void staticEventCallback(uint32_t eventType, const char *payload) {
    if (g_instance) {
        QString payloadStr = payload ? QString::fromUtf8(payload) : QString();
        QMetaObject::invokeMethod(g_instance, "handleEvent", 
            Qt::QueuedConnection,
            Q_ARG(uint32_t, eventType),
            Q_ARG(QString, payloadStr));
    }
}

void WazAppCore::handleEvent(uint32_t eventType, const QString &payload) {
    switch (eventType) {
        case WZ_EVENT_QR_CODE:
            emit qrCodeReceived(payload);
            break;
        case WZ_EVENT_CONNECTED:
            emit connected(0); // Broadcast to all callbacks
            break;
        case WZ_EVENT_MESSAGE: {
            QStringList parts = payload.split('|');
            if (parts.size() >= 3) {
                emit messageReceived(0, parts[0], parts[1], parts[2].toLongLong());
            }
            break;
        }
        case WZ_EVENT_ERROR:
            emit error(0, payload);
            break;
        case WZ_EVENT_CLOSED:
            emit sessionClosed(0);
            break;
    }
}
```

### 3.3 qmldir

```
module WazAppCore
plugin wazappcoreplugin
classname WazAppCorePlugin
typeinfo wazappcoreplugin.qmltypes
```

---

## 4. QML App (Harmattan) — Integração

### 4.1 main.qml — Fluxo de Sessão

```qml
// src/accounts/qml/wazapp/main.qml
import QtQuick 1.1
import com.nokia.meego 1.0
import com.nokia.extras 1.0
import WazAppCore 1.0

PageStackWindow {
    id: appWindow
    initialPage: splashPage

    WazAppCore {
        id: wazappCore
        onInitializedChanged: {
            if (wazappCore.initialized) {
                console.log("WazAppCore pronto, versão:", wazappCore.version)
                checkAndStartSession()
            }
        }
        onQrCodeReceived: {
            qrImage.source = "data:image/png;base64," + base64Png
            pairingPage.show()
            qrCodeTimer.start()
        }
        onConnected: {
            pairingPage.hide()
            appWindow.pageStack.push(chatListPage)
            loadConversations()
        }
        onMessageReceived: handleIncomingMessage(jid, text, timestamp)
        onError: showError(error)
        onSessionClosed: {
            showError("Sessão encerrada")
            appWindow.pageStack.pop(null)
        }
    }

    property int currentSessionId: -1
    property variant conversationsModel: ListModel {}
    property variant messagesModel: ListModel {}
    property string currentJid: ""
    property string currentContactName: ""

    Timer {
        id: qrCodeTimer
        interval: 60000
        onTriggered: {
            pairingPage.showError("QR code expirado. Tentando novamente...")
            wazappCore.stopSession(currentSessionId)
            startSession()
        }
    }

    function checkAndStartSession() {
        if (wazappCore.initialized) {
            // Verifica se tem sessão salva para resumir
            if (wazappCore.hasSession(1)) {
                console.log("Sessão salva encontrada, retomando...")
                resumeSession()
            } else {
                console.log("Nenhuma sessão salva, iniciando nova...")
                startSession()
            }
        }
    }

    function startSession() {
        if (wazappCore.initialized) {
            currentSessionId = wazappCore.startSession(qrCallback, "WazApp N9")
            if (currentSessionId < 0) showError("Falha ao iniciar sessão: " + currentSessionId)
        }
    }

    function resumeSession() {
        if (wazappCore.initialized) {
            currentSessionId = wazappCore.resumeSession(qrCallback, "WazApp N9", 1)
            if (currentSessionId < 0) {
                showError("Falha ao retomar sessão: " + currentSessionId)
                startSession()
            }
        }
    }

    function qrCallback(eventType, payload) {
        console.log("QR Callback:", eventType, payload ? payload.substr(0, 50) : "")
    }

    function sendMessage(jid, text) {
        if (currentSessionId >= 0) wazappCore.sendMessage(currentSessionId, jid, text)
    }

    function loadConversations() { /* ... */ }
    function handleIncomingMessage(jid, text, timestamp) { /* ... */ }
    function showError(text) { errorBanner.bannerText = text; errorBanner.show() }
    function showNotification(text) { notification.bannerText = text; notification.show() }

    // PairingPage, ChatListPage, ChatPage, SettingsPage...
    // (Componentes existentes adaptados para usar wazappCore)
}
```

### 4.2 PairingPage.qml — QR Code

```qml
Page {
    id: pairingPage
    tools: ToolBarLayout {
        ToolIcon {
            platformIconId: "toolbar-close"
            onClicked: {
                wazappCore.stopSession(currentSessionId)
                Qt.quit()
            }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 20

        Image { id: logoImage; source: "images/wazapp-logo.png"; width: 80; height: 80 }

        Text { text: "WazApp"; font.pixelSize: 28; font.bold: true; color: "white" }

        Text {
            text: "Escaneie o QR code com seu WhatsApp"
            font.pixelSize: 18; color: "#cccccc"
            anchors.horizontalCenter: parent.horizontalCenter
        }

        Rectangle {
            id: qrContainer; width: 280; height: 280
            anchors.horizontalCenter: parent.horizontalCenter
            color: "white"; radius: 8; border.width: 2; border.color: "#333333"

            Image {
                id: qrImage; anchors.centerIn: parent
                width: 256; height: 256; fillMode: Image.PreserveAspectFit
            }
            Text {
                id: qrWaitingText; text: "Gerando QR code..."
                anchors.centerIn: parent; color: "#666666"
                visible: qrImage.source === ""
            }
        }

        Text {
            text: "1. Abra WhatsApp no celular\n2. Aparelhos conectados → Conectar aparelho\n3. Aponte a câmera para o código"
            font.pixelSize: 14; color: "#888888"
            anchors.horizontalCenter: parent.horizontalCenter
        }

        ProgressBar {
            id: qrProgress; width: parent.width - 40
            anchors.horizontalCenter: parent.horizontalCenter
            indeterminate: true; visible: qrImage.source === ""
        }
    }

    function show() { qrImage.source = ""; qrWaitingText.visible = true; qrProgress.visible = true; qrCodeTimer.start(); appWindow.pageStack.push(pairingPage) }
    function hide() { qrCodeTimer.stop(); qrProgress.visible = false }
}
```

---

## 5. Build & Deploy Harmattan

### 5.1 Build Script

```bash
# scripts/build_harmattan.sh
#!/bin/bash
set -e

echo "=== Building WazApp for Harmattan (ARMv7) ==="

PROJECT_ROOT="$(dirname "$0")/.."
CORE_DIR="$PROJECT_ROOT/wazapp-core"
PLUGIN_DIR="$PROJECT_ROOT/src/wazapp-core-plugin"
APP_DIR="$PROJECT_ROOT/src/accounts/qml/wazapp"
OUT_DIR="$PROJECT_ROOT/dist/harmattan"
PACKAGE_DIR="$PROJECT_ROOT/dist/harmattan-package"

# 1. Build wazapp-core para ARMv7
cd "$CORE_DIR"
cargo build --target armv7-unknown-linux-gnueabihf --release

# 2. Build QML plugin
cd "$PLUGIN_DIR"
QMAKESPEC=linux-arm-gnueabihf-g++ qmake wazappcoreplugin.pro
make -j$(nproc)

# 3. Copy artifacts
mkdir -p "$OUT_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$OUT_DIR/usr/share/wazapp/qml"
mkdir -p "$OUT_DIR/usr/share/wazapp/images"
mkdir -p "$OUT_DIR/usr/share/applications"
mkdir -p "$OUT_DIR/usr/share/icons/hicolor/80x80/apps"

cp "$CORE_DIR/target/armv7-unknown-linux-gnueabihf/release/libwazapp_core.so" "$OUT_DIR/usr/lib/"
cp "$CORE_DIR/include/wazapp_core.h" "$OUT_DIR/usr/include/"
cp "$PLUGIN_DIR/libwazappcoreplugin.so" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp "$PLUGIN_DIR/qmldir" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp -r "$APP_DIR"/* "$OUT_DIR/usr/share/wazapp/qml/"
cp "$APP_DIR/images/wazapp-logo.png" "$OUT_DIR/usr/share/icons/hicolor/80x80/apps/wazapp.png"
cp "$APP_DIR/images/wazapp-logo.png" "$OUT_DIR/usr/share/pixmaps/wazapp.png"

# 4. Create .deb
# ... (DEBIAN/control, postinst, aegis manifest, etc.)
```

### 5.2 DEBIAN/control (Harmattan)

```
Package: wazapp
Version: 1.0.0
Architecture: armel
Section: user/communication
Priority: optional
Depends: libc6 (>= 2.11), libstdc++6 (>= 4.5), libqt4-declarative (>= 4.7), 
         libqt4-network (>= 4.7), libqtcore4 (>= 4.7), libqtgui4 (>= 4.7),
         libsqlite3-0, libssl1.0.0, qmlscene
Maintainer: WazApp Team <tarek@wazapp.im>
Description: WazApp - WhatsApp client for Nokia N9
 Unofficial WhatsApp client for MeeGo Harmattan.
 Implements WhatsApp Web Linked Device protocol via Rust core.
 Features: QR pairing, messaging, media, groups, notifications.
XB-Maemo-Display-Name: WazApp
```

---

## 6. Critérios de Aceite (Issue #6)

| Critério | Como Verificar |
|----------|----------------|
| **QR renderizado** | `pairingPage` exibe QR code base64 → `qrImage.source` preenchido |
| **Envio/recebimento texto** | `sendMessage()` → `wazappCore.sendMessage()` → mensagem aparece no chat |
| **Notificação nativa** | `notification.show()` exibe banner Harmattan ao receber msg |
| **Sessão persiste** | Após reboot, `hasSession(1)` retorna true → `resumeSession()` conecta sem QR |
| **RAM < 60 MB** | `ps aux | grep wazapp` → RSS < 61440 KB |

---

## 6. Testes no N9

```bash
# Deploy
scp dist/wazapp_1.0.0_armel.deb root@n9:/tmp/
ssh root@n9 "dpkg -i /tmp/wazapp_1.0.0_armel.deb"

# Execução
ssh root@n9 "qmlscene /usr/share/wazapp/qml/main.qml"

# Monitor RAM
watch -n 1 'ps aux | grep wazapp'
```

---

## 6. Cronograma (3 Semanas)

| Semana | Entregável |
|--------|------------|
| **1** | wazapp-core FFI (`wz_resume_session`, `wz_has_session`) + QML Plugin C++ |
| **2** | QML App integração (main.qml, PairingPage, ChatPage, resume flow) |
| **3** | Build ARMv7, .deb, testes no N9 real, documentação |

---

## 7. Entregáveis

| Artefato | Local |
|----------|-------|
| `wazapp-core` (ARMv7) | `wazapp-core/target/armv7-unknown-linux-gnueabihf/release/` |
| QML Plugin | `src/wazapp-core-plugin/libwazappcoreplugin.so` |
| QML App | `src/accounts/qml/wazapp/` |
| `.deb` Harmattan | `dist/wazapp_1.0.0_armel.deb` |
| Build Script | `scripts/build_harmattan.sh` |
| Docs | `docs/HARMATTAN_INTEGRATION.md` |

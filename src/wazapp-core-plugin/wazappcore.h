#ifndef WAZAPPCORE_H
#define WAZAPPCORE_H

#include <QObject>
#include <QString>
#include <QHash>

#if QT_VERSION >= 0x050000
#include <QJSValue>
#else
#include <QScriptValue>
#endif

// Include the C FFI header
extern "C" {
#include <wazapp_core.h>
}

class WazAppCore : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool initialized READ initialized NOTIFY initializedChanged)
    Q_PROPERTY(QString version READ version CONSTANT)

public:
    enum EventType {
        QrCode = WZ_EVENT_QR_CODE,
        Connected = WZ_EVENT_CONNECTED,
        Message = WZ_EVENT_MESSAGE,
        Error = WZ_EVENT_ERROR,
        Closed = WZ_EVENT_CLOSED
    };
    Q_ENUM(EventType)

    explicit WazAppCore(QObject *parent = nullptr);
    ~WazAppCore();

    bool initialized() const;
    QString version() const;

    // Start a new WhatsApp session (QR pairing or resume)
    // callback: JS function(eventType, payload)
#if QT_VERSION >= 0x050000
    Q_INVOKABLE int startSession(const QJSValue &callback, const QString &deviceName = "WazApp");
#else
    Q_INVOKABLE int startSession(const QScriptValue &callback, const QString &deviceName = "WazApp");
#endif

    // Send a text message
    Q_INVOKABLE bool sendMessage(int sessionId, const QString &jid, const QString &text);

    // Stop a session
    Q_INVOKABLE bool stopSession(int sessionId);

    // Resume a saved session (load Noise keys and reconnect without QR)
    #if QT_VERSION >= 0x050000
    Q_INVOKABLE int resumeSession(const QJSValue &callback, const QString &deviceName = "WazApp", int sessionId = 1);
    #else
    Q_INVOKABLE int resumeSession(const QScriptValue &callback, const QString &deviceName = "WazApp", int sessionId = 1);
    #endif

    // Check if a saved session exists
    Q_INVOKABLE bool hasSession(int sessionId = 1);

    // Shutdown the library
    Q_INVOKABLE void shutdown();

signals:
    void qrCodeReceived(const QString &base64Png);
    void connected(int sessionId);
    void messageReceived(int sessionId, const QString &jid, const QString &text, qint64 timestamp);
    void error(int sessionId, const QString &error);
    void sessionClosed(int sessionId);
    void initializedChanged();

private:
    static void staticEventCallback(uint32_t eventType, const char *payload);
    
    void handleEvent(uint32_t eventType, const QString &payload);

    bool m_initialized = false;
    // Map session ID -> callback
#if QT_VERSION >= 0x050000
    QHash<int, QJSValue> m_callbacks;
#else
    QHash<int, QScriptValue> m_callbacks;
#endif
};

#endif // WAZAPPCORE_H
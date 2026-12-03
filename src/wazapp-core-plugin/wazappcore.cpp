#include "wazappcore.h"
#include <QDebug>
#include <QCoreApplication>

// Static pointer to instance for C callback
static WazAppCore *g_instance = nullptr;

WazAppCore::WazAppCore(QObject *parent)
    : QObject(parent)
{
    g_instance = this;
    
    // Initialize the library
    int result = wz_init();
    if (result == 0) {
        m_initialized = true;
        emit initializedChanged();
        qDebug() << "wazapp-core initialized successfully";
    } else {
        qWarning() << "Failed to initialize wazapp-core, error:" << result;
    }
}

WazAppCore::~WazAppCore()
{
    if (m_initialized) {
        wz_shutdown();
    }
    if (g_instance == this) {
        g_instance = nullptr;
    }
}

bool WazAppCore::initialized() const
{
    return m_initialized;
}

QString WazAppCore::version() const
{
    return QString::fromUtf8(wz_version());
}

#if QT_VERSION >= 0x050000
int WazAppCore::startSession(const QJSValue &callback, const QString &deviceName)
#else
int WazAppCore::startSession(const QScriptValue &callback, const QString &deviceName)
#endif
{
    if (!m_initialized) {
        qWarning() << "Library not initialized";
        return -1;
    }

#if QT_VERSION >= 0x050000
    if (!callback.isCallable()) {
#else
    if (!callback.isFunction()) {
#endif
        qWarning() << "Callback must be a function";
        return -2;
    }

    QByteArray deviceNameUtf8 = deviceName.toUtf8();
    int sessionId = wz_start(staticEventCallback, deviceNameUtf8.constData());
    
    if (sessionId >= 0) {
        m_callbacks[sessionId] = callback;
        qDebug() << "Started session" << sessionId << "with device" << deviceName;
    } else {
        qWarning() << "Failed to start session, error:" << sessionId;
    }
    
    return sessionId;
}

bool WazAppCore::sendMessage(int sessionId, const QString &jid, const QString &text)
{
    if (!m_initialized) {
        qWarning() << "Library not initialized";
        return false;
    }

    QByteArray jidUtf8 = jid.toUtf8();
    QByteArray textUtf8 = text.toUtf8();
    
    int result = wz_send(sessionId, jidUtf8.constData(), textUtf8.constData());
    
    if (result == 0) {
        qDebug() << "Message sent successfully in session" << sessionId;
        return true;
    } else {
        qWarning() << "Failed to send message, error:" << result;
        return false;
    }
}

bool WazAppCore::stopSession(int sessionId)
{
    if (!m_initialized) {
        qWarning() << "Library not initialized";
        return false;
    }

    int result = wz_stop(sessionId);
    
    if (result == 0) {
        m_callbacks.remove(sessionId);
        qDebug() << "Stopped session" << sessionId;
        return true;
    } else {
        qWarning() << "Failed to stop session, error:" << result;
        return false;
    }
}

#if QT_VERSION >= 0x050000
int WazAppCore::resumeSession(const QJSValue &callback, const QString &deviceName, int sessionId)
#else
int WazAppCore::resumeSession(const QScriptValue &callback, const QString &deviceName, int sessionId)
#endif
{
    if (!m_initialized) {
        qWarning() << "Library not initialized";
        return -1;
    }

#if QT_VERSION >= 0x050000
    if (!callback.isCallable()) {
#else
    if (!callback.isFunction()) {
#endif
        qWarning() << "Callback must be a function";
        return -2;
    }

    QByteArray deviceNameUtf8 = deviceName.toUtf8();
    int result = wz_resume_session(staticEventCallback, deviceNameUtf8.constData(), sessionId);
    
    if (result >= 0) {
        m_callbacks[result] = callback;
        qDebug() << "Resumed session" << result << "with device" << deviceName;
    } else {
        qWarning() << "Failed to resume session, error:" << result;
    }
    
    return result;
}

bool WazAppCore::hasSession(int sessionId)
{
    if (!m_initialized) {
        qWarning() << "Library not initialized";
        return false;
    }
    
    int result = wz_has_session(sessionId);
    return result > 0;
}

void WazAppCore::shutdown()
{
    if (m_initialized) {
        wz_shutdown();
        m_initialized = false;
        m_callbacks.clear();
        emit initializedChanged();
        qDebug() << "wazapp-core shutdown";
    }
}

void WazAppCore::staticEventCallback(uint32_t eventType, int sessionId, const char *payload)
{
    if (g_instance) {
        QString payloadStr = payload ? QString::fromUtf8(payload) : QString();
        // Use invokeMethod to ensure thread safety (callback may come from Rust thread)
        QMetaObject::invokeMethod(g_instance, "handleEvent", 
            Qt::QueuedConnection,
            Q_ARG(uint32_t, eventType),
            Q_ARG(int, sessionId),
            Q_ARG(QString, payloadStr));
    }
}

void WazAppCore::handleEvent(uint32_t eventType, int sessionId, const QString &payload)
{
    switch (eventType) {
        case WZ_EVENT_QR_CODE: {
            qDebug() << "QR Code received:" << payload.left(50) << "...";
            emit qrCodeReceived(payload);
            break;
        }
        case WZ_EVENT_CONNECTED: {
            qDebug() << "Connected for session" << sessionId;
            emit connected(sessionId);
            break;
        }
        case WZ_EVENT_MESSAGE: {
            // Payload format: "jid|text|timestamp"
            QStringList parts = payload.split('|');
            if (parts.size() >= 3) {
                QString jid = parts[0];
                QString text = parts[1];
                qint64 timestamp = parts[2].toLongLong();
                
                qDebug() << "Message received for session" << sessionId << ":" << jid << text;
                
                // Emit signal for QML
                emit messageReceived(sessionId, jid, text, timestamp);
                
                // Also call JS callback if registered for this session
                auto it = m_callbacks.find(sessionId);
                if (it != m_callbacks.end()) {
#if QT_VERSION >= 0x050000
                    QJSValue callback = it.value();
                    if (callback.isCallable()) {
                        QJSValueList args;
                        args << int(WZ_EVENT_MESSAGE) << payload;
                        callback.call(args);
                    }
#else
                    QScriptValue callback = it.value();
                    if (callback.isFunction()) {
                        QScriptValueList args;
                        args << int(WZ_EVENT_MESSAGE) << payload;
                        callback.call(QScriptValue(), args);
                    }
#endif
                }
            }
            break;
        }
        case WZ_EVENT_ERROR: {
            qWarning() << "Error for session" << sessionId << ":" << payload;
            emit error(sessionId, payload);
            break;
        }
        case WZ_EVENT_CLOSED: {
            qDebug() << "Session closed:" << sessionId;
            emit sessionClosed(sessionId);
            break;
        }
        default:
            qWarning() << "Unknown event type:" << eventType;
    }
}

#include "wazappcore.moc"
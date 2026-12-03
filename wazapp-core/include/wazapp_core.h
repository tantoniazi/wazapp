/**
 * wazapp-core FFI header — stable C ABI for WhatsApp core.
 *
 * Used by:
 * - Harmattan QML app (via C++ plugin loading libwazapp_core.so)
 * - Tauri desktop app (via Rust FFI or direct crate usage)
 *
 * All functions are thread-safe unless noted.
 * Call wz_init() once at process start, wz_shutdown() at exit.
 */

#ifndef WAZAPP_CORE_H
#define WAZAPP_CORE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Opaque event codes passed to the callback registered with wz_start().
 */
typedef enum {
    WZ_EVENT_QR_CODE      = 1,  // payload: base64 PNG of QR code
    WZ_EVENT_CONNECTED    = 2,  // payload: empty
    WZ_EVENT_MESSAGE      = 3,  // payload: "jid|text|timestamp"
    WZ_EVENT_ERROR        = 4,  // payload: error message string
    WZ_EVENT_CLOSED       = 5,  // payload: empty
} wz_event_type_t;

/**
 * Callback signature for session events.
 *
 * @param event_type  One of wz_event_type_t
 * @param session_id  Session ID that generated this event
 * @param payload     UTF-8 string (null-terminated), format depends on event_type
 *                    For WZ_EVENT_MESSAGE: "jid|text|timestamp"
 *                    For WZ_EVENT_QR_CODE: base64 PNG
 *                    For WZ_EVENT_ERROR: error description
 */
typedef void (*wz_event_callback_t)(uint32_t event_type, int session_id, const char* payload);

/**
 * Initialize the library. Must be called before any other wz_* function.
 *
 * @return 0 on success, negative error code on failure.
 */
int wz_init(void);

/**
 * Start a WhatsApp session (QR pairing or resume).
 *
 * @param callback       Event callback (must not be NULL)
 * @param device_name    UTF-8 device name for WhatsApp Web (e.g., "WazApp N9")
 *                       Pass NULL for default.
 * @return Session ID (>=0) on success, negative error code on failure.
 */
int wz_start(wz_event_callback_t callback, const char* device_name);

/**
 * Send a text message in an active session.
 *
 * @param session_id     Session ID returned by wz_start()
 * @param jid            Recipient JID (e.g., "5511999999999@s.whatsapp.net")
 * @param text           UTF-8 message text
 * @return 0 on success, negative error code on failure.
 */
int wz_send(int session_id, const char* jid, const char* text);

/**
 * Stop a session and clean up resources.
 *
 * @param session_id     Session ID returned by wz_start()
 * @return 0 on success, negative error code on failure.
 */
int wz_stop(int session_id);

/**
 * Shutdown the library. Call at process exit.
 *
 * @return 0 on success.
 */
int wz_shutdown(void);

/**
 * Get library version string (static lifetime, null-terminated).
 *
 * @return Version string (e.g., "0.1.0").
 */
const char* wz_version(void);

/**
 * Check if a saved session exists.
 *
 * @param session_id    Session ID to check (1-based). Pass 0 to check for any session.
 * @return 1 if session exists, 0 if not, negative error code on failure.
 */
int wz_has_session(int session_id);

/**
 * Resume a saved session (load Noise keys and reconnect without QR).
 *
 * @param callback       Event callback (must not be NULL)
 * @param device_name    UTF-8 device name for WhatsApp Web (e.g., "WazApp N9")
 * @param session_id     Session ID to resume
 * @return Session ID (>=0) on success, negative error code on failure.
 */
int wz_resume_session(wz_event_callback_t callback, const char* device_name, int session_id);

#ifdef __cplusplus
}
#endif

#endif // WAZAPP_CORE_H
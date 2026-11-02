/**
 * Example: Using wazapp-core from C
 * 
 * Compile: gcc example.c -o example -lwazapp_core
 * Run: ./example
 */

#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <wazapp_core.h>

static int g_session_id = -1;

void event_callback(uint32_t event_type, const char* payload) {
    const char* event_name = "UNKNOWN";
    switch (event_type) {
        case WZ_EVENT_QR_CODE:   event_name = "QR_CODE"; break;
        case WZ_EVENT_CONNECTED: event_name = "CONNECTED"; break;
        case WZ_EVENT_MESSAGE:   event_name = "MESSAGE"; break;
        case WZ_EVENT_ERROR:     event_name = "ERROR"; break;
        case WZ_EVENT_CLOSED:    event_name = "CLOSED"; break;
    }
    
    printf("[Event] %s: %s\n", event_name, payload ? payload : "(null)");
    
    if (event_type == WZ_EVENT_QR_CODE) {
        printf("\n=== SCAN THIS QR CODE WITH WHATSAPP ===\n");
        printf("Data (base64): %s\n", payload);
        printf("=== END QR CODE ===\n\n");
    } else if (event_type == WZ_EVENT_CONNECTED) {
        printf("✓ Connected to WhatsApp!\n");
    } else if (event_type == WZ_EVENT_MESSAGE) {
        // Payload format: "jid|text|timestamp"
        printf("📨 New message received\n");
    }
}

int main(int argc, char* argv[]) {
    printf("=== WazApp Core C API Example ===\n");
    printf("Version: %s\n\n", wz_version());
    
    // Initialize library
    int ret = wz_init();
    if (ret != 0) {
        fprintf(stderr, "Failed to initialize: %d\n", ret);
        return 1;
    }
    printf("✓ Library initialized\n");
    
    // Start session (will show QR code via callback)
    g_session_id = wz_start(event_callback, argc > 1 ? argv[1] : "WazApp Example");
    if (g_session_id < 0) {
        fprintf(stderr, "Failed to start session: %d\n", g_session_id);
        wz_shutdown();
        return 1;
    }
    printf("✓ Session started: %d\n", g_session_id);
    printf("Waiting for QR code scan... (press Ctrl+C to exit)\n\n");
    
    // Wait for events (in real app, use event loop)
    // The callback will be invoked from the library's Tokio runtime
    for (int i = 0; i < 60; i++) {
        sleep(1);
        if (i % 10 == 0) {
            printf("... waiting (%ds)\n", i);
        }
    }
    
    // Send a test message (if connected)
    if (g_session_id >= 0) {
        printf("\nSending test message...\n");
        ret = wz_send(g_session_id, "5511999999999@s.whatsapp.net", "Hello from WazApp Core!");
        if (ret == 0) {
            printf("✓ Message sent\n");
        } else {
            printf("✗ Send failed: %d\n", ret);
        }
    }
    
    // Cleanup
    printf("\nStopping session...\n");
    wz_stop(g_session_id);
    wz_shutdown();
    printf("✓ Done\n");
    
    return 0;
}
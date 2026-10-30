<template>
  <div class="app">
    <div class="loading-screen">
      <div class="loading-content">
        <div class="logo">
          <svg width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path>
          </svg>
        </div>
        <h1>WazApp</h1>
        <p>Carregando WhatsApp Web...</p>
        <div class="spinner"></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { onMounted } from 'vue';

// Minimal frontend - WhatsApp Web loads in the Tauri WebView directly
// This page is only shown briefly during startup

onMounted(() => {
  // The WebView loads https://web.whatsapp.com/ directly
  // This Vue app is just a placeholder for Tauri's dev server
  console.log('[WazApp] Frontend mounted - WebView loads WhatsApp Web externally');
});
</script>

<style scoped>
/* Metro W10M Design Tokens */
:root {
  --bg: #000000;
  --surface: #1F1F1F;
  --text: #FFFFFF;
  --text-secondary: #CCCCCC;
  --accent: #0078D7;
  --font-family: 'Selawik', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
  --header-size: 42px;
}

* {
  margin: 0;
  padding: 0;
  box-sizing: border-box;
}

html, body, #app {
  width: 100%;
  height: 100%;
  font-family: var(--font-family);
  background-color: var(--bg);
  color: var(--text);
  font-weight: 400;
}

.loading-screen {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 100%;
  height: 100%;
  background-color: var(--bg);
}

.loading-content {
  text-align: center;
  padding: 24px;
}

.logo {
  color: var(--accent);
  margin-bottom: 24px;
}

.loading-content h1 {
  font-size: var(--header-size);
  font-weight: 300;
  margin-bottom: 8px;
  letter-spacing: -0.5px;
}

.loading-content p {
  color: var(--text-secondary);
  margin-bottom: 24px;
  font-size: 15px;
}

.spinner {
  width: 40px;
  height: 40px;
  border: 3px solid #2B2B2B;
  border-top-color: var(--accent);
  border-radius: 50%;
  animation: spin 1s linear infinite;
  margin: 0 auto;
}

@keyframes spin {
  to { transform: rotate(360deg); }
}
</style>
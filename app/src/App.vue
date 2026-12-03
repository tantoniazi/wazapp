<template>
  <div class="app">
    <!-- Loading Screen -->
    <div v-if="!initialized" class="loading-screen">
      <div class="loading-content">
        <div class="logo">
          <svg width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path>
          </svg>
        </div>
        <h1>WazApp</h1>
        <p>Conectando ao WhatsApp...</p>
        <div class="spinner"></div>
      </div>
    </div>

    <!-- QR Code Pairing Screen -->
    <div v-else-if="!connected && qrCode" class="qr-screen">
      <div class="qr-container">
        <div class="logo">
          <svg width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path>
          </svg>
        </div>
        <h1>WazApp</h1>
        <p class="subtitle">Escaneie o QR code com seu WhatsApp</p>
        <div class="qr-wrapper">
          <img :src="qrCode" alt="QR Code" class="qr-image" />
        </div>
        <p class="instructions">
          1. Abra o WhatsApp no seu telefone<br>
          2. Toque em <strong>Aparelhos conectados</strong> → <strong>Conectar aparelho</strong><br>
          3. Aponte a câmera para este código
        </p>
        <div class="loading-indicator" v-if="connecting">
          <div class="spinner-small"></div>
          <span>Conectando...</span>
        </div>
      </div>
    </div>

    <!-- Main Chat Interface - Metro W10M Style -->
    <div v-else-if="connected" class="chat-interface">
      <!-- Pivot Header (Metro Style) -->
      <header class="pivot-header">
        <div class="app-title">WAZAPP</div>
        <div class="pivot" role="tablist">
          <button 
            role="tab" 
            :aria-selected="activePivot === 'chats'"
            @click="activePivot = 'chats'"
            class="pivot-item"
            :class="{ active: activePivot === 'chats' }"
          >
            conversas
          </button>
          <button 
            role="tab" 
            :aria-selected="activePivot === 'calls'"
            @click="activePivot = 'calls'"
            class="pivot-item"
            :class="{ active: activePivot === 'calls' }"
          >
            chamadas
          </button>
          <button 
            role="tab" 
            :aria-selected="activePivot === 'status'"
            @click="activePivot = 'status'"
            class="pivot-item"
            :class="{ active: activePivot === 'status' }"
          >
            status
          </button>
        </div>
      </header>

      <!-- Pivot Content -->
      <div class="pivot-content" role="tabpanel">
        <!-- Chats Pivot -->
        <div v-if="activePivot === 'chats'" class="pivot-panel">
          <div class="chats-view">
            <div class="chats-header">
              <div class="search-bar">
                <svg class="search-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
                  <circle cx="11" cy="11" r="8"></circle>
                  <path d="M21 21l-4.35-4.35"></path>
                </svg>
                <input 
                  type="text" 
                  class="search-input" 
                  v-model="searchQuery" 
                  placeholder="Buscar conversas..."
                  @input="$emit('search', searchQuery)"
                >
              </div>
            </div>
            <div class="conversations-list">
              <div 
                v-for="conv in filteredConversations" 
                :key="conv.id" 
                class="conversation-item"
                @click="openChat(conv)"
              >
                <div class="conversation-avatar">
                  <img v-if="conv.avatar" :src="conv.avatar" alt="" />
                  <span v-else class="initial">{{ conv.name.charAt(0).toUpperCase() }}</span>
                  <div v-if="conv.unread > 0" class="unread-badge">{{ conv.unread > 99 ? '99+' : conv.unread }}</div>
                </div>
                <div class="conversation-info">
                  <div class="conversation-header">
                    <span class="conversation-name">{{ conv.name }}</span>
                    <span class="conversation-time">{{ formatTime(conv.lastMessageTime) }}</span>
                  </div>
                  <div class="last-message">
                    <span v-if="conv.unread > 0" class="unread-indicator"></span>
                    <span>{{ conv.lastMessage }}</span>
                  </div>
                </div>
              </div>
              <div v-if="filteredConversations.length === 0" class="empty-state">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
                  <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path>
                </svg>
                <p>Nenhuma conversa</p>
                <span>Toque em "Nova conversa" para começar</span>
              </div>
            </div>
          </div>
        </div>

        <!-- Calls Pivot (placeholder) -->
        <div v-else-if="activePivot === 'calls'" class="pivot-panel empty-state">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
            <path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z"></path>
          </svg>
          <p>Nenhuma chamada</p>
          <span>Suas chamadas aparecerão aqui</span>
        </div>

        <!-- Status Pivot (placeholder) -->
        <div v-else-if="activePivot === 'status'" class="pivot-panel empty-state">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
            <circle cx="12" cy="12" r="10"></circle>
            <path d="M8 14s1.5 2 4 2 4-2 4-2"></path>
            <line x1="9" y1="9" x2="9.01" y2="9"></line>
            <line x1="15" y1="9" x2="15.01" y2="9"></line>
          </svg>
          <p>Nenhum status</p>
          <span>Atualizações de status aparecerão aqui</span>
        </div>
      </div>

      <!-- Chat Panel (shown when conversation selected) -->
      <div v-if="selectedConversation" class="chat-panel">
        <ChatView 
          :conversation="selectedConversation"
          :messages="messages"
          :new-message="newMessage"
          @send="sendMessage"
          @update-message="newMessage = $event"
          @close="closeChat"
        />
      </div>

      <!-- CommandBar (Metro Style - bottom actions) -->
      <footer v-if="!selectedConversation" class="command-bar">
        <button class="cmd-btn" @click="startNewChat" title="Nova conversa">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"></path>
            <circle cx="9" cy="7" r="4"></circle>
            <path d="M23 21v-2a4 4 0 0 0-3-3.87"></path>
            <path d="M16 3.13a4 4 0 0 1 0 7.75"></path>
          </svg>
        </button>
        <div class="cmd-spacer"></div>
        <button class="cmd-btn" title="Buscar">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <circle cx="11" cy="11" r="8"></circle>
            <path d="M21 21l-4.35-4.35"></path>
          </svg>
        </button>
        <button class="cmd-btn" title="Mais">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <circle cx="12" cy="12" r="1"></circle>
            <circle cx="19" cy="12" r="1"></circle>
            <circle cx="5" cy="12" r="1"></circle>
          </svg>
        </button>
      </footer>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref, onMounted, watch, nextTick, computed } from 'vue';
import { invoke, on } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';

// Types
interface Conversation {
  id: string;
  name: string;
  avatar?: string;
  lastMessage: string;
  lastMessageTime: number;
  unread: number;
  isOnline: boolean;
  isGroup: boolean;
}

interface Message {
  id: string;
  text: string;
  type: 'text' | 'image' | 'audio' | 'document';
  fromMe: boolean;
  timestamp: number;
  status: 'sent' | 'delivered' | 'read';
  mediaUrl?: string;
  caption?: string;
  fileName?: string;
  fileSize?: number;
}

interface SessionEvent {
  type: 'qrCode' | 'connected' | 'message' | 'error' | 'closed';
  data: any;
}

// State
const initialized = ref(false);
const connected = ref(false);
const connecting = ref(false);
const qrCode = ref<string | null>(null);
const activePivot = ref<'chats' | 'calls' | 'status'>('chats');
const searchQuery = ref('');
const newMessage = ref('');
const loadingMore = ref(false);
const selectedConversation = ref<Conversation | null>(null);
const conversations = ref<Conversation[]>([]);
const messages = ref<Message[]>([]);
const profileName = ref('');
const profilePicture = ref<string | null>(null);
const onlineStatus = ref('online');
const messagesContainer = ref<HTMLElement | null>(null);
const messageInput = ref<HTMLTextAreaElement | null>(null);

// Computed
const filteredConversations = computed(() => {
  if (!searchQuery.value) return conversations.value;
  return conversations.value.filter(c => 
    c.name.toLowerCase().includes(searchQuery.value.toLowerCase())
  );
});

// API calls
async function initApp() {
  try {
    console.log('[WazApp] Inicializando wazapp-core...');
    const result = await invoke('wazapp_init');
    console.log('[WazApp] wz_init result:', result);
    
    if (result === 0) {
      initialized.value = true;
      console.log('[WazApp] wazapp-core inicializado com sucesso');
      
      // Listen for events
      await listen<SessionEvent>('wazapp-event', (event) => {
        console.log('[WazApp] Evento recebido:', event.payload.type);
        handleWazAppEvent(event.payload);
      });
      
      // Check for existing session to resume
      await checkAndResumeSession();
    }
  } catch (error) {
    console.error('[WazApp] Falha ao inicializar:', error);
  }
}

async function checkAndResumeSession() {
  try {
    console.log('[WazApp] Verificando sessão existente...');
    const hasSession = await invoke('wazapp_has_session');
    console.log('[WazApp] Tem sessão salva:', hasSession);
    
    if (hasSession) {
      console.log('[WazApp] Tentando retomar sessão...');
      await resumeSession();
    } else {
      console.log('[WazApp] Nenhuma sessão salva, iniciando nova...');
      await startSession();
    }
  } catch (error) {
    console.error('[WazApp] Erro ao verificar sessão:', error);
    await startSession();
  }
}

async function resumeSession() {
  connecting.value = true;
  try {
    console.log('[WazApp] Retomando sessão...');
    const sessionId = await invoke('wazapp_resume_session', { deviceName: 'WazApp Desktop' });
    console.log('[WazApp] Sessão retomada:', sessionId);
    connecting.value = false;
  } catch (error) {
    console.error('[WazApp] Falha ao retomar sessão:', error);
    connecting.value = false;
    await startSession();
  }
}

async function startSession() {
  connecting.value = true;
  try {
    console.log('[WazApp] Iniciando nova sessão...');
    const sessionId = await invoke('wazapp_start_session', { deviceName: 'WazApp Desktop' });
    console.log('[WazApp] Sessão iniciada:', sessionId);
    connecting.value = false;
  } catch (error) {
    console.error('[WazApp] Falha ao iniciar sessão:', error);
    connecting.value = false;
  }
}

async function sendMessage() {
  if (!newMessage.value.trim() || !selectedConversation.value) return;
  
  const text = newMessage.value.trim();
  newMessage.value = '';
  autoResize();
  
  try {
    await invoke('wazapp_send_message', {
      sessionId: 0, // Would need proper session management
      jid: selectedConversation.value.id,
      text,
    });
    
    // Optimistic UI update
    messages.value.push({
      id: Date.now().toString(),
      text,
      type: 'text',
      fromMe: true,
      timestamp: Date.now(),
      status: 'sent',
    });
    scrollToBottom();
  } catch (error) {
    console.error('[WazApp] Falha ao enviar mensagem:', error);
  }
}

function addNewLine() {
  // Shift+Enter adds new line (default behavior)
}

function autoResize() {
  if (messageInput.value) {
    messageInput.value.style.height = 'auto';
    messageInput.value.style.height = Math.min(messageInput.value.scrollHeight, 120) + 'px';
  }
}

function scrollToBottom() {
  nextTick(() => {
    if (messagesContainer.value) {
      messagesContainer.value.scrollTop = messagesContainer.value.scrollHeight;
    }
  });
}

function openChat(conv: Conversation) {
  selectedConversation.value = conv;
  // Mark as read
  conv.unread = 0;
  loadMessages(conv.id);
}

function closeChat() {
  selectedConversation.value = null;
}

async function loadMessages(conversationId: string) {
  // In a real app, this would load from the store via invoke
  // For demo, generate some messages
  messages.value = [
    {
      id: '1',
      text: 'Olá! Tudo bem?',
      type: 'text',
      fromMe: false,
      timestamp: Date.now() - 3600000,
      status: 'read',
    },
    {
      id: '2',
      text: 'Tudo ótimo! E com você?',
      type: 'text',
      fromMe: true,
      timestamp: Date.now() - 3500000,
      status: 'read',
    },
    {
      id: '3',
      text: 'Também! Estava testando o novo app.',
      type: 'text',
      fromMe: false,
      timestamp: Date.now() - 3400000,
      status: 'read',
    },
  ];
  scrollToBottom();
}

function formatTime(timestamp: number): string {
  const date = new Date(timestamp);
  const now = new Date();
  const diff = now.getTime() - date.getTime();
  
  if (diff < 60000) return 'agora';
  if (diff < 3600000) return `${Math.floor(diff / 60000)}min`;
  if (diff < 86400000) return date.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  return date.toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' });
}

function formatFileSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

async function handleWazAppEvent(event: SessionEvent) {
  console.log('[WazApp] Evento WazApp:', event.type, event.data ? event.data.substring(0, 100) : '');
  
  switch (event.type) {
    case 'qrCode':
      qrCode.value = `data:image/png;base64,${event.data}`;
      break;
    case 'connected':
      connected.value = true;
      qrCode.value = null;
      connecting.value = false;
      // Load conversations
      conversations.value = [
        { id: '5511999999999@s.whatsapp.net', name: 'João Silva', lastMessage: 'Tudo bem por aqui!', lastMessageTime: Date.now() - 300000, unread: 2, isOnline: true, isGroup: false },
        { id: '5511888888888@s.whatsapp.net', name: 'Maria Santos', lastMessage: 'Vou te enviar o arquivo', lastMessageTime: Date.now() - 600000, unread: 0, isOnline: false, isGroup: false },
        { id: '120363012345678901@g.us', name: 'Grupo da Família', lastMessage: '📷 Foto', lastMessageTime: Date.now() - 120000, unread: 5, isOnline: true, isGroup: true },
      ];
      break;
    case 'message':
      if (selectedConversation.value?.id === event.data.jid) {
        messages.value.push({
          id: Date.now().toString(),
          text: event.data.text,
          type: 'text',
          fromMe: false,
          timestamp: event.data.timestamp,
          status: 'delivered',
        });
        scrollToBottom();
      } else {
        // Update conversation unread count
        const conv = conversations.value.find(c => c.id === event.data.jid);
        if (conv) conv.unread++;
      }
      break;
    case 'error':
      console.error('[WazApp] Erro WazApp:', event.data);
      break;
    case 'closed':
      connected.value = false;
      break;
  }
}

// Lifecycle
onMounted(async () => {
  console.log('[WazApp] App montado, inicializando...');
  await initApp();
});

// Watch for messages to scroll
watch(messages, () => {
  scrollToBottom();
}, { deep: true });

// Demo conversations (will be replaced by real data)
conversations.value = [
  { id: '5511999999999@s.whatsapp.net', name: 'João Silva', lastMessage: 'Tudo bem por aqui!', lastMessageTime: Date.now() - 300000, unread: 2, isOnline: true, isGroup: false },
  { id: '5511888888888@s.whatsapp.net', name: 'Maria Santos', lastMessage: 'Vou te enviar o arquivo', lastMessageTime: Date.now() - 600000, unread: 0, isOnline: false, isGroup: false },
  { id: '120363012345678901@g.us', name: 'Grupo da Família', lastMessage: '📷 Foto', lastMessageTime: Date.now() - 120000, unread: 5, isOnline: true, isGroup: true },
];

function startNewChat() {
  // TODO: Implement new chat
  console.log('Nova conversa');
}
</script>

<style scoped>
/* Metro W10M Design Tokens */
:root {
  /* Metro W10M Dark Theme */
  --bg: #000000;
  --surface: #1F1F1F;
  --surface-alt: #333333;
  --text: #FFFFFF;
  --text-secondary: #CCCCCC;
  --text-disabled: #666666;
  --divider: #2B2B2B;
  --border: #999999;
  --accent: #0078D7;
  --accent-hover: #1084D8;
  --error: #E81123;
  
  /* Typography - Selawik (falls back to system) */
  --font-family: 'Selawik', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif;
  --header-size: 42px;
  --pivot-size: 24px;
  --title-size: 20px;
  --app-title-size: 13px;
  --body-size: 15px;
  --caption-size: 12px;
  
  /* Spacing (4dp grid) */
  --xs: 4px;
  --s: 8px;
  --m: 12px;
  --l: 16px;
  --xl: 24px;
  --xxl: 32px;
  
  /* Motion */
  --fast: 120ms;
  --normal: 250ms;
  --page: 350ms;
  --easing-in: cubic-bezier(0.1, 0.9, 0.2, 1);
  --easing-out: cubic-bezier(0.7, 0, 1, 0.5);
  
  /* Touch targets */
  --touch-target: 48px;
  
  /* Radius = 0 for Metro (except toggle track) */
  --radius: 0;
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
  font-size: var(--body-size);
  line-height: 1.5;
  -webkit-font-smoothing: antialiased;
  -moz-osx-font-smoothing: grayscale;
  font-weight: 400; /* light/regular */
}

a {
  color: var(--accent);
  text-decoration: none;
}

button {
  font-family: inherit;
  cursor: pointer;
  border: none;
  background: none;
}

input, textarea {
  font-family: inherit;
  outline: none;
}

ul, li {
  list-style: none;
}

/* Scrollbar - Metro style */
::-webkit-scrollbar {
  width: 6px;
  height: 6px;
}

::-webkit-scrollbar-track {
  background: transparent;
}

::-webkit-scrollbar-thumb {
  background: var(--border);
  border-radius: 0;
}

::-webkit-scrollbar-thumb:hover {
  background: var(--text-secondary);
}

::selection {
  background: var(--accent);
  color: var(--bg);
}

/* App Layout */
.app {
  display: flex;
  flex-direction: column;
  width: 100%;
  height: 100%;
  overflow: hidden;
  background-color: var(--bg);
}

/* Loading Screen */
.loading-screen, .qr-screen {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 100%;
  height: 100%;
  background-color: var(--bg);
}

.loading-content, .qr-container {
  text-align: center;
  padding: var(--xl);
  max-width: 400px;
}

.logo {
  color: var(--accent);
  margin-bottom: var(--xl);
}

.loading-content h1, .qr-container h1 {
  font-size: var(--header-size);
  font-weight: 300; /* light */
  margin-bottom: var(--s);
  letter-spacing: -0.5px;
}

.loading-content p, .qr-container .subtitle {
  color: var(--text-secondary);
  margin-bottom: var(--xl);
  font-size: var(--body-size);
}

.spinner {
  width: 40px;
  height: 40px;
  border: 3px solid var(--divider);
  border-top-color: var(--accent);
  border-radius: 50%;
  animation: spin 1s linear infinite;
  margin: 0 auto var(--l);
}

.spinner-small {
  width: 20px;
  height: 20px;
  border: 2px solid var(--divider);
  border-top-color: var(--accent);
  border-radius: 50%;
  animation: spin 1s linear infinite;
  margin: var(--l) auto;
}

@keyframes spin {
  to { transform: rotate(360deg); }
}

.loading-indicator {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: var(--m);
  margin-top: var(--xl);
  color: var(--text-secondary);
}

.qr-wrapper {
  background: var(--surface);
  padding: var(--l);
  border-radius: 0; /* Metro: no radius */
  display: inline-block;
  margin: var(--xl) 0;
  border: 1px solid var(--border);
}

.qr-image {
  width: 256px;
  height: 256px;
}

.instructions {
  background: var(--surface);
  border-radius: 0;
  padding: var(--l);
  margin-top: var(--xl);
  text-align: left;
  font-size: var(--caption-size);
  line-height: 1.8;
  color: var(--text-secondary);
}

.instructions strong {
  color: var(--text-primary);
}

/* Metro Pivot Header */
.pivot-header {
  padding: 0 var(--m);
  background: var(--bg);
  border-bottom: 1px solid var(--divider);
  min-height: 72px;
  display: flex;
  flex-direction: column;
}

.app-title {
  font-size: var(--app-title-size);
  font-weight: 600; /* semibold */
  text-transform: uppercase;
  letter-spacing: 0.5px;
  color: var(--text-secondary);
  margin-bottom: var(--s);
  padding-left: var(--m);
}

.pivot {
  display: flex;
  gap: 0;
  overflow-x: auto;
  scrollbar-width: none;
  -ms-overflow-style: none;
}

.pivot::-webkit-scrollbar {
  display: none;
}

.pivot-item {
  padding: var(--s) var(--l);
  font-size: var(--pivot-size);
  font-weight: 350; /* semilight */
  color: var(--text-secondary);
  background: transparent;
  border: none;
  border-bottom: 2px solid transparent;
  white-space: nowrap;
  transition: color var(--fast) var(--easing-in), border-color var(--fast) var(--easing-in);
  min-height: 48px;
  display: flex;
  align-items: center;
}

.pivot-item:hover {
  color: var(--text);
}

.pivot-item.active {
  color: var(--text);
  border-bottom-color: var(--accent);
  font-weight: 400; /* regular */
}

.pivot-item:focus-visible {
  outline: 2px solid var(--accent);
  outline-offset: -2px;
}

/* Pivot Content */
.pivot-content {
  flex: 1;
  overflow: hidden;
  position: relative;
}

.pivot-panel {
  height: 100%;
  overflow: hidden;
  display: flex;
  flex-direction: column;
}

.pivot-panel.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  padding: var(--xl);
  color: var(--text-secondary);
  text-align: center;
  gap: var(--m);
}

.pivot-panel.empty-state svg {
  width: 80px;
  height: 80px;
  opacity: 0.4;
}

.pivot-panel.empty-state p {
  font-size: var(--title-size);
  font-weight: 400;
  color: var(--text);
}

.pivot-panel.empty-state span {
  font-size: var(--body-size);
  color: var(--text-secondary);
}

/* Chats View Component */
.chats-view {
  flex: 1;
  display: flex;
  flex-direction: column;
  overflow: hidden;
}

.chats-header {
  padding: var(--s) var(--m);
  border-bottom: 1px solid var(--divider);
  background: var(--surface);
}

.search-bar {
  position: relative;
}

.search-icon {
  position: absolute;
  left: var(--l);
  top: 50%;
  transform: translateY(-50%);
  color: var(--text-secondary);
  width: 20px;
  height: 20px;
}

.search-input {
  width: 100%;
  padding: var(--s) var(--m) var(--s) 44px;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: 0; /* Metro: no radius */
  color: var(--text);
  font-size: var(--body-size);
  font-family: inherit;
}

.search-input::placeholder {
  color: var(--text-disabled);
}

.search-input:focus {
  border-color: var(--accent);
  outline: none;
}

.conversations-list {
  flex: 1;
  overflow-y: auto;
}

.conversation-item {
  display: flex;
  align-items: center;
  gap: var(--m);
  padding: var(--s) var(--m);
  cursor: pointer;
  transition: background var(--fast);
  position: relative;
  min-height: var(--touch-target);
}

.conversation-item:hover {
  background: var(--surface-alt);
}

.conversation-item:active {
  background: var(--surface-alt);
}

.conversation-avatar {
  width: 48px;
  height: 48px;
  border-radius: 50%; /* Only avatars are round in Metro */
  background: var(--accent);
  background-size: cover;
  background-position: center;
  display: flex;
  align-items: center;
  justify-content: center;
  color: white;
  font-weight: 600;
  font-size: 18px;
  flex-shrink: 0;
  position: relative;
  border: 2px solid #005a9e; /* accent darker */
}

.conversation-avatar img {
  width: 100%;
  height: 100%;
  border-radius: 50%;
  object-fit: cover;
}

.conversation-avatar .initial {
  font-size: 18px;
  font-weight: 600;
  color: white;
}

.unread-badge {
  position: absolute;
  top: -2px;
  right: -2px;
  min-width: 20px;
  height: 20px;
  border-radius: 10px;
  background: var(--accent);
  color: white;
  font-size: 11px;
  font-weight: 600;
  padding: 0 5px;
  display: flex;
  align-items: center;
  justify-content: center;
}

.conversation-info {
  flex: 1;
  min-width: 0;
  overflow: hidden;
}

.conversation-header {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: var(--xs);
}

.conversation-name {
  font-size: var(--body-size);
  font-weight: 400; /* regular */
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  color: var(--text);
}

.conversation-time {
  font-size: var(--caption-size);
  color: var(--text-secondary);
  white-space: nowrap;
  flex-shrink: 0;
  margin-left: var(--s);
}

.last-message {
  font-size: var(--caption-size);
  color: var(--text-secondary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  display: flex;
  align-items: center;
  gap: var(--s);
}

.unread-indicator {
  width: 8px;
  height: 8px;
  background: var(--accent);
  border-radius: 50%;
  flex-shrink: 0;
}

/* Chat Panel */
.chat-panel {
  position: absolute;
  top: 72px; /* pivot header height */
  right: 0;
  bottom: 0;
  width: 100%;
  max-width: 600px;
  background: var(--bg);
  border-left: 1px solid var(--divider);
  display: flex;
  flex-direction: column;
  z-index: 10;
  animation: slideIn var(--page) var(--easing-in);
}

@keyframes slideIn {
  from { transform: translateX(100%); opacity: 0; }
  to { transform: translateX(0); opacity: 1; }
}

.chat-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0 var(--m);
  background: var(--surface);
  border-bottom: 1px solid var(--divider);
  height: 64px;
}

.contact-info {
  display: flex;
  align-items: center;
  gap: var(--m);
  cursor: pointer;
  border-radius: 0;
  padding: var(--xs) var(--s);
  transition: background var(--fast);
}

.contact-info:hover {
  background: var(--surface-alt);
}

.chat-avatar {
  width: 40px;
  height: 40px;
  border-radius: 50%;
  background: var(--accent);
  background-size: cover;
  background-position: center;
  display: flex;
  align-items: center;
  justify-content: center;
  color: white;
  font-weight: 600;
  font-size: 14px;
  flex-shrink: 0;
}

.chat-avatar .initial {
  font-size: 14px;
  font-weight: 600;
  color: white;
}

.contact-details {
  display: flex;
  flex-direction: column;
  min-width: 0;
}

.contact-name {
  font-size: var(--body-size);
  font-weight: 400;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  color: var(--text);
}

.contact-status {
  font-size: var(--caption-size);
  color: var(--accent);
}

.chat-actions {
  display: flex;
  gap: var(--xs);
}

.icon-btn {
  width: 40px;
  height: 40px;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-secondary);
  transition: background var(--fast), color var(--fast);
}

.icon-btn:hover {
  background: var(--surface-alt);
  color: var(--text);
}

.icon-btn svg {
  width: 24px;
  height: 24px;
}

/* Messages Area */
.messages-area {
  flex: 1;
  overflow-y: auto;
  padding: var(--l);
  display: flex;
  flex-direction: column;
  gap: var(--s);
}

.message {
  display: flex;
  max-width: 75%;
  animation: fadeIn var(--fast) var(--easing-out);
}

@keyframes fadeIn {
  from { opacity: 0; transform: translateY(10px); }
  to { opacity: 1; transform: translateY(0); }
}

.message.own {
  align-self: flex-end;
  flex-direction: row-reverse;
}

.message:not(.own) {
  align-self: flex-start;
}

.message-bubble {
  display: flex;
  flex-direction: column;
  padding: var(--s) var(--m);
  border-radius: 0; /* Metro: no radius on bubbles */
  max-width: 100%;
  position: relative;
}

.message.own .message-bubble {
  background: var(--accent);
  color: white;
}

.message:not(.own) .message-bubble {
  background: var(--surface);
  color: var(--text);
}

.message-text {
  font-size: var(--body-size);
  line-height: 1.4;
  word-wrap: break-word;
  white-space: pre-wrap;
}

.message-time {
  font-size: 11px;
  color: var(--text-secondary);
  margin-top: var(--xs);
  align-self: flex-end;
}

.message-status {
  display: flex;
  align-items: center;
  margin-top: var(--xs);
  margin-left: var(--s);
}

/* Message Input Area */
.message-input-area {
  padding: var(--s) var(--m);
  background: var(--surface);
  border-top: 1px solid var(--divider);
}

.input-tools {
  display: flex;
  gap: var(--s);
  margin-bottom: var(--s);
  padding-left: var(--xs);
}

.input-wrapper {
  display: flex;
  align-items: flex-end;
  background: var(--bg);
  border: 1px solid var(--border);
  border-radius: 0; /* Metro: no radius */
  padding: var(--s) var(--m);
  gap: var(--s);
}

.input-wrapper:focus-within {
  border-color: var(--accent);
}

.input-wrapper textarea {
  flex: 1;
  min-height: 24px;
  max-height: 120px;
  background: transparent;
  border: none;
  color: var(--text);
  font-size: var(--body-size);
  line-height: 1.4;
  resize: none;
  padding: 0;
  font-family: inherit;
}

.input-wrapper textarea::placeholder {
  color: var(--text-disabled);
}

.input-wrapper textarea:focus {
  outline: none;
}

.input-actions {
  display: flex;
  align-items: center;
  gap: var(--xs);
}

.send-btn {
  width: 40px;
  height: 40px;
  border-radius: 50%; /* Only send button is round */
  background: var(--accent);
  color: white;
  display: flex;
  align-items: center;
  justify-content: center;
  transition: background var(--fast), transform var(--fast);
}

.send-btn:hover:not(:disabled) {
  background: var(--accent-hover);
}

.send-btn:active:not(:disabled) {
  transform: scale(0.95);
}

.send-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.send-btn svg {
  width: 24px;
  height: 24px;
}

/* CommandBar (Metro Style) */
.command-bar {
  display: flex;
  align-items: center;
  height: 56px;
  padding: 0 var(--m);
  background: var(--surface);
  border-top: 1px solid var(--divider);
}

.cmd-btn {
  width: 48px;
  height: 48px;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-secondary);
  transition: background var(--fast), color var(--fast);
  background: transparent;
}

.cmd-btn:hover {
  background: var(--surface-alt);
  color: var(--text);
}

.cmd-btn svg {
  width: 24px;
  height: 24px;
}

.cmd-spacer {
  flex: 1;
}

/* QR Screen */
.qr-screen {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 100%;
  height: 100%;
  background-color: var(--bg);
}

.qr-container {
  text-align: center;
  padding: var(--xl);
  max-width: 400px;
}

.qr-container .logo {
  color: var(--accent);
  margin-bottom: var(--xl);
}

.qr-container h1 {
  font-size: var(--header-size);
  font-weight: 300;
  margin-bottom: var(--s);
  letter-spacing: -0.5px;
}

.qr-container .subtitle {
  color: var(--text-secondary);
  margin-bottom: var(--xl);
  font-size: var(--body-size);
}

.qr-wrapper {
  background: white;
  padding: var(--l);
  border-radius: 0;
  display: inline-block;
  margin: var(--xl) 0;
  border: 1px solid var(--border);
}

.qr-image {
  width: 256px;
  height: 256px;
}

.instructions {
  background: var(--surface);
  border-radius: 0;
  padding: var(--l);
  margin-top: var(--xl);
  text-align: left;
  font-size: var(--caption-size);
  line-height: 1.8;
  color: var(--text-secondary);
}

.instructions strong {
  color: var(--text);
}

.loading-indicator {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: var(--m);
  margin-top: var(--xl);
  color: var(--text-secondary);
}

/* Loading Screen */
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
  padding: var(--xl);
  max-width: 400px;
}

.loading-content h1 {
  font-size: var(--header-size);
  font-weight: 300;
  margin-bottom: var(--s);
  letter-spacing: -0.5px;
}

.loading-content p {
  color: var(--text-secondary);
  margin-bottom: var(--xl);
  font-size: var(--body-size);
}

.spinner {
  width: 40px;
  height: 40px;
  border: 3px solid var(--divider);
  border-top-color: var(--accent);
  border-radius: 50%;
  animation: spin 1s linear infinite;
  margin: 0 auto var(--l);
}

@keyframes spin {
  to { transform: rotate(360deg); }
}

/* Responsive */
@media (max-width: 768px) {
  .chat-panel {
    width: 100%;
    max-width: none;
  }
}

/* Metro Toggle (for settings) */
.metro-toggle {
  position: relative;
  width: 44px;
  height: 20px;
  border-radius: 10px;
  border: 2px solid var(--text);
  background: transparent;
  appearance: none;
  cursor: pointer;
  transition: background var(--fast), border-color var(--fast);
}

.metro-toggle::before {
  content: '';
  position: absolute;
  top: 2px;
  left: 2px;
  width: 16px;
  height: 16px;
  border-radius: 50%;
  background: var(--text);
  transition: transform var(--fast), background var(--fast);
}

.metro-toggle:checked {
  background: var(--accent);
  border-color: var(--accent);
}

.metro-toggle:checked::before {
  transform: translateX(24px);
  background: white;
}

.metro-toggle:focus-visible {
  outline: 2px solid var(--accent);
  outline-offset: 2px;
}

.metro-toggle:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

/* Metro Button */
.metro-btn {
  padding: var(--s) var(--l);
  font-size: var(--body-size);
  font-weight: 400;
  font-family: inherit;
  border: 2px solid var(--border);
  background: transparent;
  color: var(--text);
  border-radius: 0;
  cursor: pointer;
  transition: background var(--fast), border-color var(--fast), color var(--fast);
}

.metro-btn:hover {
  background: var(--surface-alt);
}

.metro-btn:active {
  background: var(--surface-alt);
}

.metro-btn.primary {
  background: var(--accent);
  border-color: var(--accent);
  color: white;
}

.metro-btn.primary:hover {
  background: var(--accent-hover);
}

.metro-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
  border-color: var(--text-disabled);
  color: var(--text-disabled);
}

.metro-btn:focus-visible {
  outline: 2px solid var(--accent);
  outline-offset: 2px;
}

/* Metro Text Field */
.metro-field {
  display: flex;
  flex-direction: column;
  gap: var(--xs);
}

.metro-field label {
  font-size: var(--caption-size);
  color: var(--text-secondary);
}

.metro-field input,
.metro-field textarea {
  padding: var(--s) var(--m);
  background: var(--bg);
  border: 2px solid var(--border);
  border-radius: 0;
  color: var(--text);
  font-size: var(--body-size);
  font-family: inherit;
  transition: border-color var(--fast), background var(--fast);
}

.metro-field input:focus,
.metro-field textarea:focus {
  outline: none;
  border-color: var(--accent);
  background: white;
  color: var(--bg);
}

.metro-field input::placeholder,
.metro-field textarea::placeholder {
  color: var(--text-disabled);
}

.metro-field .error {
  border-color: var(--error);
}

.metro-field .error-message {
  font-size: var(--caption-size);
  color: var(--error);
  margin-top: var(--xs);
}

/* Avatar Component */
.avatar {
  width: 40px;
  height: 40px;
  border-radius: 50%;
  background: var(--accent);
  background-size: cover;
  background-position: center;
  display: flex;
  align-items: center;
  justify-content: center;
  color: white;
  font-weight: 600;
  font-size: 16px;
  flex-shrink: 0;
  position: relative;
  border: 2px solid #005a9e;
}

.avatar.large { width: 48px; height: 48px; font-size: 18px; }
.avatar.small { width: 32px; height: 32px; font-size: 12px; }

.avatar img {
  width: 100%;
  height: 100%;
  border-radius: 50%;
  object-fit: cover;
}

.avatar .initial {
  font-weight: 600;
}

/* Status Icons */
.status-icon {
  width: 16px;
  height: 16px;
  display: inline-block;
}

/* Reduce Motion */
@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after {
    animation-duration: 0.01ms !important;
    animation-iteration-count: 1 !important;
    transition-duration: 0.01ms !important;
  }
}

/* Focus Visible */
:focus-visible {
  outline: 2px solid var(--accent);
  outline-offset: 2px;
}
</style>
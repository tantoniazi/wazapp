# SDD — WazApp: Publicação, Release, Atualização de Dependências & Rebrand Liquid Glass

> **Versão**: 1.0  
> **Data**: 2026-11-01  
> **Status**: Draft — Aguardando Aprovação  
> **Target**: Nova MeeGo (Qt6, Wayland, systemd, ARM64/x86_64)

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp — Cliente WhatsApp nativo (Linked Device) |
| **Plataforma Alvo** | Nova MeeGo (Qt6, Wayland, systemd, ARM64/x86_64) |
| **Interface** | QML/QtQuick (Qt6) + Kirigami + Liquid Glass Design System |
| **Core** | `wazapp-core` (Rust, Noise XX, SQLite, FFI estável) |
| **Desktop** | Tauri 2 + Vue 3 + Liquid Glass |
| **Design System** | **Liquid Glass** — vidro translúcido, blur, motion fluido |
| **Release Target** | v1.0.0 (MVP) → v1.1.0 (Mídia) → v2.0.0 (Multi-dispositivo) |

---

## 2. Liquid Glass Design System

### 2.1 Princípios

| Princípio | Descrição |
|-----------|-----------|
| **Translucidez com propósito** | Vidro não é decoração — revela hierarquia e contexto |
| **Blur adaptativo** | Intensidade varia com conteúdo atrás (contraste WCAG AA) |
| **Motion fluido** | 60fps garantidos, easing natural (spring), reduce-motion nativo |
| **Profundidade sem sombras pesadas** | Camadas via blur + borda sutil, não drop-shadows pesados |
| **Acessibilidade primeiro** | Alto contraste automático, reduce-motion, focus visible |

### 2.2 Tokens (CSS-in-QML / CSS Variables)

```css
/* ===== Liquid Glass Core ===== */
:root {
  /* Glass Layers */
  --glass-bg: rgba(10, 10, 12, 0.72);          /* Base glass */
  --glass-bg-hover: rgba(10, 10, 12, 0.84);    /* Hover/active */
  --glass-bg-pressed: rgba(10, 10, 12, 0.92);  /* Pressed */
  --glass-border: rgba(255, 255, 255, 0.18);   /* Subtle edge */
  --glass-border-strong: rgba(255, 255, 255, 0.32);
  
  /* Blur */
  --glass-blur: 24px;              /* Standard */
  --glass-blur-strong: 40px;       /* Modals, sheets */
  --glass-blur-subtle: 12px;       /* Tooltips, chips */
  --glass-saturation: 180%;        /* Color pop behind glass */
  
  /* Light Mode Glass */
  --glass-bg-light: rgba(250, 250, 252, 0.72);
  --glass-bg-hover-light: rgba(250, 250, 252, 0.84);
  --glass-border-light: rgba(10, 10, 12, 0.12);
  
  /* Accent (Liquid Blue) */
  --accent: #0066FF;
  --accent-hover: #0052CC;
  --accent-pressed: #003D99;
  --accent-glass: rgba(0, 102, 255, 0.24);   /* Accent glass fill */
  --accent-glow: 0 0 24px rgba(0, 102, 255, 0.4);
  
  /* Semantic */
  --success: #10B981;  --success-glass: rgba(16, 185, 129, 0.2);
  --warning: #F59E0B;  --warning-glass: rgba(245, 158, 11, 0.2);
  --error: #EF4444;    --error-glass: rgba(239, 68, 68, 0.2);
  
  /* Typography (SF Pro / Inter fallback) */
  --font-sans: "SF Pro Display", "Inter", system-ui, sans-serif;
  --font-mono: "SF Mono", "JetBrains Mono", monospace;
  --text-display: clamp(32px, 5vw, 56px) / 1.1;
  --text-h1: clamp(28px, 4vw, 44px) / 1.2;
  --text-h2: clamp(22px, 3vw, 32px) / 1.25;
  --text-h3: clamp(18px, 2.5vw, 24px) / 1.3;
  --text-body: clamp(15px, 2vw, 17px) / 1.5;
  --text-sm: clamp(13px, 1.5vw, 14px) / 1.5;
  --text-xs: 12px / 1.4;
  
  /* Spacing (4dp grid + fluid) */
  --space-1: 4px;   --space-2: 8px;   --space-3: 12px;
  --space-4: 16px;  --space-5: 20px;  --space-6: 24px;
  --space-8: 32px;  --space-10: 40px; --space-12: 48px;
  --space-fluid: clamp(16px, 3vw, 24px);
  
  /* Radius */
  --radius-xs: 4px;   --radius-sm: 8px;   --radius-md: 12px;
  --radius-lg: 16px;  --radius-xl: 24px;  --radius-full: 9999px;
  --radius-glass: 16px;    /* Standard glass panels */
  --radius-glass-lg: 24px; /* Sheets, modals */
  
  /* Motion */
  --ease-spring: cubic-bezier(0.34, 1.56, 0.64, 1);   /* Spring feel */
  --ease-out: cubic-bezier(0.16, 1, 0.3, 1);           /* Standard out */
  --ease-in: cubic-bezier(0.7, 0, 0.84, 0);            /* Standard in */
  --duration-fast: 120ms;   --duration-base: 200ms;
  --duration-slow: 320ms;   --duration-spring: 480ms;
  
  /* Touch Targets */
  --touch-min: 44px;      --touch-comfort: 48px;
  
  /* Z-Layers */
  --z-base: 0;     --z-raised: 100;    --z-sticky: 200;
  --z-overlay: 300; --z-modal: 400;    --z-toast: 500;
  --z-tooltip: 600;
}
```

### 2.3 Componentes QML (Kirigami + Custom)

```qml
// LiquidGlassPanel.qml — Base para todos os painéis
Item {
    id: root
    property real blurRadius: 24
    property color tintColor: "transparent"
    property real opacity: 0.72
    property bool interactive: false
    
    Rectangle {
        anchors.fill: parent
        radius: 16
        color: Qt.rgba(0.04, 0.04, 0.05, opacity) // #0A0A0C
        border.color: Qt.rgba(1, 1, 1, 0.18)
        border.width: 1
        
        // Blur effect (QtGraphicalEffects)
        FastBlur {
            anchors.fill: parent
            radius: root.blurRadius
            source: parent
            cached: true
        }
    }
    
    // Accent glow on focus
    Rectangle {
        anchors.fill: parent
        radius: 16
        border.color: interactive ? "#0066FF" : "transparent"
        border.width: interactive ? 2 : 0
        visible: interactive
    }
}

// LiquidButton.qml
Button {
    id: root
    property enum Variant { Primary, Secondary, Ghost, Glass }
    property Variant variant: Variant.Primary
    
    background: LiquidGlassPanel {
        opacity: root.variant === Variant.Primary ? 0.84 : 0.72
        blurRadius: 20
        tintColor: root.variant === Variant.Primary ? "#0066FF" : "transparent"
    }
    
    contentItem: Text {
        font.family: "SF Pro Display"
        font.pixelSize: 15
        font.weight: root.variant === Variant.Primary ? Font.Medium : Font.Regular
        color: root.variant === Variant.Primary ? "white" : "#E8E8ED"
    }
    
    // Spring animation on press
    onPressed: root.scale = 0.96
    onReleased: root.scale = 1.0
    Behavior on scale { SpringAnimation { spring: 2; damping: 0.8 } }
}

// LiquidSheet.qml — Bottom sheet / modal
Popup {
    id: root
    width: Math.min(parent.width, 520)
    enter: Transition {
        NumberAnimation { property: "y"; from: parent.height; to: parent.height - root.height; duration: 320; easing.type: Easing.OutExpo }
        OpacityAnimation { from: 0; to: 1; duration: 200 }
    }
    exit: Transition {
        NumberAnimation { property: "y"; to: parent.height; duration: 240; easing.type: Easing.InExpo }
        OpacityAnimation { from: 1; to: 0; duration: 160 }
    }
    background: LiquidGlassPanel { blurRadius: 40; opacity: 0.84 }
    dim: true
    modal: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
}
```

---

## 3. Atualização de Dependências & Bibliotecas

### 3.1 Matriz de Versões (Target: Nov 2026)

| Camada | Biblioteca | Atual | Target | Ação |
|--------|------------|-------|--------|------|
| **Runtime** | Rust | 1.78 | **1.82+** | `rustup update` |
| | Qt | 4.7 / 5.15 | **6.8 LTS** | Migration completa |
| | CMake | 3.22 | **3.30+** | Update |
| **Core (Rust)** | `tokio` | 1.35 | **1.40+** | `cargo upgrade` |
| | `tokio-tungstenite` | 0.21 | **0.24+** | WebSocket |
| | `prost` / `prost-types` | 0.12 | **0.13+** | Protobuf |
| | `snow` | 0.9 | **0.10+** | Noise XX |
| | `rusqlite` | 0.31 | **0.34+** | SQLite async |
| | `x25519-dalek` | 2.0 | **2.1+** | Crypto |
| | `ed25519-dalek` | 2.0 | **2.2+** | EdDSA |
| | `aes-gcm` | 0.10 | **0.11+** | AEAD |
| | `tracing` | 0.1 | **0.1.40+** | Logging |
| **QML/Qt** | Qt | 4.7/5.15 | **6.8 LTS** | Major migration |
| | Kirigami | N/A | **6.8** | New dependency |
| | QtGraphicalEffects | 1.0 | **Built-in Qt6** | Replace |
| | QtQuick.Controls | 2.15 | **6.8** | Material/Fluent style |
| | QtQuick.Layouts | 1.15 | **6.8** | Layouts |
| | QtQuick.Templates | 2.15 | **6.8** | Templates |
| **Desktop (Tauri)** | Tauri | 2.0 | **2.2+** | `cargo upgrade` |
| | Vue | 3.4 | **3.5+** | `<script setup>` |
| | Vite | 5.4 | **5.5+** | Build |
| | TypeScript | 5.4 | **5.7+** | Types |
| | Pinia | 2.1 | **2.3+** | State |
| **Build/CI** | cargo-deb | 2.0 | **2.1+** | Debian pkg |
| | cargo-tauri | 2.0 | **2.2+** | Tauri build |
| | docker/buildx | latest | **v0.16+** | Multiarch |
| **Mobile/ARM** | rustup target | armv7 | **aarch64 + armv7** | Add target |
| | clang | 14 | **18+** | Cross-compile |

### 3.2 Qt5 → Qt6 Migration Checklist

| Componente | Qt5 | Qt6 | Ação |
|------------|-----|-----|------|
| **Imports QML** | `QtQuick 2.15` | `QtQuick 6.8` | Update all .qml |
| | `QtQuick.Controls 2.15` | `QtQuick.Controls 6.8` | + `import QtQuick.Controls.Material 6.8` |
| | `QtQuick.Layouts 1.15` | `QtQuick.Layouts 6.8` | |
| | `QtGraphicalEffects 1.0` | `QtGraphicalEffects 6.8` | Built-in |
| **C++ Plugin** | `QScriptValue` (Qt4/5) | `QJSValue` (Qt5/6) | Already done |
| | `QDeclarative*` | `QQml*` | Update includes |
| | `Q_PLUGIN_METADATA` | `QML_ELEMENT` + `QML_NAMED_ELEMENT` | Modern registration |
| **Build** | qmake | **CMake 3.30+** | Migrate `wazappcoreplugin.pro` → `CMakeLists.txt` |
| | `pkg-config` Qt5 | `pkg-config` Qt6 | `find_package(Qt6 REQUIRED COMPONENTS Quick Qml Network Sql)` |
| **Deploy** | `linuxdeployqt` | `linuxdeploy` + `linuxdeploy-plugin-qt` | AppImage |
| | `cargo-deb` | `cargo-deb` (works) | Keep |

### 3.3 Scripts de Atualização

```bash
#!/bin/bash
# scripts/update_deps.sh — Executa no CI/CD antes de build

set -euo pipefail

echo "=== Updating Rust toolchain ==="
rustup update stable
rustup target add aarch64-unknown-linux-gnu armv7-unknown-linux-gnueabihf x86_64-unknown-linux-gnu

echo "=== Updating crates ==="
cd wazapp-core
cargo upgrade --incompatible --allow-prerelease
cd ../app
npm update --latest
npm audit fix --force

echo "=== Qt6 deps (host) ==="
# Ubuntu 24.04 / Debian 13
sudo apt update && sudo apt install -y \
  qt6-base-dev qt6-declarative-dev qt6-quick-dev \
  qt6-tools-dev libqt6quick6-dev cmake 3.30+

echo "=== Cross-compile targets (ARM64) ==="
rustup target add aarch64-unknown-linux-gnu
# Sysroot para cross-compile
sudo apt install -y gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
  libc6-dev-arm64-cross libstdc++6-arm64-cross \
  qt6-base-dev-arm64-cross qt6-declarative-dev-arm64-cross
```

---

## 4. Pipeline de Release & Publicação

### 4.1 Versionamento (SemVer + CalVer)

```
Formato: MAJOR.MINOR.PATCH[-PRERELEASE]+BUILD
Exemplos:
  1.0.0           # Primeira release estável
  1.1.0-beta.1    # Beta público
  1.1.0-rc.1      # Release candidate
  2.0.0           # Breaking changes
```

**Changelog**: Mantido em `CHANGELOG.md` (Keep a Changelog format).  
**Git Tags**: `v1.0.0`, `v1.1.0-beta.1`, etc.

### 4.2 Pipeline CI/CD (GitHub Actions)

```yaml
# .github/workflows/release.yml
name: Release Pipeline

on:
  push:
    tags: ['v*']
  workflow_dispatch:
    inputs:
      version:
        description: 'Version (e.g., 1.0.0)'
        required: true
      prerelease:
        type: boolean
        default: false

permissions:
  contents: write
  packages: write
  attestations: write
  id-token: write

jobs:
  # ===== 1. VALIDATION =====
  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Setup Rust
        uses: dtolnay/rust-toolchain@stable
        with:
          targets: aarch64-unknown-linux-gnu armv7-unknown-linux-gnueabihf x86_64-unknown-linux-gnu
      - name: Cache cargo
        uses: Swatinem/rust-cache@v2
      - name: Check fmt & clippy
        run: |
          cd wazapp-core && cargo fmt --check && cargo clippy -- -D warnings
      - name: Run tests
        run: cd wazapp-core && cargo test --all-targets
      - name: TypeScript check
        run: cd app && npm run typecheck
      - name: Lint Vue
        run: cd app && npm run lint

  # ===== 2. BUILD MATRIX =====
  build:
    needs: validate
    strategy:
      matrix:
        include:
          - target: aarch64-unknown-linux-gnu
            artifact: wazapp-linux-arm64
            runner: ubuntu-latest
            cross: true
          - target: armv7-unknown-linux-gnueabihf
            artifact: wazapp-linux-armv7
            runner: ubuntu-latest
            cross: true
          - target: x86_64-unknown-linux-gnu
            artifact: wazapp-linux-x64
            runner: ubuntu-latest
            cross: false
          - target: x86_64-pc-windows-msvc
            artifact: wazapp-windows-x64
            runner: windows-latest
            cross: false
          - target: x86_64-apple-darwin
            artifact: wazapp-macos-x64
            runner: macos-latest
            cross: false
            # Tauri DMG handled separately
    runs-on: ${{ matrix.runner }}
    steps:
      - uses: actions/checkout@v4
      - name: Setup toolchain
        uses: dtolnay/rust-toolchain@stable
        with:
          target: ${{ matrix.target }}
      - name: Install cross-compile deps
        if: matrix.cross
        run: |
          sudo apt update && sudo apt install -y \
            gcc-${{ matrix.target }}-linux-gnu g++-${{ matrix.target }}-linux-gnu \
            libc6-dev-${{ matrix.target }}-cross libstdc++6-${{ matrix.target }}-cross
      - name: Build wazapp-core
        run: |
          cd wazapp-core
          cargo build --target ${{ matrix.target }} --release
      - name: Build Tauri App (desktop targets)
        if: runner.os != 'Linux' || matrix.target == 'x86_64-unknown-linux-gnu'
        run: |
          cd app && npm ci && npm run build
          cd ../app/src-tauri
          cargo tauri build --target ${{ matrix.target }} --release
      - name: Upload artifacts
        uses: actions/upload-artifact@v4
        with:
          name: ${{ matrix.artifact }}
          path: |
            wazapp-core/target/${{ matrix.target }}/release/wazapp*
            app/src-tauri/target/${{ matrix.target }}/release/bundle/**

  # ===== 3. HARMATTAN / MEEGO BUILD =====
  build-harmattan:
    needs: validate
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install ARMv7 toolchain
        run: |
          sudo apt update && sudo apt install -y \
            gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf \
            libc6-dev-armhf-cross libstdc++6-armhf-cross \
            qt6-base-dev-armhf-cross qt6-declarative-dev-armhf-cross
      - name: Build for Harmattan
        run: ./scripts/build_harmattan.sh
      - name: Upload .deb
        uses: actions/upload-artifact@v4
        with:
          name: wazapp-harmattan-armel
          path: dist/wazapp_*.deb

  # ===== 4. PACKAGE & SIGN =====
  package:
    needs: [build, build-harmattan]
    runs-on: ubuntu-latest
    permissions:
      contents: write
      id-token: write
      attestations: write
    steps:
      - uses: actions/checkout@v4
      - name: Download all artifacts
        uses: actions/download-artifact@v4
        with:
          path: artifacts
      - name: Generate checksums
        run: |
          cd artifacts
          sha256sum $(find . -type f) > SHA256SUMS.txt
          cat SHA256SUMS.txt
      - name: Sign artifacts (cosign keyless)
        uses: sigstore/cosign-installer@v3
        with:
          cosign-release: 'v2.2'
      - name: Sign all binaries
        run: |
          for f in artifacts/**/wazapp*; do
            [ -f "$f" ] && cosign sign-blob --yes --output-signature "$f.sig" "$f"
          done
      - name: Upload signatures
        uses: actions/upload-artifact@v4
        with:
          name: signatures
          path: artifacts/**/*.sig

  # ===== 5. RELEASE =====
  release:
    needs: [package]
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - uses: actions/checkout@v4
      - name: Download artifacts
        uses: actions/download-artifact@v4
        with:
          path: release-assets
      - name: Create Release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: ${{ github.ref_name }}
          name: WazApp ${{ github.ref_name }}
          body_path: CHANGELOG.md
          draft: false
          prerelease: ${{ github.event.inputs.prerelease == 'true' }}
          files: |
            release-assets/**/wazapp*
            release-assets/SHA256SUMS.txt
            release-assets/**/*.sig
          generate_release_notes: true
```

### 4.3 Estratégia de Distribuição

| Plataforma | Canal | Formato | Assinatura | Atualização |
|------------|-------|---------|------------|-------------|
| **Nova MeeGo** | Loja oficial / sideload | .deb (ARM64) | cosign + .minisig | apt / manual |
| **Linux Desktop** | GitHub Releases / Flathub | AppImage / .deb / .rpm | cosign | AppImageUpdate / Flatpak |
| **Windows** | GitHub Releases / Microsoft Store | .msi / .exe | Authenticode | MSIX / winget |
| **macOS** | GitHub Releases / Homebrew | .dmg / .app.tar.gz | Notarização Apple | Sparkle / brew |
| **Harmattan (N9)** | Manual / Ovi | .deb (armel) | GPG | Manual |

---

## 5. Rebrand — Liquid Glass

### 5.1 Identidade Visual

| Elemento | Antes (Meego/Metro) | Novo (Liquid Glass) |
|----------|---------------------|---------------------|
| **Nome** | WazApp | **WazApp** (mantém) |
| **Tagline** | "WhatsApp para N9" | **Privado. Fluido. Seu.** |
| **Logo** | Verde WhatsApp + "W" | **W translúcido + gradiente líquido** |
| **Cor Primária** | #00a884 (Verde WA) / #0078D7 (Metro) | **#0066FF Liquid Blue** |
| **Background** | #1a1a1a / #000000 | **Adaptativo** (Wallpaper blur) |
| **Tipografia** | Meego / Selawik | **SF Pro / Inter** + Variable Font |
| **Ícones** | Meego / Metro outline | **SF Symbols style** — outline + fill |
| **Motion** | Linear / Ease-out | **Spring physics** (damping 0.8) |

### 5.2 Assets Necessários

| Asset | Tamanhos | Formato | Uso |
|-------|----------|---------|-----|
| **App Icon** | 16, 32, 48, 64, 128, 256, 512, 1024 | PNG + SVG | Launcher, Store |
| **Splash** | 854x480 (N9), 1280x720, 1920x1080 | PNG | Boot |
| **Feature Graphic** | 1024x500 | PNG | Play Store / Loja |
| **Screenshots** | Phone (854x480), Desktop (1920x1080) | PNG | Listagem |
| **OG Image** | 1200x630 | PNG | Social/Links |

### 5.3 Checklist de Rebrand

- [ ] **Logo**: Vetor (SVG) master + PNGs em todas as resoluções
- [ ] **Splash Screen**: Animação de entrada (fade + slide up, 600ms spring)
- [ ] **App Icon**: Rounded corners (iOS) + adaptive icon (Android) + .ico (Win)
- [ ] **Store Listing**: PT-BR, EN, ES descrições + screenshots localizados
- [ ] **Privacy Policy**: URL hospedada (GitHub Pages / site próprio)
- [ ] **Terms of Service**: URL hospedada
- [ ] **Support Email**: support@wazapp.im (configurar forward)
- [ ] **Website**: wazapp.im — landing com download direto + docs

---

## 6. Cronograma Sugerido (12 Semanas)

| Semana | Entregável | Critério de Pronto |
|--------|------------|---------------------|
| **1-2** | **Foundation** | Tokens Liquid Glass implementados; Qt6 build OK; CI verde |
| **3-4** | **Core QML Migration** | Qt6 + Kirigami build; Pages migradas; Tests passam |
| **5-6** | **Liquid Glass Components** | LiquidGlassPanel, LiquidButton, LiquidSheet, LiquidList prontos; Storybook/preview |
| **7-8** | **App Pages Migration** | PairingPage, ChatListPage, ChatPage, SettingsPage em Liquid Glass; Gestos OK |
| **9** | **Desktop Tauri** | Vue 3 + Liquid Glass parity; Tray + notificações; Build multiarch |
| **10** | **Harmattan/ARM Build** | Cross-compile ARMv7 + ARM64; .deb gerado; Testado em emulador |
| **11** | **Release Pipeline** | CI/CD completo; Assinatura cosign; Release draft automático |
| **12** | **Polish + Release** | QA completo; A11y audit; Store assets; Release v1.0.0 |

---

## 6. Critérios de Aceite (Definition of Done)

| Categoria | Critério |
|-----------|----------|
| **Funcional** | Pareamento QR → Chat → Mensagens tempo real → Reconexão automática |
| **Persistência** | Sessão sobrevive a reboot; Mensagens offline → sync ao reconectar |
| **UI/UX** | 60fps sustentado; Animações spring; Reduce-motion respeitado; WCAG AA |
| **Performance** | Cold start < 1.5s; Memória < 150MB; Battery < 3%/h idle |
| **Segurança** | Noise XX verificado; Chaves no SQLite criptografado; Sem logs sensíveis |
| **Distribuição** | .deb ARM64/ARMv7 instalável; AppImage x86_64; Assinaturas verificáveis |
| **Docs** | README + CHANGELOG + INSTALL.md + DEVELOPER.md atualizados |

---

## 7. Riscos & Mitigações

| Risco | Prob. | Impacto | Mitigação |
|-------|-------|---------|-----------|
| WhatsApp muda protocolo | Alta | Crítico | Monitorar Unison/oxidezap; Feature flag para fallback WebView |
| Qt6 migration bugs | Média | Alto | Testes E2E em cada PR; Canary build semanal |
| Liquid Glass perf. em ARMv7 | Média | Médio | Fallback blur=0 para devices < 2GB RAM; QT_QUICK_BACKEND=software |
| Loja rejeita (unofficial) | Média | Alto | Disclaimer claro; "Use por sua conta"; Não usar marca WhatsApp no nome |
| Cross-compile ARMv7 falha | Baixa | Médio | Docker builder fixo (docker pull wazapp/builder:armv7) |

---

## 8. Próximos Passos Imediatos

1. **Aprovar este SDD** → Criar issues GitHub (#1-#15) baseados nas seções acima
2. **Setup CI/CD** → Ativar workflow release.yml + branch protection
3. **Sprint 1 (Semanas 1-2)** → Tokens Liquid Glass + Qt6 build + CI verde
4. **Design Review** → Validar componentes Liquid Glass com stakeholders
5. **Migration Sprint** → Qt6 + Kirigami migration (paralelo com design)

---

**Aprovação**: _________________________  **Data**: _______________

**Tech Lead**: _________________________  **Data**: _______________

**Product Owner**: _________________________  **Data**: _______________

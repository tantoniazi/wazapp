/***************************************************************************
**
** Copyright (c) 2024, WazApp Team
**
** This file is part of WazApp, a WhatsApp client for MeeGo Harmattan
** platform that allows communication with WhatsApp users.
**
** WazApp is free software: you can redistribute it and/or modify it under
** the terms of the GNU General Public License as published by the
** Free Software Foundation, either version 2 of the License, or
** (at your option) any later version.
**
** WazApp is distributed in the hope that it will be useful,
** but WITHOUT ANY WARRANTY; without even the implied warranty of
** MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
** See the GNU General Public License for more details.
**
** You should have received a copy of the GNU General Public License
** along with WazApp. If not, see http://www.gnu.org/licenses/.
**
****************************************************************************/
import QtQuick 1.1
import com.nokia.meego 1.0
import com.nokia.extras 1.0
import WazAppCore 1.0

// Metro W10M Design Tokens
property color metroBg: "#000000"
property color metroSurface: "#1F1F1F"
property color metroSurfaceAlt: "#333333"
property color metroText: "#FFFFFF"
property color metroTextSecondary: "#CCCCCC"
property color metroTextDisabled: "#666666"
property color metroDivider: "#2B2B2B"
property color metroBorder: "#999999"
property color metroAccent: "#0078D7"
property color metroAccentHover: "#1084D8"
property color metroError: "#E81123"

PageStackWindow {
    id: appWindow

    // WazAppCore singleton para WhatsApp backend via Rust FFI
    WazAppCore {
        id: wazappCore
        onInitializedChanged: {
            if (wazappCore.initialized) {
                console.log("WazAppCore pronto, versão:", wazappCore.version)
                startSession()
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
        onMessageReceived: {
            handleIncomingMessage(jid, text, timestamp)
        }
        onError: {
            showError(error)
        }
        onSessionClosed: {
            showError("Sessão encerrada")
            appWindow.pageStack.pop(null)
        }
    }

    // Estado da aplicação
    property int currentSessionId: -1
    property variant conversationsModel: ListModel {}
    property variant messagesModel: ListModel {}
    property string currentJid: ""
    property string currentContactName: ""

    // Timer para expiração do QR code (60s)
    Timer {
        id: qrCodeTimer
        interval: 60000
        running: false
        onTriggered: {
            if (!wazappCore.initialized) return
            pairingPage.showError("QR code expirado. Tentando novamente...")
            wazappCore.stopSession(currentSessionId)
            startSession()
        }
    }

    function startSession() {
        if (wazappCore.initialized) {
            // Check if we have a saved session to resume
            if (wazappCore.hasSession(1)) {
                resumeSession()
            } else {
                currentSessionId = wazappCore.startSession(qrCallback, "WazApp N9")
                if (currentSessionId < 0) {
                    showError("Falha ao iniciar sessão: " + currentSessionId)
                }
            }
        }
    }

    function resumeSession() {
        if (wazappCore.initialized) {
            currentSessionId = wazappCore.resumeSession(qrCallback, "WazApp N9", 1)
            if (currentSessionId < 0) {
                showError("Falha ao retomar sessão: " + currentSessionId)
                // Fallback to new session
                startSession()
            }
        }
    }

    function qrCallback(eventType, payload) {
        // Eventos são tratados via sinais acima
        console.log("QR Callback:", eventType, payload ? payload.substr(0, 50) : "")
    }

    function sendMessage(jid, text) {
        if (currentSessionId >= 0) {
            wazappCore.sendMessage(currentSessionId, jid, text)
        }
    }

    function loadConversations() {
        // Em produção, carregar do SQLite via wazapp-core
        // Por ora, modelo vazio - será preenchido via onMessageReceived
    }

    function handleIncomingMessage(jid, text, timestamp) {
        // Adicionar à lista de conversas
        var found = false
        for (var i = 0; i < conversationsModel.count; i++) {
            var item = conversationsModel.get(i)
            if (item.jid === jid) {
                conversationsModel.set(i, {
                    jid: jid,
                    name: item.name,
                    lastMessage: text,
                    lastTime: timestamp,
                    unread: item.unread + 1,
                    avatar: item.avatar
                })
                found = true
                break
            }
        }
        if (!found) {
            conversationsModel.append({
                jid: jid,
                name: formatJid(jid),
                lastMessage: text,
                lastTime: timestamp,
                unread: 1,
                avatar: ""
            })
        }

        // Se estamos na conversa aberta, adicionar à lista de mensagens
        if (chatPage.visible && currentJid === jid) {
            messagesModel.append({
                jid: jid,
                text: text,
                fromMe: false,
                time: formatTime(timestamp),
                timestamp: timestamp
            })
            chatListView.positionViewAtEnd()
        }

        // Notificação nativa Harmattan
        if (!chatPage.visible || currentJid !== jid) {
            showNotification("Nova mensagem de " + formatJid(jid))
        }
    }

    function showNotification(text) {
        notification.bannerText = text
        notification.show()
    }

    function showError(text) {
        errorBanner.bannerText = text
        errorBanner.show()
    }

    function formatJid(jid) {
        // Remove @s.whatsapp.net ou @g.us
        return jid.replace("@s.whatsapp.net", "").replace("@g.us", "")
    }

    function formatTime(ts) {
        var date = new Date(ts * 1000)
        return date.toLocaleTimeString(Qt.locale(), {hour: "2-digit", minute: "2-digit"})
    }

    // Página de pareamento (QR Code)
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

            Image {
                id: logoImage
                source: "images/wazapp-logo.png"
                width: 80
                height: 80
                fillMode: Image.PreserveAspectFit
                smooth: true
            }

            Text {
                text: "WazApp"
                font.pixelSize: 28
                font.bold: true
                color: "white"
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Text {
                text: "Escaneie o QR code com seu WhatsApp"
                font.pixelSize: 18
                color: metroTextSecondary
                anchors.horizontalCenter: parent.horizontalCenter
                wrapMode: Text.WordWrap
                width: parent.width - 40
            }

            Rectangle {
                id: qrContainer
                width: 280
                height: 280
                anchors.horizontalCenter: parent.horizontalCenter
                color: "white"
                radius: 8
                border.width: 2
                border.color: metroDivider

                Image {
                    id: qrImage
                    anchors.centerIn: parent
                    width: 256
                    height: 256
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                Text {
                    id: qrWaitingText
                    text: "Gerando QR code..."
                    anchors.centerIn: parent
                    color: "#666666"
                    font.pixelSize: 16
                    visible: qrImage.source === ""
                }
            }

            Text {
                id: instructionsText
                text: "1. Abra WhatsApp no celular\n2. Aparelhos conectados → Conectar aparelho\n3. Aponte a câmera para o código"
                font.pixelSize: 14
                color: metroTextDisabled
                anchors.horizontalCenter: parent.horizontalCenter
                wrapMode: Text.WordWrap
                width: parent.width - 40
            }

            ProgressBar {
                id: qrProgress
                width: parent.width - 40
                anchors.horizontalCenter: parent.horizontalCenter
                indeterminate: true
                visible: qrImage.source === ""
            }
        }

        function show() {
            qrImage.source = ""
            qrWaitingText.visible = true
            qrProgress.visible = true
            qrCodeTimer.start()
            appWindow.pageStack.push(pairingPage)
        }

        function hide() {
            qrCodeTimer.stop()
            qrProgress.visible = false
        }

        function showError(text) {
            errorBanner.bannerText = text
            errorBanner.show()
        }
    }

    // Lista de conversas
    Page {
        id: chatListPage
        tools: ToolBarLayout {
            ToolIcon {
                platformIconId: "toolbar-compose"
                onClicked: {
                    // TODO: Nova conversa
                }
            }
            ToolIcon {
                platformIconId: "toolbar-search"
                onClicked: {
                    searchField.focus = true
                }
            }
            ToolIcon {
                platformIconId: "toolbar-view-menu"
                onClicked: {
                    menu.open()
                }
            }
        }

        Menu {
            id: menu
            visualParent: chatListPage
            MenuLayout {
                MenuItem { text: "Novo grupo"; onClicked: {} }
                MenuItem { text: "Configurações"; onClicked: settingsPage.open() }
                MenuItem { text: "Sair"; onClicked: Qt.quit() }
            }
        }

        Column {
            anchors.fill: parent

            // Barra de busca
            Rectangle {
                id: searchBar
                height: 50
                width: parent.width
                color: metroSurface
                border.width: 1
                border.color: metroDivider

                TextField {
                    id: searchField
                    anchors.fill: parent
                    anchors.margins: 10
                    placeholderText: "Buscar conversas..."
                    font.pixelSize: 18
                    color: "white"
                    background: Rectangle { color: "transparent" }
                    selectionColor: metroAccent
                }
            }

            // Lista de conversas
            ListView {
                id: chatListView
                anchors.fill: parent
                anchors.topMargin: searchBar.height
                model: conversationsModel
                delegate: chatListDelegate
                spacing: 1
            }
        }

        Component {
            id: chatListDelegate
            Item {
                width: parent.width
                height: 72

                Rectangle {
                    anchors.fill: parent
                    color: "transparent"
                    border.width: 1
                    border.color: metroDivider

                    // Avatar
                    Rectangle {
                        id: avatarRect
                        width: 52
                        height: 52
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 26
                        color: metroAccent
                        border.width: 2
                        border.color: metroAccentHover

                        Image {
                            id: avatarImg
                            anchors.fill: parent
                            source: avatar
                            fillMode: Image.PreserveAspectCrop
                            visible: avatar !== ""
                        }

                        Text {
                            id: avatarInitial
                            anchors.centerIn: parent
                            font.pixelSize: 20
                            font.bold: true
                            color: "white"
                            text: name.charAt(0).toUpperCase()
                            visible: avatar === ""
                        }

                        // Badge de não lidas
                        Rectangle {
                            id: unreadBadge
                            width: 20
                            height: 20
                            anchors.right: parent.right
                            anchors.top: parent.top
                            radius: 10
                            color: metroAccent
                            visible: unread > 0

                            Text {
                                anchors.centerIn: parent
                                font.pixelSize: 11
                                font.bold: true
                                color: "white"
                                text: unread > 99 ? "99+" : unread
                            }
                        }
                    }

                    // Info da conversa
                    Column {
                        id: infoColumn
                        anchors.left: avatarRect.right
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Row {
                            spacing: 8
                            Text {
                                text: name
                                font.pixelSize: 18
                                font.bold: true
                                color: "white"
                            }
                            Text {
                                text: formatTime(lastTime)
                                font.pixelSize: 13
                                color: metroTextSecondary
                            }
                        }

                        Row {
                            spacing: 8
                            Text {
                                text: lastMessage
                                font.pixelSize: 15
                                color: metroTextSecondary
                                width: parent.width - avatarRect.width - 40
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        openChat(jid, name, avatar)
                    }
                }
            }
        }

        function openChat(jid, name, avatar) {
            currentJid = jid
            currentContactName = name
            chatPage.contactName = name
            chatPage.contactAvatar = avatar
            chatPage.jid = jid
            messagesModel.clear()
            appWindow.pageStack.push(chatPage)
        }
    }

    // Página de conversa
    Page {
        id: chatPage
        property string contactName: ""
        property string contactAvatar: ""
        property string jid: ""

        tools: ToolBarLayout {
            ToolIcon {
                platformIconId: "toolbar-back"
                onClicked: {
                    appWindow.pageStack.pop()
                }
            }

            Item {
                width: parent.width - 100
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10

                    Rectangle {
                        id: chatAvatar
                        width: 36
                        height: 36
                        radius: 18
                        color: metroAccent
                        border.width: 2
                        border.color: metroAccentHover

                        Image {
                            anchors.fill: parent
                            source: chatPage.contactAvatar
                            fillMode: Image.PreserveAspectCrop
                            visible: chatPage.contactAvatar !== ""
                        }
                        Text {
                            anchors.centerIn: parent
                            font.pixelSize: 14
                            font.bold: true
                            color: "white"
                            text: chatPage.contactName.charAt(0).toUpperCase()
                            visible: chatPage.contactAvatar === ""
                        }
                    }

                    Column {
                        Text {
                            text: chatPage.contactName
                            font.pixelSize: 18
                            font.bold: true
                            color: "white"
                        }
                        Text {
                            text: "online"
                            font.pixelSize: 12
                            color: metroAccent
                        }
                    }
                }
            }

            ToolIcon {
                platformIconId: "toolbar-view-menu"
                onClicked: {
                    chatMenu.open()
                }
            }
        }

        Menu {
            id: chatMenu
            visualParent: chatPage
            MenuLayout {
                MenuItem { text: "Ver contato"; onClicked: {} }
                MenuItem { text: "Mídia compartilhada"; onClicked: {} }
                MenuItem { text: "Silenciar"; onClicked: {} }
                MenuItem { text: "Limpar conversa"; onClicked: {} }
            }
        }

        Column {
            anchors.fill: parent

            // Área de mensagens
            ListView {
                id: chatListView
                anchors.fill: parent
                anchors.bottomMargin: inputArea.height
                model: messagesModel
                delegate: messageDelegate
                spacing: 4
                clip: true

                onCountChanged: {
                    if (count > 0) {
                        positionViewAtEnd()
                    }
                }
            }

            // Área de input
            Rectangle {
                id: inputArea
                width: parent.width
                height: 60
                color: metroSurface
                border.width: 1
                border.color: metroDivider

                Row {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    ToolIcon {
                        platformIconId: "toolbar-attach"
                        onClicked: {}
                    }

                    TextArea {
                        id: messageInput
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 120
                        height: 40
                        font.pixelSize: 17
                        color: "white"
                        background: Rectangle {
                            anchors.fill: parent
                            color: metroSurfaceAlt
                            radius: 20
                        }
                        selectionColor: "#00a884"
                        placeholderText: "Mensagem"
                        wrapMode: Text.Wrap
                        maximumHeight: 100
                    }

                    Rectangle {
                        id: sendBtn
                        width: 48
                        height: 48
                        radius: 24
                        color: metroAccent
                        visible: messageInput.text.length > 0

                        ToolIcon {
                            anchors.centerIn: parent
                            platformIconId: "toolbar-send"
                            color: "white"
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                sendMessage()
                            }
                        }
                    }
                }
            }
        }

        function sendMessage() {
            var text = messageInput.text.trim()
            if (text.length === 0) return

            sendMessage(jid, text)

            // Adicionar otimisticamente
            messagesModel.append({
                jid: jid,
                text: text,
                fromMe: true,
                time: new Date().toLocaleTimeString(Qt.locale(), {hour: "2-digit", minute: "2-digit"}),
                timestamp: Date.now() / 1000
            })
            messageInput.text = ""
            chatListView.positionViewAtEnd()
        }
    }

    // Página de configurações
    Page {
        id: settingsPage
        tools: ToolBarLayout {
            ToolIcon {
                platformIconId: "toolbar-back"
                onClicked: appWindow.pageStack.pop()
            }
            Text {
                text: "Configurações"
                font.pixelSize: 20
                font.bold: true
                color: "white"
                anchors.centerIn: parent
            }
        }

        Column {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 20

            Text {
                text: "Conta"
                font.pixelSize: 18
                font.bold: true
                color: metroAccent
            }

            Button {
                text: "Desconectar WhatsApp"
                width: parent.width
                onClicked: {
                    wazappCore.stopSession(currentSessionId)
                    currentSessionId = -1
                    appWindow.pageStack.pop(null)
                    pairingPage.show()
                }
            }

            Button {
                text: "Sair do WazApp"
                width: parent.width
                onClicked: Qt.quit()
            }

            Text {
                text: "Sobre"
                font.pixelSize: 18
                font.bold: true
                color: metroAccent
            }

            Text {
                text: "WazApp 0.1.0\nCliente WhatsApp não oficial para Nokia N9\nBaseado em wazapp-core (Rust)"
                font.pixelSize: 14
                color: "#aaaaaa"
                wrapMode: Text.WordWrap
            }
        }
    }

    // Componentes compartilhados
    InfoBanner {
        id: notification
        timeout: 3000
        bannerText: ""
    }

    InfoBanner {
        id: errorBanner
        timeout: 5000
        bannerText: ""
    }

    Component.onCompleted: {
        // Inicializar WazAppCore (construtor já chama wz_init)
        console.log("WazApp iniciado")
    }
}
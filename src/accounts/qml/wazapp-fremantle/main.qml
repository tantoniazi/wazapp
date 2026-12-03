/***************************************************************************
**
** Copyright (c) 2024, WazApp Team
**
** This file is part of WazApp, a WhatsApp client for Maemo 5 Fremantle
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
***************************************************************************/
import QtQuick 1.0
import com.nokia.maemo 1.0
import Qt.labs.gestures 1.0
import WazAppCore 1.0

// Fremantle Design Tokens (Hildon theme)
property color hildonBg: "#1a1a1a"
property color hildonSurface: "#2a2a2a"
property color hildonText: "#ffffff"
property color hildonTextDim: "#aaaaaa"
property color hildonHighlight: "#3465a4"
property color hildonBorder: "#444444"
property color hildonAccent: "#f57900"
property color hildonError: "#ef2929"

Window {
    id: appWindow
    width: 800
    height: 480
    visibility: "FullScreen"
    color: hildonBg

    // PageStack for navigation (manual management)
    property variant pageStack: []

    // WazAppCore singleton for WhatsApp backend via Rust FFI
    WazAppCore {
        id: wazappCore
        onInitializedChanged: {
            if (wazappCore.initialized) {
                console.log("WazAppCore ready, version:", wazappCore.version)
                startSession()
            }
        }
        onQrCodeReceived: {
            qrImage.source = "data:image/png;base64," + base64Png
            showPage(pairingPage)
            qrCodeTimer.start()
        }
        onConnected: {
            hidePage(pairingPage)
            pushPage(chatListPage)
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
            popPage()
        }
    }

    // Application state
    property int currentSessionId: -1
    property variant conversationsModel: ListModel {}
    property variant messagesModel: ListModel {}
    property string currentJid: ""
    property string currentContactName: ""

    // Timer for QR code expiration (60s)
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
            if (wazappCore.hasSession(1)) {
                resumeSession()
            } else {
                currentSessionId = wazappCore.startSession(qrCallback, "WazApp N900")
                if (currentSessionId < 0) {
                    showError("Falha ao iniciar sessão: " + currentSessionId)
                }
            }
        }
    }

    function resumeSession() {
        if (wazappCore.initialized) {
            currentSessionId = wazappCore.resumeSession(qrCallback, "WazApp N900", 1)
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
        if (currentSessionId >= 0) {
            wazappCore.sendMessage(currentSessionId, jid, text)
        }
    }

    function loadConversations() {
        // In production, load from SQLite via wazapp-core
    }

    function handleIncomingMessage(jid, text, timestamp) {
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
        return jid.replace("@s.whatsapp.net", "").replace("@g.us", "")
    }

    function formatTime(ts) {
        var date = new Date(ts * 1000)
        return date.toLocaleTimeString(Qt.locale(), {hour: "2-digit", minute: "2-digit"})
    }

    // Page stack management
    function pushPage(page) {
        pageStack.push(page)
        page.visible = true
        if (pageStack.length > 1) {
            pageStack[pageStack.length - 2].visible = false
        }
    }

    function popPage() {
        if (pageStack.length > 0) {
            var page = pageStack.pop()
            page.visible = false
            if (pageStack.length > 0) {
                pageStack[pageStack.length - 1].visible = true
            }
        }
    }

    function showPage(page) {
        if (pageStack.length === 0) {
            pushPage(page)
        } else {
            pageStack[pageStack.length - 1].visible = false
            pageStack.push(page)
            page.visible = true
        }
    }

    function hidePage(page) {
        page.visible = false
    }

    // ===== PAIRING PAGE (QR CODE) =====
    Item {
        id: pairingPage
        visible: false
        anchors.fill: parent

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
                color: hildonText
                anchors.horizontalCenter: parent.horizontalCenter
            }

            Text {
                text: "Escaneie o QR code com seu WhatsApp"
                font.pixelSize: 18
                color: hildonTextDim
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
                border.color: hildonBorder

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
                color: hildonTextDim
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

        // Toolbar
        ToolBar {
            anchors.bottom: parent.bottom
            width: parent.width
            ToolButton {
                flat: true
                iconSource: "toolbar-close"
                onClicked: {
                    wazappCore.stopSession(currentSessionId)
                    Qt.quit()
                }
            }
        }

        function show() {
            qrImage.source = ""
            qrWaitingText.visible = true
            qrProgress.visible = true
            qrCodeTimer.start()
            showPage(pairingPage)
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

    // ===== CHAT LIST PAGE =====
    Item {
        id: chatListPage
        visible: false
        anchors.fill: parent

        Column {
            anchors.fill: parent

            // Search bar
            Rectangle {
                id: searchBar
                height: 50
                width: parent.width
                color: hildonSurface
                border.width: 1
                border.color: hildonBorder

                TextInput {
                    id: searchField
                    anchors.fill: parent
                    anchors.margins: 10
                    placeholderText: "Buscar conversas..."
                    font.pixelSize: 18
                    color: hildonText
                    backgroundVisible: false
                    selectionColor: hildonAccent
                }
            }

            // Conversations list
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
                    border.color: hildonBorder

                    // Avatar
                    Rectangle {
                        id: avatarRect
                        width: 52
                        height: 52
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        radius: 26
                        color: hildonAccent
                        border.width: 2
                        border.color: hildonHighlight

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

                        // Unread badge
                        Rectangle {
                            id: unreadBadge
                            width: 20
                            height: 20
                            anchors.right: parent.right
                            anchors.top: parent.top
                            radius: 10
                            color: hildonAccent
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

                    // Conversation info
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
                                color: hildonText
                            }
                            Text {
                                text: formatTime(lastTime)
                                font.pixelSize: 13
                                color: hildonTextDim
                            }
                        }

                        Row {
                            spacing: 8
                            Text {
                                text: lastMessage
                                font.pixelSize: 15
                                color: hildonTextDim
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
            pushPage(chatPage)
        }

        // Toolbar
        ToolBar {
            anchors.bottom: parent.bottom
            width: parent.width
            ToolButton {
                flat: true
                iconSource: "toolbar-compose"
                onClicked: {
                    // TODO: New chat
                }
            }
            ToolButton {
                flat: true
                iconSource: "toolbar-search"
                onClicked: {
                    searchField.focus = true
                }
            }
            ToolButton {
                flat: true
                iconSource: "toolbar-view-menu"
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
    }

    // ===== CHAT PAGE =====
    Item {
        id: chatPage
        visible: false
        anchors.fill: parent
        property string contactName: ""
        property string contactAvatar: ""
        property string jid: ""

        Column {
            anchors.fill: parent

            // Messages area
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

            // Input area
            Rectangle {
                id: inputArea
                width: parent.width
                height: 60
                color: hildonSurface
                border.width: 1
                border.color: hildonBorder

                Row {
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    ToolButton {
                        flat: true
                        iconSource: "toolbar-attach"
                        onClicked: {}
                    }

                    TextInput {
                        id: messageInput
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 120
                        height: 40
                        font.pixelSize: 17
                        color: hildonText
                        backgroundVisible: true
                        backgroundColor: hildonBorder
                        selectionColor: hildonAccent
                        placeholderText: "Mensagem"
                        wrapMode: TextInput.Wrap
                    }

                    Rectangle {
                        id: sendBtn
                        width: 48
                        height: 48
                        radius: 24
                        color: hildonAccent
                        visible: messageInput.text.length > 0

                        ToolButton {
                            anchors.centerIn: parent
                            flat: true
                            iconSource: "toolbar-send"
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

            // Optimistic UI update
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

        // Toolbar
        ToolBar {
            anchors.top: parent.top
            width: parent.width
            ToolButton {
                flat: true
                iconSource: "toolbar-back"
                onClicked: {
                    popPage()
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
                        color: hildonAccent
                        border.width: 2
                        border.color: hildonHighlight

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
                            color: hildonText
                        }
                        Text {
                            text: "online"
                            font.pixelSize: 12
                            color: hildonAccent
                        }
                    }
                }
            }

            ToolButton {
                flat: true
                iconSource: "toolbar-view-menu"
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
    }

    // ===== SETTINGS PAGE =====
    Item {
        id: settingsPage
        visible: false
        anchors.fill: parent

        Column {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 20

            Text {
                text: "Configurações"
                font.pixelSize: 24
                font.bold: true
                color: hildonAccent
            }

            Rectangle {
                width: parent.width
                height: 1
                color: hildonBorder
            }

            Text {
                text: "Conta"
                font.pixelSize: 18
                font.bold: true
                color: hildonAccent
            }

            Button {
                text: "Desconectar WhatsApp"
                width: parent.width
                onClicked: {
                    wazappCore.stopSession(currentSessionId)
                    currentSessionId = -1
                    popPage()
                    pairingPage.show()
                }
            }

            Button {
                text: "Sair do WazApp"
                width: parent.width
                onClicked: Qt.quit()
            }

            Rectangle {
                width: parent.width
                height: 1
                color: hildonBorder
            }

            Text {
                text: "Sobre"
                font.pixelSize: 18
                font.bold: true
                color: hildonAccent
            }

            Text {
                text: "WazApp 0.1.0\nCliente WhatsApp não oficial para Nokia N900\nBaseado em wazapp-core (Rust)"
                font.pixelSize: 14
                color: hildonTextDim
                wrapMode: Text.WordWrap
            }
        }

        // Toolbar
        ToolBar {
            anchors.top: parent.top
            width: parent.width
            ToolButton {
                flat: true
                iconSource: "toolbar-back"
                onClicked: popPage()
            }
            Text {
                text: "Configurações"
                font.pixelSize: 20
                font.bold: true
                color: hildonText
                anchors.centerIn: parent
            }
        }
    }

    // ===== MESSAGE DELEGATE =====
    Component {
        id: messageDelegate
        Item {
            width: parent.width
            height: messageText.height + 30

            // Own message (right-aligned)
            Rectangle {
                id: ownBubble
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.min(parent.width * 0.75, messageText.width + 24)
                radius: 8
                color: hildonAccent
                visible: fromMe

                Text {
                    id: messageText
                    text: text
                    anchors.fill: parent
                    anchors.margins: 12
                    font.pixelSize: 16
                    color: "white"
                    wrapMode: Text.WordWrap
                }

                Text {
                    text: time
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 8
                    font.pixelSize: 10
                    color: "#cccccc"
                }
            }

            // Received message (left-aligned)
            Rectangle {
                id: otherBubble
                anchors.left: parent.left
                anchors.leftMargin: 14
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.min(parent.width * 0.75, messageText2.width + 24)
                radius: 8
                color: hildonSurface
                visible: !fromMe

                Text {
                    id: messageText2
                    text: text
                    anchors.fill: parent
                    anchors.margins: 12
                    font.pixelSize: 16
                    color: hildonText
                    wrapMode: Text.WordWrap
                }

                Text {
                    text: time
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 8
                    font.pixelSize: 10
                    color: hildonTextDim
                }
            }
        }
    }

    // ===== SHARED COMPONENTS =====
    Banner {
        id: notification
        timeout: 3000
        bannerText: ""
    }

    Banner {
        id: errorBanner
        timeout: 5000
        bannerText: ""
    }

    // Swipe gestures for navigation
    SwipeArea {
        anchors.fill: parent
        horizontalSwipe: true
        onSwipeLeft: {
            if (chatPage.visible) {
                // Swipe left in chat - could open menu
            }
        }
        onSwipeRight: {
            if (chatPage.visible) {
                popPage()  // Back gesture
            }
        }
    }

    Component.onCompleted: {
        console.log("WazApp Fremantle iniciado")
    }
}
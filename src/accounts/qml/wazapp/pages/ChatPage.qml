import QtQuick 1.1
import com.nokia.meego 1.0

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
                        text: qsTr("online")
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
            MenuItem { text: qsTr("Ver contato"); onClicked: {} }
            MenuItem { text: qsTr("Mídia compartilhada"); onClicked: {} }
            MenuItem { text: qsTr("Silenciar"); onClicked: {} }
            MenuItem { text: qsTr("Limpar conversa"); onClicked: {} }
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
                    selectionColor: metroAccent
                    placeholderText: qsTr("Mensagem")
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

        function loadMessages(jid) {
            // TODO: Carregar do SQLite via wazapp-core
        }
    }

    Component {
        id: messageDelegate
        Item {
            width: parent.width
            height: messageBubble.implicitHeight + 16

            // Alinhamento baseado em fromMe
            Row {
                id: messageRow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 8

                // Avatar para mensagens recebidas
                Rectangle {
                    id: otherAvatar
                    width: 32
                    height: 32
                    radius: 16
                    color: metroAccent
                    visible: !fromMe
                    Image {
                        anchors.fill: parent
                        source: avatar
                        fillMode: Image.PreserveAspectCrop
                        visible: avatar !== ""
                    }
                    Text {
                        anchors.centerIn: parent
                        font.pixelSize: 12
                        font.bold: true
                        color: "white"
                        text: name.charAt(0).toUpperCase()
                        visible: avatar === ""
                    }
                }

                // Bolha da mensagem
                Column {
                    id: messageColumn
                    spacing: 4
                    width: parent.width - (fromMe ? 8 : 48)

                    Rectangle {
                        id: messageBubble
                        width: messageText.implicitWidth + 24
                        height: messageText.implicitHeight + 16
                        radius: 0
                        color: fromMe ? metroAccent : metroSurfaceAlt
                        border.color: fromMe ? metroAccentHover : metroDivider
                        border.width: fromMe ? 0 : 1

                        Text {
                            id: messageText
                            anchors.fill: parent
                            anchors.margins: 12
                            font.pixelSize: 15
                            color: fromMe ? metroText : metroText
                            wrapMode: Text.Wrap
                            text: text
                        }
                    }

                    // Timestamp e status
                    Row {
                        spacing: 4
                        Text {
                            text: time
                            font.pixelSize: 11
                            color: metroTextSecondary
                        }
                        Item {
                            id: statusIcon
                            width: 16
                            height: 16
                            visible: fromMe
                            Image {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                source: status === "read" ? "images/double-check-blue.png" :
                                        status === "delivered" ? "images/double-check-gray.png" :
                                        "images/single-check-gray.png"
                            }
                        }
                    }
                }
            }
        }
    }
}
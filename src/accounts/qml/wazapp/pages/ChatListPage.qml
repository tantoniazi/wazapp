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
    id: chatListPage
    property alias model: chatListView.model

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
            MenuItem { text: qsTr("Novo grupo"); onClicked: {} }
            MenuItem { text: qsTr("Configurações"); onClicked: settingsPage.open() }
            MenuItem { text: qsTr("Sair"); onClicked: Qt.quit() }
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
                placeholderText: qsTr("Buscar conversas...")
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
        chatPage.contactName = name
        chatPage.contactAvatar = avatar
        chatPage.jid = jid
        messagesModel.clear()
        chatPage.loadMessages(jid)
        appWindow.pageStack.push(chatPage)
    }

    function formatTime(ts) {
        var date = new Date(ts * 1000)
        return date.toLocaleTimeString(Qt.locale(), {hour: "2-digit", minute: "2-digit"})
    }
}
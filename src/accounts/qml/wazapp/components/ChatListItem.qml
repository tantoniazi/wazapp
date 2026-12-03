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
***************************************************************************/
import QtQuick 1.1

Item {
    id: root
    width: parent.width
    height: 72
    property string jid: ""
    property string name: ""
    property string lastMessage: ""
    property int lastTime: 0
    property int unread: 0
    property string avatar: ""

    Rectangle {
        anchors.fill: parent
        color: "transparent"
        border.width: 1
        border.color: "#2B2B2B"

        // Avatar
        Rectangle {
            id: avatarRect
            width: 52
            height: 52
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            radius: 26
            color: "#0078D7"
            border.width: 2
            border.color: "#1084D8"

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
                color: "#0078D7"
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
                    color: "#CCCCCC"
                }
            }

            Row {
                spacing: 8
                Text {
                    text: lastMessage
                    font.pixelSize: 15
                    color: "#CCCCCC"
                    width: parent.width - avatarRect.width - 40
                    elide: Text.ElideRight
                }
            }
        }
    }

    function formatTime(ts) {
        var date = new Date(ts * 1000)
        return date.toLocaleTimeString(Qt.locale(), {hour: "2-digit", minute: "2-digit"})
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            // Handled by parent ListView delegate
        }
    }
}
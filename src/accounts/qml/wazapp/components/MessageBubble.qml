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
    height: messageText.height + 30
    property bool fromMe: false
    property string text: ""
    property string time: ""

    // Own message (right-aligned)
    Rectangle {
        id: ownBubble
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Math.min(parent.width * 0.75, messageText.width + 24)
        radius: 8
        color: "#00a884"
        visible: fromMe

        Text {
            id: messageText
            text: root.text
            anchors.fill: parent
            anchors.margins: 12
            font.pixelSize: 16
            color: "white"
            wrapMode: Text.WordWrap
        }

        Text {
            text: root.time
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
        color: "#2a2a2a"
        visible: !fromMe

        Text {
            id: messageText2
            text: root.text
            anchors.fill: parent
            anchors.margins: 12
            font.pixelSize: 16
            color: "#ffffff"
            wrapMode: Text.WordWrap
        }

        Text {
            text: root.time
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 8
            font.pixelSize: 10
            color: "#888888"
        }
    }
}
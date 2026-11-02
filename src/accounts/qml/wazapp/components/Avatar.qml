import QtQuick 1.1

Rectangle {
    id: avatar
    property string source: ""
    property string text: "?"
    property int size: 40
    property color bgColor: "#00a884"

    width: size
    height: size
    radius: size / 2
    color: bgColor
    border.width: 2
    border.color: "#008069"

    Image {
        anchors.fill: parent
        source: avatar.source
        fillMode: Image.PreserveAspectCrop
        visible: avatar.source !== ""
    }

    Text {
        anchors.centerIn: parent
        font.pixelSize: size * 0.5
        font.bold: true
        color: "white"
        text: avatar.text
        visible: avatar.source === ""
    }
}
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
    id: pairingPage
    property alias qrImage: qrImage.source
    property alias progressVisible: progressBar.visible

    tools: ToolBarLayout {
        ToolIcon {
            platformIconId: "toolbar-close"
            onClicked: {
                WazAppCore.stopSession(currentSessionId)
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
            text: qsTr("Escaneie o QR code com seu WhatsApp")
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
                id: waitingText
                text: qsTr("Gerando QR code...")
                anchors.centerIn: parent
                color: metroTextDisabled
                font.pixelSize: 16
                visible: qrImage.source === ""
            }
        }

        Text {
            id: instructionsText
            text: qsTr("1. Abra WhatsApp no celular\n2. Aparelhos conectados → Conectar aparelho\n3. Aponte a câmera para o código")
            font.pixelSize: 14
            color: metroTextDisabled
            anchors.horizontalCenter: parent.horizontalCenter
            wrapMode: Text.WordWrap
            width: parent.width - 40
        }

        ProgressBar {
            id: progressBar
            width: parent.width - 40
            anchors.horizontalCenter: parent.horizontalCenter
            indeterminate: true
            visible: qrImage.source === ""
        }
    }

    function show() {
        qrImage.source = ""
        progressBar.visible = true
    }

    function hide() {
        progressBar.visible = false
    }

    function showError(text) {
        // Sinal para main.qml mostrar InfoBanner
    }
}
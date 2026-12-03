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
    id: settingsPage

    tools: ToolBarLayout {
        ToolIcon {
            platformIconId: "toolbar-back"
            onClicked: appWindow.pageStack.pop()
        }
        Text {
            text: qsTr("Configurações")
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
            text: qsTr("Conta")
            font.pixelSize: 18
            font.bold: true
            color: metroAccent
        }

        Button {
            text: qsTr("Desconectar WhatsApp")
            width: parent.width
            onClicked: {
                wazappCore.stopSession(currentSessionId)
                currentSessionId = -1
                appWindow.pageStack.pop(null)
                pairingPage.show()
            }
        }

        Button {
            text: qsTr("Sair do WazApp")
            width: parent.width
            onClicked: Qt.quit()
        }

        Text {
            text: qsTr("Notificações")
            font.pixelSize: 18
            font.bold: true
            color: metroAccent
        }

        Row {
            spacing: 10
            Text {
                text: qsTr("Notificações push")
                font.pixelSize: 16
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
            }
            Switch {
                id: pushSwitch
                checked: true
                onToggled: {
                    // TODO: Salvar configuração
                }
            }
        }

        Row {
            spacing: 10
            Text {
                text: qsTr("Som de notificação")
                font.pixelSize: 16
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
            }
            Switch {
                id: soundSwitch
                checked: true
                onToggled: {
                    // TODO: Salvar configuração
                }
            }
        }

        Row {
            spacing: 10
            Text {
                text: qsTr("LED de notificação")
                font.pixelSize: 16
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
            }
            Switch {
                id: ledSwitch
                checked: true
                onToggled: {
                    // TODO: Salvar configuração
                }
            }
        }

        Text {
            text: qsTr("Privacidade")
            font.pixelSize: 18
            font.bold: true
            color: metroAccent
        }

        Row {
            spacing: 10
            Text {
                text: qsTr("Visto por último")
                font.pixelSize: 16
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
            }
            Switch {
                id: lastSeenSwitch
                checked: true
                onToggled: {
                    // TODO: Implementar
                }
            }
        }

        Row {
            spacing: 10
            Text {
                text: qsTr("Confirmação de leitura")
                font.pixelSize: 16
                color: "white"
                anchors.verticalCenter: parent.verticalCenter
            }
            Switch {
                id: readReceiptSwitch
                checked: true
                onToggled: {
                    // TODO: Implementar
                }
            }
        }

        Text {
            text: qsTr("Sobre")
            font.pixelSize: 18
            font.bold: true
            color: metroAccent
        }

        Text {
            text: qsTr("WazApp 0.1.0\nCliente WhatsApp não oficial para Nokia N9\nBaseado em wazapp-core (Rust)\n\nProtocolo: WhatsApp Web Linked Device\nCriptografia: Noise XX + AES-256-GCM")
            font.pixelSize: 14
            color: metroTextSecondary
            wrapMode: Text.WordWrap
        }

        Text {
            text: qsTr("⚠ Cliente não oficial - use por sua conta e risco")
            font.pixelSize: 12
            color: "#ff6b6b"
            wrapMode: Text.WordWrap
        }
    }
}
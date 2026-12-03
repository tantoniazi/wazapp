/***************************************************************************
**
** Copyright (c) 2012, Tarek Galal <tarek@wazapp.im>
**
** This file is part of Wazapp, an IM application for Meego Harmattan
** platform that allows communication with Whatsapp users.
**
** Wazapp is free software: you can redistribute it and/or modify it under
** the terms of the GNU General Public License as published by the
** Free Software Foundation, either version 2 of the License, or
** (at your option) any later version.
**
** Wazapp is distributed in the hope that it will be useful,
** but WITHOUT ANY WARRANTY; without even the implied warranty of
** MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
** See the GNU General Public License for more details.
**
** You should have received a copy of the GNU General Public License
** along with Wazapp. If not, see http://www.gnu.org/licenses.
**
****************************************************************************/
import QtQuick 1.1
import com.nokia.meego 1.0
import com.nokia.extras 1.0
import WazAppCore 1.0

PageStackWindow {
    id: appWindow

    // WazAppCore singleton for WhatsApp backend
    WazAppCore {
        id: wazappCore
        onInitializedChanged: {
            if (wazappCore.initialized) {
                console.log("WazAppCore ready, version:", wazappCore.version)
                // Auto-start session on init
                startSession()
            }
        }
        onQrCodeReceived: {
            qrImage.source = "data:image/png;base64," + base64Png
            qrCodeDialog.open()
        }
        onConnected: {
            qrCodeDialog.close()
            regLoading.state = "reg_e"
            // Switch to main chat view after connection
            appWindow.pageStack.push(mainPage)
        }
        onMessageReceived: {
            console.log("Message from", jid, ":", text)
            // Add to chat model
            chatModel.append({jid: jid, text: text, timestamp: timestamp, fromMe: false})
            // Show notification if not in foreground
            if (!mainPage.activeFocus) {
                showNotification("New message from " + jid)
            }
        }
        onError: {
            console.error("WazAppCore error:", error)
            showNotification("Error: " + error)
        }
        onSessionClosed: {
            console.log("Session closed")
            appWindow.pageStack.pop()
        }
    }

    // Session management
    property int currentSessionId: -1

    function startSession() {
        if (wazappCore.initialized) {
            currentSessionId = wazappCore.startSession(qrCallback, "WazApp N9")
            if (currentSessionId < 0) {
                showNotification("Failed to start session: " + currentSessionId)
            }
        }
    }

    function qrCallback(eventType, payload) {
        // Events are handled via signals above
        console.log("QR Callback:", eventType, payload)
    }

    function sendMessage(jid, text) {
        if (currentSessionId >= 0) {
            wazappCore.sendMessage(currentSessionId, jid, text)
        }
    }

    Component.onCompleted: {
        // Initialize WazAppCore (will trigger onInitializedChanged)
        if (!wazappCore.initialized) {
            // Already initialized in constructor
        }
        
        if(initType == 2)
        {
            editPage.phoneNumber=currPhoneNumber;
            editPage.pushName = currPushName;
        }
        else
        {
            for (var i = 0; i < countriesModel.count; i++)
            {
                if (actor.checkMccList(countriesModel.get(i).mcc))
                {
                    cc_selector.selectedIndex = i;
                    break;
                }
            }
        }
    }

    InfoBanner {
        id:osd_notify
        topMargin: 10
    }

    initialPage: initType == 2? editPage:regPage

    // QR Code Dialog
    Dialog {
        id: qrCodeDialog
        titleText: qsTr("Scan QR Code")
        standardButtons: StandardButton.Cancel
        onRejected: {
            wazappCore.stopSession(currentSessionId)
            currentSessionId = -1
        }
        Image {
            id: qrImage
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            width: 300
            height: 300
        }
    }

    // ... rest of the original main.qml content ...
    
    // Registration pages (kept for fallback)
    VoiceRegistration{
        id:voiceRegPage
        onSaveAccount: {
            regPage.allFail = true
             appWindow.pageStack.push(regVoiceLoading)
            regVoiceLoading.startTimer(10000)
             actor.voiceCodeRequest(cc_val,number_val);
        }
    }

    Registration {
        id:regPage
        allFail: false
        onSaveAccount: {
            appWindow.pageStack.push(regLoading)
            regLoading.startTimer(30000);
            voiceRegPage.cc = cc_val;
            voiceRegPage.number = number_val;
             actor.registerAccount(cc_val,number_val)
        }
    }

    EditPage{
        id:editPage
    }

    FailPage{
        id:failPage
    }

    CodeEntry{
        id:codeEntry
        onSaveAccount: {
            appWindow.pageStack.push(codeEntryLoading);
            codeEntryLoading.startTimer(10000)
            actor.regRequest(code)
        }
    }

    LoadingPage{
        id:codeEntryLoading
        state: "reg_a"
        buttonOneText: qsTr("Cancel")
        onButtonOneClicked: console.log("cancel clicked")
        states: [
            State {
                name: "reg_a"
                PropertyChanges {
                    target: codeEntryLoading
                    operation:qsTr("Verifying your account")
                }
            }
        ]
    }

    LoadingPage{
        id:regVoiceLoading;
        state: "reg_a"
        buttonOneText: qsTr("Enter code manually")
        onButtonOneClicked: console.log("manual code entry clicked")
        states: [
            State {
                name: "reg_a"
                PropertyChanges {
                    target: regVoiceLoading
                    operation:qsTr("Sending Voice Registration Request")
                }
            }
        ]
    }

    LoadingPage{
        id:regLoading;
        state: "reg_a"
        buttonOneText: qsTr("Enter code manually")
        buttonTwoText: qsTr("Use voice request")
        onButtonOneClicked: {
            console.log("manual code entry clicked")
            actor.stopCodeRequest();
            appWindow.pageStack.push(codeEntry)
        }
        onButtonTwoClicked: {
            console.log("voice entry clicked")
            actor.stopCodeRequest();
            regPage.allFail = true
            appWindow.pageStack.push(voiceRegPage);
        }
        states: [
            State {
                name: "reg_a"
                PropertyChanges {
                    target: regLoading
                    operation:qsTr("Sending Registration Request")
                }
            },
            State {
                name: "reg_b"
                PropertyChanges {
                    target: regLoading
                    operation: qsTr("Waiting for SMS")
                }
            },
            State {
                name: "reg_c"
                PropertyChanges {
                    target: regLoading
                    operation:qsTr("Got the SMS")
                }
            },
            State {
                name: "reg_d"
                PropertyChanges {
                    target: regLoading
                    operation:qsTr("Authenticating")
                }
            },
            State {
                name: "reg_e"
                PropertyChanges {
                    target: regLoading
                    operation:qsTr("Success")
                }
            }
        ]
    }

    MainPage {
        id: mainPage
        // Chat view using WazAppCore
        ListView {
            id: chatList
            anchors.fill: parent
            model: chatModel
            delegate: chatDelegate
        }
        ListModel {
            id: chatModel
        }
        Component {
            id: chatDelegate
            Item {
                width: parent.width
                height: 60
                Text {
                    text: model.text
                    anchors.fill: parent
                    anchors.margins: 10
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    ToolBarLayout {
        id: commonTools
        visible: false
        ToolIcon {
            platformIconId: "toolbar-back"
            onClicked: Qt.quit()
        }
    }

    ToolBarLayout {
        id: editTools
        visible: false
        Row {
            spacing: 5
            ToolButton {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTrId("Save")
                onClicked: editPage.saveAccount()
            }
            ToolButton {
                anchors.verticalCenter: parent.verticalCenter
                text: qsTrId("Cancel")
                onClicked: Qt.quit()
            }
        }
        ToolIcon {
            anchors.verticalCenter: parent.verticalCenter
            platformIconId: "toolbar-view-menu"
            anchors.right: (parent === undefined) ? undefined : parent.right
            onClicked: (myMenu.status == DialogStatus.Closed) ? myMenu.open() : myMenu.close()
        }
    }

    Menu {
        id: myMenu
        visualParent: pageStack
        MenuLayout {
            MenuItem { text: qsTr("Delete Account"); onClicked: delconfirm.open() }
        }
    }

    QueryDialog {
        id: delconfirm
        titleText: qsTr("Confirm Delete")
        message: qsTr("Delete account?")
        acceptButtonText: qsTr("Delete")
        rejectButtonText: qsTr("Cancel")
        onAccepted: actor.deleteAccount()
    }
}
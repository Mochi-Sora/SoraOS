import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: agentTab
    property bool interacting: chatInput.activeFocus || fileDialog.visible
    property var accent: "#7aa2f7"
    property var purple: "#bb9af7"
    property var textColor: "#e6edf3"
    property var muted: "#8b949e"
    property var cardColor: "#131a26"
    property var borderColor: "#2a3347"

    function sessionIndex() {
        const sessions = agentClient.sessions || []
        for (let i = 0; i < sessions.length; ++i) {
            if (sessions[i].id === agentClient.currentSessionId) {
                return i
            }
        }
        return -1
    }

    function connectionColor(state) {
        switch (state) {
        case "connected": return "#9ece6a"
        case "connecting":
        case "reconnecting": return "#e0af68"
        case "unauthorized":
        case "error": return "#f7768e"
        default: return "#6b7280"
        }
    }

    function formatSize(bytes) {
        if (!bytes || bytes <= 0) return ""
        if (bytes < 1024) return bytes + " B"
        if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(0) + " KB"
        return (bytes / (1024 * 1024)).toFixed(1) + " MB"
    }

    function attachmentKindIcon(kind) {
        if (kind === "image") return "image-x-generic"
        if (kind === "audio") return "audio-x-generic"
        if (kind === "video") return "video-x-generic"
        return "text-x-generic"
    }

    Connections {
        target: agentClient
        function onMessagesChanged() {
            Qt.callLater(function() {
                if (messagesList.count > 0) {
                    messagesList.positionViewAtEnd()
                }
            })
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Connection row
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Rectangle {
                width: 9; height: 9; radius: 5
                color: agentTab.connectionColor(agentClient.connectionState)
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: agentClient.statusDetail.length > 0
                    ? agentClient.statusDetail
                    : (agentClient.activeProfileName + " · " + agentClient.connectionState)
                color: agentClient.connectionState === "error" || agentClient.connectionState === "unauthorized"
                    ? "#f7768e" : agentTab.muted
                font.pixelSize: 11
            }
            ToolButton {
                implicitWidth: 28; implicitHeight: 28
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/view-refresh"
                    sourceSize.width: 15; sourceSize.height: 15
                }
                onClicked: agentClient.reconnect()
            }
        }

        // Pairing banner
        Rectangle {
            Layout.fillWidth: true
            visible: agentClient.pairingCode.length > 0
            height: pairingColumn.implicitHeight + 16
            radius: 10
            color: "#241d2e"
            border.width: 1
            border.color: agentTab.purple
            ColumnLayout {
                id: pairingColumn
                anchors.fill: parent
                anchors.margins: 10
                spacing: 4
                Text {
                    text: "Approve this device on the SoraAgent host"
                    color: agentTab.textColor
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                    text: agentClient.pairingCommand
                    color: agentTab.purple
                    font.pixelSize: 11
                    font.family: "monospace"
                }
                IslandButton {
                    text: "Copy command"
                    onClicked: agentClient.copyText(agentClient.pairingCommand)
                }
            }
        }

        // Sessions row
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            IslandComboBox {
                id: sessionsCombo
                Layout.fillWidth: true
                Layout.preferredHeight: 30
                model: agentClient.sessions
                textRole: "title"
                displayText: agentClient.currentSessionId.length === 0
                    ? "New conversation"
                    : (currentIndex >= 0 && currentText.length > 0 ? currentText : "Conversation")
                currentIndex: agentTab.sessionIndex()
                enabled: agentClient.connectionState === "connected" && agentClient.sessions.length > 0
                onActivated: function(index) {
                    if (index >= 0 && index < agentClient.sessions.length) {
                        agentClient.openSession(agentClient.sessions[index].id)
                    }
                }
            }
            IslandButton {
                text: "New chat"
                enabled: agentClient.connectionState === "connected"
                onClicked: agentClient.newSession()
            }
        }

        // Messages
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            Text {
                anchors.centerIn: parent
                visible: agentClient.messages.length === 0
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: agentTab.muted
                font.pixelSize: 12
                text: agentClient.connectionState === "connected"
                    ? "Ask SoraAgent anything. Your conversation stays in its SoraAgent session."
                    : "Connect to SoraAgent to chat. The island uses SoraDesk's saved connection profile."
            }

            ListView {
                id: messagesList
                anchors.fill: parent
                clip: true
                spacing: 7
                model: agentClient.messages
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                delegate: Item {
                    id: messageRow
                    width: messagesList.width - 4
                    height: bubble.height

                    Rectangle {
                        id: bubble
                        width: Math.min(messageRow.width * 0.84, messageColumn.implicitWidth + 24)
                        height: messageColumn.implicitHeight + 18
                        radius: 12
                        color: modelData.role === "user" ? "#22304a" : agentTab.cardColor
                        border.width: 1
                        border.color: modelData.role === "user" ? "#395889" : agentTab.borderColor
                        anchors.right: modelData.role === "user" ? parent.right : undefined
                        anchors.left: modelData.role === "user" ? undefined : parent.left
                        x: modelData.role === "user" ? messageRow.width - width : 0

                        ColumnLayout {
                            id: messageColumn
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 5

                            // Reasoning (compact)
                            Text {
                                Layout.fillWidth: true
                                visible: modelData.reasoning !== undefined
                                    && modelData.reasoning.length > 0
                                    && modelData.reasoning[0].text.length > 0
                                text: modelData.reasoning !== undefined && modelData.reasoning.length > 0
                                    ? modelData.reasoning.map(function(r) { return r.text }).join(" ")
                                    : ""
                                color: agentTab.muted
                                font.pixelSize: 10
                                font.italic: true
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }

                            // Message body
                            Text {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                width: Math.min(messageRow.width * 0.76, implicitWidth)
                                text: (modelData.text || "") + (modelData.streaming ? " ▍" : "")
                                textFormat: Text.MarkdownText
                                color: agentTab.textColor
                                font.pixelSize: 12
                                lineHeight: 1.2
                                wrapMode: Text.Wrap
                                linkColor: agentTab.accent
                            }

                            // Attachments
                            Repeater {
                                model: modelData.attachments || []
                                delegate: ColumnLayout {
                                    property string preview: agentClient.attachmentPreview(modelData.attachment_id)
                                    Layout.fillWidth: true
                                    spacing: 2
                                    Image {
                                        visible: preview.length > 0
                                        source: preview
                                        sourceSize.width: 180
                                        sourceSize.height: 130
                                        Layout.maximumWidth: 180
                                        Layout.maximumHeight: 130
                                        fillMode: Image.PreserveAspectFit
                                        cache: true
                                    }
                                    Rectangle {
                                        visible: preview.length === 0
                                        Layout.preferredWidth: attachChip.implicitWidth + 30
                                        Layout.preferredHeight: 24
                                        radius: 6
                                        color: "#1b2230"
                                        border.width: 1
                                        border.color: agentTab.borderColor
                                        RowLayout {
                                            id: attachChip
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Image {
                                                source: "image://themeicon/" + agentTab.attachmentKindIcon(modelData.kind)
                                                sourceSize.width: 13; sourceSize.height: 13
                                            }
                                            Text {
                                                text: modelData.name + (modelData.size ? " · " + agentTab.formatSize(modelData.size) : "")
                                                color: agentTab.textColor
                                                font.pixelSize: 10
                                            }
                                        }
                                    }
                                }
                            }

                            // Tool chips
                            Repeater {
                                model: modelData.tools || []
                                delegate: RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 5
                                    Image {
                                        source: "image://themeicon/applications-system"
                                        sourceSize.width: 11; sourceSize.height: 11
                                        opacity: 0.8
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: modelData.name + (modelData.summary ? " · " + modelData.summary : "")
                                        color: agentTab.muted
                                        font.pixelSize: 9
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Approvals
        Repeater {
            model: agentClient.approvals
            delegate: Rectangle {
                Layout.fillWidth: true
                height: approvalColumn.implicitHeight + 16
                radius: 10
                color: "#2a2214"
                border.width: 1
                border.color: "#e0af68"
                ColumnLayout {
                    id: approvalColumn
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 4
                    Text {
                        text: (modelData.tool || "Tool") + " wants approval"
                        color: agentTab.textColor
                        font.pixelSize: 12
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: modelData.summary || ""
                        color: agentTab.muted
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: (modelData.argsPreview || "").length > 0
                        text: modelData.argsPreview || ""
                        color: "#c0caf5"
                        font.pixelSize: 10
                        font.family: "monospace"
                        elide: Text.ElideRight
                        maximumLineCount: 2
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: 8
                        IslandButton {
                            text: "Deny"
                            onClicked: agentClient.deny(modelData.approvalId)
                        }
                        IslandButton {
                            text: "Approve"
                            highlighted: true
                            onClicked: agentClient.approve(modelData.approvalId)
                        }
                    }
                }
            }
        }

        // Busy / progress / errors
        RowLayout {
            Layout.fillWidth: true
            visible: agentClient.busy || agentClient.uploading || agentClient.chatError.length > 0
            spacing: 8
            BusyIndicator {
                visible: agentClient.busy || agentClient.uploading
                running: visible
                implicitWidth: 18; implicitHeight: 18
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: agentClient.chatError.length > 0
                    ? agentClient.chatError
                    : (agentClient.uploading
                        ? "Uploading attachment…"
                        : (agentClient.progressText.length > 0 ? agentClient.progressText : "SoraAgent is thinking…"))
                color: agentClient.chatError.length > 0 ? "#f7768e" : agentTab.muted
                font.pixelSize: 11
            }
            IslandButton {
                visible: agentClient.busy
                text: "Stop"
                onClicked: agentClient.interrupt()
            }
        }

        // Pending attachments
        Flow {
            Layout.fillWidth: true
            visible: agentClient.pendingAttachments.length > 0
            spacing: 6
            Repeater {
                model: agentClient.pendingAttachments
                delegate: Rectangle {
                    height: 24
                    radius: 12
                    color: "#1b2230"
                    border.width: 1
                    border.color: agentTab.accent
                    RowLayout {
                        anchors.centerIn: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 6
                        spacing: 5
                        Text {
                            text: modelData.name
                            color: agentTab.textColor
                            font.pixelSize: 10
                        }
                        ToolButton {
                            implicitWidth: 16; implicitHeight: 16
                            contentItem: Image {
                                anchors.centerIn: parent
                                source: "image://themeicon/window-close"
                                sourceSize.width: 10; sourceSize.height: 10
                            }
                            onClicked: agentClient.removePendingAttachment(index)
                        }
                    }
                }
            }
        }

        // Composer
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ToolButton {
                implicitWidth: 34; implicitHeight: 34
                enabled: !agentClient.uploading
                background: Rectangle {
                    radius: 8
                    color: parent.hovered ? "#1b2230" : "transparent"
                }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/mail-attachment"
                    sourceSize.width: 18; sourceSize.height: 18
                }
                onClicked: fileDialog.open()
            }
            TextField {
                id: chatInput
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                placeholderText: agentClient.connectionState === "connected"
                    ? "Message SoraAgent…"
                    : "Connect to SoraAgent to chat"
                color: agentTab.textColor
                placeholderTextColor: agentTab.muted
                background: Rectangle {
                    radius: 8
                    color: "#111827"
                    border.width: 1
                    border.color: chatInput.activeFocus ? agentTab.accent : agentTab.borderColor
                }
                onAccepted: {
                    if (sendButton.enabled) {
                        agentClient.sendMessage(text)
                        text = ""
                    }
                }
            }
            IslandButton {
                id: sendButton
                text: "Send"
                primary: true
                enabled: agentClient.connectionState === "connected"
                    && !agentClient.busy && !agentClient.uploading
                    && (chatInput.text.trim().length > 0 || agentClient.pendingAttachments.length > 0)
                onClicked: {
                    agentClient.sendMessage(chatInput.text)
                    chatInput.text = ""
                }
            }
        }
    }

    FileDialog {
        id: fileDialog
        title: "Attach a file"
        onAccepted: agentClient.attachFile(selectedFile.toString())
    }
}

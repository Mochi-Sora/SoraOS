import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: settingsPanel
    signal closeRequested()

    radius: 14
    color: "#0f1520"
    border.width: 1
    border.color: "#2a3347"

    property var accent: "#7aa2f7"
    property var purple: "#bb9af7"
    property var textColor: "#e6edf3"
    property var muted: "#8b949e"
    property var cardColor: "#131a26"
    property var borderColor: "#2a3347"

    function profileIndex() {
        const profiles = agentClient.profiles || []
        for (let i = 0; i < profiles.length; ++i) {
            if (profiles[i].id === agentClient.activeProfileId) return i
        }
        return -1
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Island settings"
                color: settingsPanel.textColor
                font.pixelSize: 16
                font.bold: true
            }
            Item { Layout.fillWidth: true }
            IslandButton {
                text: "Close"
                onClicked: settingsPanel.closeRequested()
            }
        }

        ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: availableWidth
            ScrollBar.vertical.policy: ScrollBar.AsNeeded

            ColumnLayout {
                width: parent.availableWidth
                spacing: 10

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: appearanceColumn.implicitHeight + 22
                    radius: 12
                    color: settingsPanel.cardColor
                    border.width: 1
                    border.color: settingsPanel.borderColor
                    ColumnLayout {
                        id: appearanceColumn
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        Text {
                            text: "Behavior"
                            color: settingsPanel.textColor
                            font.pixelSize: 12
                            font.bold: true
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "Hide the island when idle"
                                    color: settingsPanel.textColor
                                    font.pixelSize: 11
                                }
                                Text {
                                    text: "Collapse to a thin hot area at the top edge after a few seconds without interaction."
                                    color: settingsPanel.muted
                                    font.pixelSize: 9
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                            }
                            Switch {
                                checked: appSettings.autoHide
                                onToggled: if (checked !== appSettings.autoHide) appSettings.autoHide = checked
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "Connect to SoraAgent on boot"
                                    color: settingsPanel.textColor
                                    font.pixelSize: 11
                                }
                                Text {
                                    text: "Restores the selected SoraDesk profile (local, SSH, or IP) automatically when the island starts."
                                    color: settingsPanel.muted
                                    font.pixelSize: 9
                                    wrapMode: Text.Wrap
                                    Layout.fillWidth: true
                                }
                            }
                            Switch {
                                checked: appSettings.autoConnect
                                onToggled: if (checked !== appSettings.autoConnect) appSettings.autoConnect = checked
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: agentColumn.implicitHeight + 22
                    radius: 12
                    color: settingsPanel.cardColor
                    border.width: 1
                    border.color: settingsPanel.borderColor
                    ColumnLayout {
                        id: agentColumn
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        Text {
                            text: "SoraAgent"
                            color: settingsPanel.textColor
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: "Connection profiles, device tokens, and SSH keys are shared with SoraDesk. Select the profile to use and reopen the switch in the SoraAgent tab."
                            color: settingsPanel.muted
                            font.pixelSize: 10
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            IslandComboBox {
                                id: profileCombo
                                Layout.fillWidth: true
                                model: agentClient.profiles
                                textRole: "name"
                                currentIndex: settingsPanel.profileIndex()
                                onActivated: function(index) {
                                    if (index >= 0 && index < agentClient.profiles.length) {
                                        agentClient.selectProfile(agentClient.profiles[index].id)
                                    }
                                }
                            }
                            IslandButton {
                                text: "Reconnect"
                                onClicked: agentClient.reconnect()
                            }
                        }
                        Text {
                            text: "Mode: " + agentClient.activeProfileMode + " · Status: " + agentClient.connectionState
                            color: settingsPanel.muted
                            font.pixelSize: 10
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: calendarColumn.implicitHeight + 22
                    radius: 12
                    color: settingsPanel.cardColor
                    border.width: 1
                    border.color: settingsPanel.borderColor
                    ColumnLayout {
                        id: calendarColumn
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        Text {
                            text: "Thunderbird calendar"
                            color: settingsPanel.textColor
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: appSettings.calendarConsent === 1
                                ? "Read-only access is granted. The island refreshes local Thunderbird calendars automatically on every boot."
                                : "Read-only access is off. The island can request access to local Thunderbird calendars."
                            color: settingsPanel.muted
                            font.pixelSize: 10
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                Layout.fillWidth: true
                                text: calendarControl.profile.length > 0
                                    ? "Profile: " + calendarControl.profile
                                    : (calendarControl.error.length > 0 ? calendarControl.error : "No Thunderbird profile found yet")
                                color: settingsPanel.muted
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                            IslandButton {
                                text: appSettings.calendarConsent === 1 ? "Revoke access" : "Allow access"
                                onClicked: {
                                    if (appSettings.calendarConsent === 1) {
                                        calendarControl.denyConsent()
                                    } else {
                                        calendarControl.grantConsent()
                                    }
                                }
                            }
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "Clipboard history is kept only in memory by the island and is cleared on reboot or shutdown. The firewall panel is status-only; firewalld is disabled by default."
                    color: settingsPanel.muted
                    font.pixelSize: 9
                }
            }
        }
    }
}

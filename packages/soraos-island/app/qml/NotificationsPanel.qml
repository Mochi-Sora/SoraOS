import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: notificationsPanel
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

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Notifications"
                color: notificationsPanel.textColor
                font.pixelSize: 16
                font.bold: true
            }
            Item { Layout.fillWidth: true }
            IslandButton {
                text: "Clear all"
                visible: notificationCenter.count > 0
                onClicked: notificationCenter.clearAll()
            }
            IslandButton {
                text: "Close"
                onClicked: notificationsPanel.closeRequested()
            }
        }

        Text {
            Layout.fillWidth: true
            visible: notificationCenter.count === 0
            horizontalAlignment: Text.AlignHCenter
            text: "No notifications"
            color: notificationsPanel.muted
            font.pixelSize: 12
        }

        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: notificationCenter.notifications
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            delegate: Rectangle {
                property var notificationId: modelData.id
                width: ListView.view.width
                height: notificationColumn.implicitHeight + 20
                radius: 12
                color: notificationsPanel.cardColor
                border.width: 1
                border.color: modelData.urgency === 2 ? "#f7768e" : notificationsPanel.borderColor

                ColumnLayout {
                    id: notificationColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: (modelData.appName || "Notification") + " · " + Qt.formatTime(new Date(modelData.time), "HH:mm")
                            color: notificationsPanel.muted
                            font.pixelSize: 10
                        }
                        ToolButton {
                            id: dismissButton
                            implicitWidth: 20; implicitHeight: 20
                            background: Rectangle {
                                radius: 6
                                color: dismissButton.hovered ? "#1b2230" : "transparent"
                            }
                            contentItem: Image {
                                anchors.centerIn: parent
                                source: "image://themeicon/window-close"
                                sourceSize.width: 11; sourceSize.height: 11
                            }
                            onClicked: notificationCenter.dismiss(modelData.id)
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: (modelData.summary || "").length > 0
                        text: modelData.summary || ""
                        color: notificationsPanel.textColor
                        font.pixelSize: 12
                        font.bold: true
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: (modelData.body || "").length > 0
                        text: modelData.body || ""
                        color: notificationsPanel.muted
                        font.pixelSize: 11
                        wrapMode: Text.Wrap
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        visible: (modelData.actions || []).length > 0
                        spacing: 6
                        Repeater {
                            model: modelData.actions || []
                            delegate: IslandButton {
                                text: modelData.label
                                highlighted: index === 0
                                onClicked: notificationCenter.invokeAction(notificationId, modelData.key)
                            }
                        }
                    }
                }
            }
        }
    }
}

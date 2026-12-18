import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window

Window {
    id: root
    visible: false
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    title: "SoraOS Dynamic Island"

    readonly property int collapsedWidth: 220
    readonly property int collapsedHeight: 38
    readonly property int expandedWidth: 720
    readonly property int expandedHeight: 590

    property bool expanded: false
    property bool pinned: false
    property string activeTab: "media"
    property bool showSettings: false
    property bool showNotifications: false
    property bool pointerInside: false
    property bool hiddenByAutoHide: false
    property bool toastVisible: false
    property string toastApp: ""
    property string toastSummary: ""
    property string toastBody: ""
    property date now: new Date()
    property bool tabInteracting: (activeTab === "agent" && agentTab.interacting) || (activeTab === "controls" && controlsTab.interacting)

    readonly property bool keepOpen: showSettings || showNotifications || tabInteracting

    width: expanded ? expandedWidth : collapsedWidth
    height: expanded ? expandedHeight : (hiddenByAutoHide ? 12 : collapsedHeight)
    opacity: hiddenByAutoHide ? 0.0 : 1.0

    Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Behavior on opacity { NumberAnimation { duration: 180 } }

    readonly property string accent: "#7aa2f7"
    readonly property string purple: "#bb9af7"
    readonly property string text: "#e6edf3"
    readonly property string muted: "#8b949e"
    readonly property string card: "#131a26"
    readonly property string border: "#2a3347"

    function connectionColor(state) {
        switch (state) {
        case "connected": return "#9ece6a"
        case "connecting":
        case "reconnecting": return "#e0af68"
        case "unauthorized": return "#f7768e"
        case "error": return "#f7768e"
        default: return "#6b7280"
        }
    }

    function collapse() {
        if (root.pinned) {
            return;
        }
        root.expanded = false
        root.showSettings = false
        root.showNotifications = false
    }

    Timer { id: clockTimer; interval: 500; running: true; repeat: true; onTriggered: root.now = new Date() }
    Timer {
        id: expandTimer
        interval: 160
        repeat: false
        onTriggered: if (root.pointerInside || root.pinned) { root.hiddenByAutoHide = false; root.expanded = true }
    }
    Timer {
        id: collapseTimer
        interval: 950
        repeat: false
        onTriggered: if (!root.pointerInside && !root.keepOpen) root.collapse()
    }
    Timer {
        id: autoHideTimer
        interval: 6500
        repeat: false
        onTriggered: if (appSettings.autoHide && !root.expanded && !root.pointerInside && !root.toastVisible && !root.pinned) root.hiddenByAutoHide = true
    }
    Timer {
        id: toastTimer
        interval: 4800
        repeat: false
        onTriggered: root.toastVisible = false
    }

    Connections {
        target: notificationCenter
        function onNotificationAdded(notification) {
            root.toastApp = notification.appName || "Notification"
            root.toastSummary = notification.summary || ""
            root.toastBody = notification.body || ""
            root.toastVisible = true
            root.hiddenByAutoHide = false
            toastTimer.restart()
        }
    }
    onKeepOpenChanged: {
        if (!keepOpen && !root.pointerInside && root.expanded) {
            collapseTimer.restart()
        }
    }

    Connections {
        target: appSettings
        function onAutoHideChanged() {
            if (!appSettings.autoHide) {
                root.hiddenByAutoHide = false
            } else if (!root.expanded) {
                autoHideTimer.restart()
            }
        }
    }

    Rectangle {
        id: content
        anchors.fill: parent
        color: "transparent"

        HoverHandler {
            id: rootHover
            onHoveredChanged: {
                root.pointerInside = hovered
                if (hovered) {
                    root.hiddenByAutoHide = false
                    collapseTimer.stop()
                    if (!root.expanded) {
                        expandTimer.restart()
                    }
                } else {
                    expandTimer.stop()
                    if (root.expanded) {
                        collapseTimer.restart()
                    } else if (appSettings.autoHide) {
                        autoHideTimer.restart()
                    }
                }
            }
        }

        IslandPanel {
            id: panel
            anchors.fill: parent
            expanded: root.expanded
        }

        // --- Collapsed pill -------------------------------------------------
        Item {
            id: collapsedContent
            anchors.fill: parent
            visible: !root.expanded
            opacity: root.hiddenByAutoHide ? 0 : 1

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.expanded) {
                        root.expanded = false
                        root.pinned = false
                    } else {
                        root.expanded = true
                        root.pinned = true
                    }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 13
                anchors.rightMargin: 12
                spacing: 8

                Rectangle {
                    width: 9
                    height: 9
                    radius: 5
                    color: root.connectionColor(agentClient.connectionState)
                    Layout.alignment: Qt.AlignVCenter
                }

                Text {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    color: root.text
                    font.pixelSize: 12
                    text: {
                        if (root.toastVisible) {
                            return (root.toastApp ? root.toastApp + " · " : "") + root.toastSummary
                        }
                        if (mediaControl.hasMedia) {
                            return mediaControl.title.length > 0 ? mediaControl.title : mediaControl.playerName
                        }
                        if (agentClient.connectionState === "connected") {
                            return "SoraAgent connected"
                        }
                        if (agentClient.connectionState === "connecting" || agentClient.connectionState === "reconnecting") {
                            return "SoraAgent connecting…"
                        }
                        return "SoraOS"
                    }
                }

                Rectangle {
                    visible: notificationCenter.count > 0
                    width: 20
                    height: 20
                    radius: 10
                    color: "#24314a"
                    Layout.alignment: Qt.AlignVCenter
                    Text {
                        anchors.centerIn: parent
                        text: notificationCenter.count > 9 ? "9+" : String(notificationCenter.count)
                        color: root.accent
                        font.pixelSize: 10
                        font.bold: true
                    }
                }

                Image {
                    visible: mediaControl.hasMedia
                    source: mediaControl.playing ? "image://themeicon/media-playback-pause" : "image://themeicon/media-playback-start"
                    sourceSize.width: 14
                    sourceSize.height: 14
                    Layout.alignment: Qt.AlignVCenter
                    opacity: 0.9
                }
            }
        }

        // --- Expanded panel -------------------------------------------------
        Item {
            id: expandedContent
            anchors.fill: parent
            visible: root.expanded
            opacity: root.expanded ? 1 : 0

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                // Header: brand, clock, bell, settings
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Text {
                        text: "S"
                        color: root.purple
                        font.pixelSize: 24
                        font.bold: true
                    }
                    Text {
                        text: "SoraOS"
                        color: root.text
                        font.pixelSize: 15
                        font.bold: true
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Item { Layout.fillWidth: true }

                    ColumnLayout {
                        spacing: 0
                        Layout.alignment: Qt.AlignVCenter
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: Qt.formatTime(root.now, "HH:mm:ss")
                            color: root.text
                            font.pixelSize: 17
                            font.bold: true
                        }
                        Text {
                            Layout.alignment: Qt.AlignRight
                            text: Qt.formatDate(root.now, "ddd, MMM d yyyy")
                            color: root.muted
                            font.pixelSize: 10
                        }
                    }

                    ToolButton {
                        id: bellButton
                        implicitWidth: 32
                        implicitHeight: 32
                        background: Rectangle {
                            radius: 8
                            color: root.showNotifications ? "#24314a" : (bellButton.hovered ? "#1b2230" : "transparent")
                            border.width: root.showNotifications ? 1 : 0
                            border.color: root.accent
                        }
                        contentItem: Item {
                            Image {
                                anchors.centerIn: parent
                                source: "image://themeicon/preferences-system-notifications"
                                sourceSize.width: 17
                                sourceSize.height: 17
                            }
                            Rectangle {
                                visible: notificationCenter.count > 0
                                width: 14
                                height: 14
                                radius: 7
                                color: "#f7768e"
                                anchors.right: parent.right
                                anchors.top: parent.top
                                Text {
                                    anchors.centerIn: parent
                                    text: notificationCenter.count > 9 ? "9+" : String(notificationCenter.count)
                                    color: "#0d1117"
                                    font.pixelSize: 8
                                    font.bold: true
                                }
                            }
                        }
                        onClicked: {
                            root.showNotifications = !root.showNotifications
                            root.showSettings = false
                        }
                    }

                    ToolButton {
                        id: settingsButton
                        implicitWidth: 32
                        implicitHeight: 32
                        background: Rectangle {
                            radius: 8
                            color: root.showSettings ? "#24314a" : (settingsButton.hovered ? "#1b2230" : "transparent")
                            border.width: root.showSettings ? 1 : 0
                            border.color: root.accent
                        }
                        contentItem: Image {
                            anchors.centerIn: parent
                            source: "image://themeicon/settings-configure"
                            sourceSize.width: 17
                            sourceSize.height: 17
                        }
                        onClicked: {
                            root.showSettings = !root.showSettings
                            root.showNotifications = false
                        }
                    }
                }

                // Tabs
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [
                            { id: "media", label: "Now Playing", icon: "multimedia-player" },
                            { id: "calendar", label: "Calendar", icon: "view-calendar" },
                            { id: "agent", label: "SoraAgent", icon: "dialog-chat" },
                            { id: "controls", label: "Controls", icon: "preferences-system" }
                        ]
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 32
                            radius: 10
                            color: root.activeTab === modelData.id ? "#24314a" : (tabHover.hovered ? "#161e2c" : "transparent")
                            border.width: root.activeTab === modelData.id ? 1 : 0
                            border.color: root.activeTab === modelData.id ? root.accent : root.border
                            HoverHandler { id: tabHover }
                            RowLayout {
                                anchors.centerIn: parent
                                spacing: 6
                                Image {
                                    source: "image://themeicon/" + modelData.icon
                                    sourceSize.width: 15
                                    sourceSize.height: 15
                                }
                                Text {
                                    text: modelData.label
                                    color: root.activeTab === modelData.id ? root.text : root.muted
                                    font.pixelSize: 12
                                    font.bold: root.activeTab === modelData.id
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.activeTab = modelData.id
                                    root.showNotifications = false
                                    if (modelData.id === "controls") {
                                        systemControl.refreshAll()
                                        systemControl.refreshBrightness()
                                    } else if (modelData.id === "calendar") {
                                        calendarControl.refresh()
                                    } else if (modelData.id === "media") {
                                        mediaControl.refresh()
                                    }
                                }
                            }
                        }
                    }
                }

                // Tab content
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    MediaTab {
                        id: mediaTab
                        anchors.fill: parent
                        visible: root.expanded && root.activeTab === "media" && !root.showSettings && !root.showNotifications
                    }
                    CalendarTab {
                        id: calendarTab
                        anchors.fill: parent
                        visible: root.expanded && root.activeTab === "calendar" && !root.showSettings && !root.showNotifications
                    }
                    AgentTab {
                        id: agentTab
                        anchors.fill: parent
                        visible: root.expanded && root.activeTab === "agent" && !root.showSettings && !root.showNotifications
                    }
                    ControlsTab {
                        id: controlsTab
                        anchors.fill: parent
                        visible: root.expanded && root.activeTab === "controls" && !root.showSettings && !root.showNotifications
                    }

                    SettingsPanel {
                        anchors.fill: parent
                        visible: root.showSettings
                    }
                    NotificationsPanel {
                        anchors.fill: parent
                        visible: root.showNotifications
                    }

                    // Notification toast inside the expanded island
                    Rectangle {
                        visible: root.toastVisible
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 46
                        radius: 12
                        color: "#1b2230"
                        border.width: 1
                        border.color: root.accent
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 8
                            Image {
                                source: "image://themeicon/preferences-system-notifications"
                                sourceSize.width: 16
                                sourceSize.height: 16
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: (root.toastApp ? root.toastApp + " · " : "") + root.toastSummary
                                    color: root.text
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: root.toastBody.length > 0
                                    elide: Text.ElideRight
                                    text: root.toastBody
                                    color: root.muted
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    onActiveTabChanged: {
        if (activeTab === "controls") {
            systemControl.refreshAll()
            systemControl.refreshBrightness()
        }
    }
}

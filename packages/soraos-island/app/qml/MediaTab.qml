import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: mediaTab
    property bool interacting: false
    property var accent: "#7aa2f7"
    property var purple: "#bb9af7"
    property var textColor: "#e6edf3"
    property var muted: "#8b949e"
    property var cardColor: "#131a26"
    property var borderColor: "#2a3347"

    function formatTime(ms) {
        if (!ms || ms <= 0) return "0:00"
        const total = Math.floor(ms / 1000)
        const minutes = Math.floor(total / 60)
        const seconds = total % 60
        return minutes + ":" + (seconds < 10 ? "0" : "") + seconds
    }

    function playerIcon(status) {
        return status === "Playing" ? "media-playback-pause" : "media-playback-start"
    }

    Component.onCompleted: mediaControl.refresh()
    onVisibleChanged: if (visible) mediaControl.refresh()

    // --- Empty state --------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        visible: !mediaControl.hasMedia
        spacing: 10
        Item { Layout.fillHeight: true }
        Image {
            Layout.alignment: Qt.AlignHCenter
            source: "image://themeicon/multimedia-player"
            sourceSize.width: 44
            sourceSize.height: 44
            opacity: 0.7
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: "Nothing playing right now"
            color: mediaTab.textColor
            font.pixelSize: 15
            font.bold: true
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: "Music and video from any MPRIS-capable player will appear here."
            color: mediaTab.muted
            font.pixelSize: 11
        }
        Item { Layout.fillHeight: true }
    }

    // --- Now Playing --------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        visible: mediaControl.hasMedia
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            Rectangle {
                Layout.preferredWidth: 108
                Layout.preferredHeight: 108
                radius: 16
                color: "#1b2230"
                border.width: 1
                border.color: mediaTab.borderColor
                clip: true
                Image {
                    id: artwork
                    anchors.fill: parent
                    anchors.margins: 2
                    fillMode: Image.PreserveAspectCrop
                    source: mediaControl.artUrl
                    visible: status === Image.Ready && mediaControl.artUrl.length > 0
                }
                Image {
                    anchors.centerIn: parent
                    visible: !artwork.visible
                    source: "image://themeicon/audio-x-generic"
                    sourceSize.width: 46
                    sourceSize.height: 46
                    opacity: 0.65
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    Layout.fillWidth: true
                    text: mediaControl.title.length > 0 ? mediaControl.title : "Unknown title"
                    color: mediaTab.textColor
                    font.pixelSize: 20
                    font.bold: true
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    visible: mediaControl.artist.length > 0
                    text: mediaControl.artist
                    color: mediaTab.purple
                    font.pixelSize: 14
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    visible: mediaControl.album.length > 0
                    text: mediaControl.album
                    color: mediaTab.muted
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Text {
                    text: mediaControl.playerName + (mediaControl.playing ? " · Playing" : " · Paused")
                    color: mediaTab.muted
                    font.pixelSize: 10
                }
            }
        }

        // Progress
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            visible: mediaControl.lengthMs > 0
            Slider {
                id: seekSlider
                Layout.fillWidth: true
                property real dragValue: 0
                from: 0
                to: Math.max(1, mediaControl.lengthMs)
                value: pressed ? dragValue : mediaControl.positionMs
                enabled: mediaControl.canSeek
                onMoved: dragValue = value
                onPressedChanged: {
                    if (pressed) {
                        dragValue = value
                    } else if (mediaControl.canSeek) {
                        mediaControl.seek(Math.round(dragValue))
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: mediaTab.formatTime(seekSlider.pressed ? seekSlider.dragValue : mediaControl.positionMs)
                    color: mediaTab.muted
                    font.pixelSize: 10
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: mediaTab.formatTime(mediaControl.lengthMs)
                    color: mediaTab.muted
                    font.pixelSize: 10
                }
            }
        }

        // Transport controls
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 20
            ToolButton {
                implicitWidth: 42
                implicitHeight: 42
                enabled: mediaControl.canGoPrevious
                background: Rectangle { radius: 21; color: parent.hovered ? "#1b2230" : "transparent" }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/media-skip-backward"
                    sourceSize.width: 22
                    sourceSize.height: 22
                    opacity: mediaControl.canGoPrevious ? 1 : 0.35
                }
                onClicked: mediaControl.previous()
            }
            ToolButton {
                implicitWidth: 58
                implicitHeight: 58
                background: Rectangle {
                    radius: 29
                    color: parent.hovered ? "#8fb3ff" : "#7aa2f7"
                }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/" + (mediaControl.playing ? "media-playback-pause" : "media-playback-start")
                    sourceSize.width: 26
                    sourceSize.height: 26
                }
                onClicked: mediaControl.playPause()
            }
            ToolButton {
                implicitWidth: 42
                implicitHeight: 42
                enabled: mediaControl.canGoNext
                background: Rectangle { radius: 21; color: parent.hovered ? "#1b2230" : "transparent" }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/media-skip-forward"
                    sourceSize.width: 22
                    sourceSize.height: 22
                    opacity: mediaControl.canGoNext ? 1 : 0.35
                }
                onClicked: mediaControl.next()
            }
        }

        // Player switcher
        RowLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            spacing: 8
            visible: mediaControl.players.length > 1
            Text {
                text: "Players:"
                color: mediaTab.muted
                font.pixelSize: 11
            }
            Repeater {
                model: mediaControl.players
                delegate: Rectangle {
                    height: 26
                    radius: 13
                    color: modelData.active ? "#24314a" : (playerHover.hovered ? "#1b2230" : "#0f1622")
                    border.width: 1
                    border.color: modelData.active ? mediaTab.accent : mediaTab.borderColor
                    HoverHandler { id: playerHover }
                    Text {
                        anchors.centerIn: parent
                        leftPadding: 10
                        rightPadding: 10
                        text: modelData.name
                        color: modelData.active ? mediaTab.textColor : mediaTab.muted
                        font.pixelSize: 11
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mediaControl.selectPlayer(index)
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }
    }
}

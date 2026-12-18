import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: controlsTab
    property bool interacting: wifiPasswordField.activeFocus
    property var accent: "#7aa2f7"
    property var purple: "#bb9af7"
    property var textColor: "#e6edf3"
    property var muted: "#8b949e"
    property var cardColor: "#0f1520"
    property var borderColor: "#2a3347"

    property string connectSsid: ""
    property bool showClipboardHistory: false

    function paperPowerLabel(profile) {
        if (profile === "power-saver") return "Power saver"
        if (profile === "performance") return "Performance"
        return "Balanced"
    }

    onVisibleChanged: {
        if (visible) {
            Qt.callLater(function() {
                systemControl.refreshAll()
                systemControl.refreshBrightness()
            })
        }
    }

    ScrollView {
        id: scrollView
        anchors.fill: parent
        clip: true
        contentWidth: availableWidth
        ScrollBar.vertical.policy: ScrollBar.AsNeeded

        ColumnLayout {
            width: scrollView.availableWidth
            spacing: 10

            // --- Wi-Fi / Network ------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: networkColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: networkColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Image {
                            source: "image://themeicon/network-wireless"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Wi-Fi & Network"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        BusyIndicator {
                            visible: systemControl.networkBusy
                            running: visible
                            implicitWidth: 18; implicitHeight: 18
                        }
                        Switch {
                            id: wifiSwitch
                            checked: systemControl.wifiEnabled
                            onClicked: systemControl.setWifiEnabled(!systemControl.wifiEnabled)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: systemControl.networkStatus
                        color: controlsTab.muted
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: systemControl.networkError.length > 0
                        text: systemControl.networkError
                        color: "#f7768e"
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        visible: systemControl.networkStatus.indexOf("Wi-Fi ·") === 0
                            && systemControl.networkStatus !== "Wi-Fi · Disconnected"
                        spacing: 8
                        IslandButton {
                            text: "Disconnect Wi-Fi"
                            enabled: !systemControl.networkBusy
                            onClicked: systemControl.disconnectWifi()
                        }
                        IslandButton {
                            text: "Refresh networks"
                            enabled: !systemControl.networkBusy
                            onClicked: systemControl.refreshNetwork()
                        }
                    }

                    // Password prompt for the selected network
                    RowLayout {
                        Layout.fillWidth: true
                        visible: controlsTab.connectSsid.length > 0
                        spacing: 6
                        Text {
                            text: "Password for " + controlsTab.connectSsid
                            color: controlsTab.textColor
                            font.pixelSize: 11
                        }
                        TextField {
                            id: wifiPasswordField
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            placeholderText: "Wi-Fi password"
                            color: controlsTab.textColor
                            background: Rectangle {
                                radius: 6
                                color: "#111827"
                                border.width: 1
                                border.color: wifiPasswordField.activeFocus ? controlsTab.accent : controlsTab.borderColor
                            }
                            onAccepted: {
                                systemControl.connectWifi(controlsTab.connectSsid, wifiPasswordField.text)
                                controlsTab.connectSsid = ""
                                wifiPasswordField.text = ""
                            }
                        }
                        IslandButton {
                            text: "Connect"
                            primary: true
                            enabled: !systemControl.networkBusy
                            onClicked: {
                                systemControl.connectWifi(controlsTab.connectSsid, wifiPasswordField.text)
                                controlsTab.connectSsid = ""
                                wifiPasswordField.text = ""
                            }
                        }
                        IslandButton {
                            text: "Cancel"
                            onClicked: {
                                controlsTab.connectSsid = ""
                                wifiPasswordField.text = ""
                            }
                        }
                    }

                    Repeater {
                        model: systemControl.wifiNetworks
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 32
                            radius: 8
                            color: modelData.active ? "#182234" : (netHover.hovered ? "#161e2c" : "transparent")
                            border.width: modelData.active ? 1 : 0
                            border.color: controlsTab.accent
                            HoverHandler { id: netHover }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                spacing: 8
                                Image {
                                    source: "image://themeicon/network-wireless-signal-excellent-symbolic"
                                    sourceSize.width: 14; sourceSize.height: 14
                                    opacity: 0.5 + 0.5 * (modelData.signal / 100)
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: modelData.ssid
                                    color: controlsTab.textColor
                                    font.pixelSize: 11
                                    font.bold: modelData.active
                                }
                                Image {
                                    visible: modelData.secured
                                    source: "image://themeicon/changes-prevent-encryption"
                                    sourceSize.width: 12; sourceSize.height: 12
                                    opacity: 0.8
                                }
                                Text {
                                    text: modelData.signal + "%"
                                    color: controlsTab.muted
                                    font.pixelSize: 10
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                enabled: !modelData.active && !systemControl.networkBusy
                                onClicked: {
                                    if (modelData.secured) {
                                        controlsTab.connectSsid = modelData.ssid
                                        wifiPasswordField.forceActiveFocus()
                                    } else {
                                        systemControl.connectWifi(modelData.ssid, "")
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // --- Bluetooth ------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: bluetoothColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: bluetoothColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Image {
                            source: "image://themeicon/preferences-system-bluetooth"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Bluetooth"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        BusyIndicator {
                            visible: systemControl.bluetoothBusy
                            running: visible
                            implicitWidth: 18; implicitHeight: 18
                        }
                        IslandButton {
                            text: "Scan"
                            visible: systemControl.bluetoothAvailable
                            enabled: !systemControl.bluetoothBusy && systemControl.bluetoothPowered
                            onClicked: systemControl.startBluetoothScan()
                        }
                        Switch {
                            checked: systemControl.bluetoothPowered
                            enabled: systemControl.bluetoothAvailable && !systemControl.bluetoothBusy
                            onClicked: systemControl.setBluetoothPowered(!systemControl.bluetoothPowered)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: systemControl.bluetoothAvailable
                            ? (systemControl.bluetoothDiscovering
                                ? "Scanning for devices…"
                                : (systemControl.bluetoothPowered ? "Bluetooth is on" : "Bluetooth is off"))
                            : "No Bluetooth adapter found"
                        color: controlsTab.muted
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: systemControl.bluetoothError.length > 0
                        text: systemControl.bluetoothError
                        color: "#f7768e"
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }

                    Repeater {
                        model: systemControl.bluetoothDevices
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 36
                            radius: 8
                            color: modelData.connected ? "#182234" : "#101723"
                            border.width: 1
                            border.color: modelData.connected ? controlsTab.accent : controlsTab.borderColor
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 6
                                spacing: 8
                                Image {
                                    source: "image://themeicon/preferences-system-bluetooth"
                                    sourceSize.width: 14; sourceSize.height: 14
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: modelData.name || modelData.address
                                        color: controlsTab.textColor
                                        font.pixelSize: 11
                                    }
                                    Text {
                                        text: (modelData.connected ? "Connected" : (modelData.paired ? "Paired" : "Available")) + " · " + modelData.address
                                        color: controlsTab.muted
                                        font.pixelSize: 9
                                    }
                                }
                                IslandButton {
                                    text: modelData.connected ? "Disconnect" : (modelData.paired ? "Connect" : "Pair")
                                    enabled: !systemControl.bluetoothBusy
                                    onClicked: {
                                        if (modelData.connected) {
                                            systemControl.disconnectBluetooth(modelData.address)
                                        } else if (modelData.paired) {
                                            systemControl.connectBluetooth(modelData.address)
                                        } else {
                                            systemControl.pairBluetooth(modelData.address)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // --- Clipboard ------------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: clipboardColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: clipboardColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Image {
                            source: "image://themeicon/edit-paste"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Clipboard"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        IslandButton {
                            text: controlsTab.showClipboardHistory
                                ? "Hide history"
                                : "History (" + systemControl.clipboardHistory.length + ")"
                            visible: systemControl.clipboardHistory.length > 0
                            onClicked: controlsTab.showClipboardHistory = !controlsTab.showClipboardHistory
                        }
                        IslandButton {
                            text: "Clear"
                            visible: systemControl.clipboardHistory.length > 0
                            onClicked: systemControl.clearClipboardHistory()
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(72, clipboardText.implicitHeight + 14)
                        radius: 8
                        color: "#111827"
                        border.width: 1
                        border.color: controlsTab.borderColor
                        Text {
                            id: clipboardText
                            anchors.fill: parent
                            anchors.margins: 7
                            text: systemControl.clipboardCurrent.length > 0
                                ? systemControl.clipboardCurrent
                                : "Clipboard is empty"
                            color: systemControl.clipboardCurrent.length > 0 ? controlsTab.textColor : controlsTab.muted
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: systemControl.clipboardCurrent.length > 0
                            cursorShape: Qt.PointingHandCursor
                            onClicked: systemControl.copyClipboard(systemControl.clipboardCurrent)
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: controlsTab.showClipboardHistory && systemControl.clipboardHistory.length > 0
                        text: "In-memory history (cleared on reboot or shutdown)"
                        color: controlsTab.muted
                        font.pixelSize: 9
                    }

                    Repeater {
                        model: controlsTab.showClipboardHistory
                            ? systemControl.clipboardHistory.slice(1, 9)
                            : []
                        delegate: Rectangle {
                            Layout.fillWidth: true
                            height: 24
                            radius: 6
                            color: clipHover.hovered ? "#182234" : "transparent"
                            HoverHandler { id: clipHover }
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: modelData.text.replace(/\s+/g, " ")
                                color: controlsTab.muted
                                font.pixelSize: 10
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: systemControl.copyClipboard(modelData.text)
                            }
                        }
                    }
                }
            }

            // --- Brightness -----------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: brightnessColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: brightnessColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Image {
                            source: "image://themeicon/video-display-brightness"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Brightness"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        IslandButton {
                            text: "Refresh"
                            onClicked: systemControl.refreshBrightness()
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: systemControl.brightnessDevices.length === 0
                        text: "No brightness controls found"
                        color: controlsTab.muted
                        font.pixelSize: 11
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: systemControl.brightnessError.length > 0
                        text: systemControl.brightnessError
                        color: "#e0af68"
                        font.pixelSize: 10
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Repeater {
                        model: systemControl.brightnessDevices
                        delegate: ColumnLayout {
                            id: brightnessRow
                            property real localValue: modelData.value
                            Layout.fillWidth: true
                            spacing: 2
                            Binding {
                                target: brightnessRow
                                property: "localValue"
                                value: modelData.value
                                when: !brightnessSlider.pressed
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    Layout.preferredWidth: 150
                                    elide: Text.ElideRight
                                    text: modelData.label
                                    color: controlsTab.textColor
                                    font.pixelSize: 11
                                }
                                Slider {
                                    id: brightnessSlider
                                    Layout.fillWidth: true
                                    from: 0
                                    to: 100
                                    stepSize: 1
                                    value: brightnessRow.localValue
                                    onMoved: brightnessRow.localValue = value
                                    onPressedChanged: {
                                        if (!pressed) {
                                            systemControl.setBrightness(modelData.id, Math.round(value))
                                        }
                                    }
                                }
                                Text {
                                    Layout.preferredWidth: 34
                                    horizontalAlignment: Text.AlignRight
                                    text: Math.round(brightnessRow.localValue) + "%"
                                    color: controlsTab.muted
                                    font.pixelSize: 10
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: (modelData.error || "").length > 0
                                text: modelData.error || ""
                                color: "#e0af68"
                                font.pixelSize: 9
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            // --- Power profile --------------------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: powerColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: powerColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7

                    RowLayout {
                        spacing: 8
                        Image {
                            source: "image://themeicon/preferences-system-power-management"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Power profile"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: systemControl.powerProfiles
                            delegate: Rectangle {
                                Layout.fillWidth: true
                                height: 30
                                radius: 8
                                color: systemControl.powerProfile === modelData ? "#24314a" : "#111827"
                                border.width: 1
                                border.color: systemControl.powerProfile === modelData
                                    ? controlsTab.accent : controlsTab.borderColor
                                Text {
                                    anchors.centerIn: parent
                                    text: controlsTab.paperPowerLabel(modelData)
                                    color: systemControl.powerProfile === modelData
                                        ? controlsTab.textColor : controlsTab.muted
                                    font.pixelSize: 11
                                    font.bold: systemControl.powerProfile === modelData
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: systemControl.setPowerProfile(modelData)
                                }
                            }
                        }
                    }
                }
            }

            // --- Firewall (status only) ----------------------------------------
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: firewallColumn.implicitHeight + 22
                radius: 12
                color: controlsTab.cardColor
                border.width: 1
                border.color: controlsTab.borderColor

                ColumnLayout {
                    id: firewallColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 6

                    RowLayout {
                        spacing: 8
                        Image {
                            source: "image://themeicon/security-high"
                            sourceSize.width: 17; sourceSize.height: 17
                        }
                        Text {
                            text: "Firewall"
                            color: controlsTab.textColor
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            width: 70
                            height: 20
                            radius: 10
                            color: systemControl.firewallStatus === "active" ? "#1f3a2a" : "#1b2230"
                            border.width: 1
                            border.color: systemControl.firewallStatus === "active" ? "#9ece6a" : controlsTab.borderColor
                            Text {
                                anchors.centerIn: parent
                                text: systemControl.firewallStatus === "active" ? "Active" : (systemControl.firewallStatus === "not-installed" ? "Absent" : "Inactive")
                                color: systemControl.firewallStatus === "active" ? "#9ece6a" : controlsTab.muted
                                font.pixelSize: 10
                                font.bold: true
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: systemControl.firewallDetail
                        color: controlsTab.muted
                        font.pixelSize: 10
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "firewalld is installed but disabled by default on SoraOS; the island reports its status only."
                        color: controlsTab.muted
                        font.pixelSize: 9
                        wrapMode: Text.Wrap
                    }
                }
            }

            Item { Layout.preferredHeight: 4 }
        }
    }
}

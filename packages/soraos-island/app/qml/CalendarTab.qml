import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: calendarTab
    property bool interacting: false
    property var accent: "#7aa2f7"
    property var purple: "#bb9af7"
    property var textColor: "#e6edf3"
    property var muted: "#8b949e"
    property var cardColor: "#131a26"
    property var borderColor: "#2a3347"

    property double selectedDateMs: defaultSelectedDate()
    property var dayCells: buildCells()
    property var selectedEvents: eventsForDay(selectedDateMs)

    function defaultSelectedDate() {
        const now = new Date()
        if (now.getFullYear() === calendarControl.year && now.getMonth() + 1 === calendarControl.month) {
            return new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        }
        return new Date(calendarControl.year, calendarControl.month - 1, 1).getTime()
    }

    function eventsForDay(dayMs) {
        const dayStart = new Date(dayMs)
        dayStart.setHours(0, 0, 0, 0)
        const start = dayStart.getTime()
        const end = start + 86400000
        const result = []
        const source = calendarControl.events || []
        for (let i = 0; i < source.length; ++i) {
            const event = source[i]
            if (event.startMs < end && event.endMs > start) {
                result.push(event)
            }
        }
        result.sort(function(a, b) { return (a.startMs || 0) - (b.startMs || 0) })
        return result
    }

    function buildCells() {
        const year = calendarControl.year
        const month = calendarControl.month
        const first = new Date(year, month - 1, 1)
        const firstWeekday = first.getDay()
        const gridStart = new Date(year, month - 1, 1 - firstWeekday)
        const today = new Date()
        const todayStart = new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime()
        const cells = []
        const events = calendarControl.events || []
        for (let i = 0; i < 42; ++i) {
            const date = new Date(gridStart.getFullYear(), gridStart.getMonth(), gridStart.getDate() + i)
            const dayStart = date.getTime()
            const dayEnd = dayStart + 86400000
            const dayEvents = []
            for (let j = 0; j < events.length; ++j) {
                const event = events[j]
                if (event.startMs < dayEnd && event.endMs > dayStart) {
                    dayEvents.push(event)
                }
            }
            dayEvents.sort(function(a, b) { return (a.startMs || 0) - (b.startMs || 0) })
            cells.push({
                day: date.getDate(),
                dateMs: dayStart,
                inMonth: date.getMonth() === month - 1,
                isToday: dayStart === todayStart,
                events: dayEvents
            })
        }
        return cells
    }

    function formatEventTime(event) {
        if (event.allDay) return "All day"
        return Qt.formatTime(new Date(event.startMs), "HH:mm") + " – " + Qt.formatTime(new Date(event.endMs), "HH:mm")
    }

    Connections {
        target: calendarControl
        function onMonthChanged() {
            calendarTab.selectedDateMs = calendarTab.defaultSelectedDate()
        }
        function onDataChanged() {
            calendarTab.selectedDateMs = calendarTab.defaultSelectedDate()
        }
    }
    onVisibleChanged: if (visible && appSettings.calendarConsent === 1) calendarControl.refresh()

    Component.onCompleted: {
        if (appSettings.calendarConsent === 1) calendarControl.refresh()
    }

    // --- Consent / connection state ----------------------------------------
    ColumnLayout {
        anchors.fill: parent
        visible: appSettings.calendarConsent !== 1
        spacing: 14
        Item { Layout.fillHeight: true }
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 480
            Layout.preferredHeight: consentColumn.implicitHeight + 36
            radius: 16
            color: calendarTab.cardColor
            border.width: 1
            border.color: calendarTab.borderColor
            ColumnLayout {
                id: consentColumn
                anchors.fill: parent
                anchors.margins: 18
                spacing: 10
                RowLayout {
                    spacing: 10
                    Image {
                        source: "image://themeicon/mail-client"
                        sourceSize.width: 28
                        sourceSize.height: 28
                    }
                    Text {
                        text: appSettings.calendarConsent === -1 ? "Connect Thunderbird calendar?" : "Thunderbird calendar access is off"
                        color: calendarTab.textColor
                        font.pixelSize: 16
                        font.bold: true
                    }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: calendarTab.muted
                    font.pixelSize: 12
                    lineHeight: 1.2
                    text: appSettings.calendarConsent === -1
                        ? "SoraOS can read your local Thunderbird calendars (read-only) to show the month and upcoming events in the island. Access is remembered and restored on every boot."
                        : "Calendar access is currently disabled. You can enable read-only access to your local Thunderbird calendars at any time."
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8
                    IslandButton {
                        visible: appSettings.calendarConsent === -1
                        text: "Not now"
                        onClicked: calendarControl.denyConsent()
                    }
                    IslandButton {
                        text: appSettings.calendarConsent === -1 ? "Allow calendar access" : "Enable access"
                        highlighted: true
                        onClicked: calendarControl.grantConsent()
                    }
                }
            }
        }
        Item { Layout.fillHeight: true }
    }

    // --- Calendar -----------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        visible: appSettings.calendarConsent === 1
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ToolButton {
                id: prevMonthButton
                implicitWidth: 28; implicitHeight: 28
                background: Rectangle {
                    radius: 8
                    color: prevMonthButton.hovered ? "#1b2230" : "transparent"
                }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/go-previous"
                    sourceSize.width: 16; sourceSize.height: 16
                }
                onClicked: calendarControl.previousMonth()
            }
            Text {
                text: Qt.formatDate(new Date(calendarControl.year, calendarControl.month - 1, 1), "MMMM yyyy")
                color: calendarTab.textColor
                font.pixelSize: 16
                font.bold: true
            }
            ToolButton {
                id: nextMonthButton
                implicitWidth: 28; implicitHeight: 28
                background: Rectangle {
                    radius: 8
                    color: nextMonthButton.hovered ? "#1b2230" : "transparent"
                }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/go-next"
                    sourceSize.width: 16; sourceSize.height: 16
                }
                onClicked: calendarControl.nextMonth()
            }
            IslandButton {
                text: "Today"
                onClicked: calendarControl.goToToday()
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: calendarControl.loading
                text: "Refreshing…"
                color: calendarTab.muted
                font.pixelSize: 10
            }
            ToolButton {
                id: refreshCalendarButton
                implicitWidth: 28; implicitHeight: 28
                background: Rectangle {
                    radius: 8
                    color: refreshCalendarButton.hovered ? "#1b2230" : "transparent"
                }
                contentItem: Image {
                    anchors.centerIn: parent
                    source: "image://themeicon/view-refresh"
                    sourceSize.width: 16; sourceSize.height: 16
                }
                onClicked: calendarControl.refresh()
            }
        }

        Text {
            Layout.fillWidth: true
            visible: calendarControl.error.length > 0
            text: calendarControl.error
            color: "#e0af68"
            font.pixelSize: 10
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            visible: !calendarControl.found && !calendarControl.loading
            text: "No Thunderbird profile was found yet. Open Thunderbird once, then press refresh."
            color: calendarTab.muted
            font.pixelSize: 11
        }

        // Weekdays (Sunday first)
        GridLayout {
            Layout.fillWidth: true
            columns: 7
            columnSpacing: 4
            Repeater {
                model: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                delegate: Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                    color: calendarTab.muted
                    font.pixelSize: 10
                }
            }
        }

        // Month grid
        GridLayout {
            id: monthGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: 7
            columnSpacing: 4
            rowSpacing: 4
            Repeater {
                model: calendarTab.dayCells
                delegate: Rectangle {
                    property var cell: modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 48
                    radius: 8
                    color: cell.dateMs === calendarTab.selectedDateMs
                        ? "#24314a"
                        : (cell.isToday ? "#182234" : (cell.inMonth ? "#0f1520" : "#0b1018"))
                    border.width: cell.isToday || cell.dateMs === calendarTab.selectedDateMs ? 1 : 0
                    border.color: cell.dateMs === calendarTab.selectedDateMs
                        ? calendarTab.accent
                        : (cell.isToday ? calendarTab.purple : "transparent")
                    clip: true

                    Column {
                        anchors.fill: parent
                        anchors.margins: 4
                        spacing: 2
                        Text {
                            text: String(cell.day)
                            color: cell.inMonth ? (cell.isToday ? calendarTab.purple : calendarTab.textColor) : "#4b5563"
                            font.pixelSize: 11
                            font.bold: cell.isToday
                        }
                        Repeater {
                            model: cell.events.slice(0, 2)
                            delegate: Rectangle {
                                width: parent.width
                                height: 13
                                radius: 4
                                color: modelData.color || calendarTab.accent
                                opacity: cell.inMonth ? 0.9 : 0.45
                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 3
                                    anchors.rightMargin: 2
                                    verticalAlignment: Text.AlignVCenter
                                    elide: Text.ElideRight
                                    text: modelData.title
                                    color: "#0d1117"
                                    font.pixelSize: 8
                                    font.bold: true
                                }
                            }
                        }
                        Text {
                            visible: cell.events.length > 2
                            text: "+" + (cell.events.length - 2) + " more"
                            color: calendarTab.muted
                            font.pixelSize: 8
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: calendarTab.selectedDateMs = cell.dateMs
                    }
                }
            }
        }

        // Selected day events
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 66
            radius: 10
            color: calendarTab.cardColor
            border.width: 1
            border.color: calendarTab.borderColor
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 3
                Text {
                    text: Qt.formatDate(new Date(calendarTab.selectedDateMs), "dddd, MMMM d")
                    color: calendarTab.textColor
                    font.pixelSize: 11
                    font.bold: true
                }
                Text {
                    visible: calendarTab.selectedEvents.length === 0
                    text: "No events"
                    color: calendarTab.muted
                    font.pixelSize: 10
                }
                Repeater {
                    model: calendarTab.selectedEvents.slice(0, 2)
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Rectangle {
                            width: 8; height: 8; radius: 4
                            color: modelData.color || calendarTab.accent
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: modelData.title
                            color: calendarTab.textColor
                            font.pixelSize: 10
                        }
                        Text {
                            text: calendarTab.formatEventTime(modelData)
                            color: calendarTab.muted
                            font.pixelSize: 9
                        }
                    }
                }
            }
        }
    }
}

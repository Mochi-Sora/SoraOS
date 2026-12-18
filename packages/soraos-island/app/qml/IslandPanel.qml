import QtQuick

Rectangle {
    property bool expanded: false

    radius: expanded ? 26 : 19
    color: "#0c1119"
    gradient: Gradient {
        GradientStop { position: 0; color: "#121a27" }
        GradientStop { position: 1; color: "#090d14" }
    }
    border.width: 1
    border.color: expanded ? "#33507e" : "#2a3347"

    Behavior on radius { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
}

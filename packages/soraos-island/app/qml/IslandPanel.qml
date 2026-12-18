import QtQuick

Rectangle {
    id: panel
    property bool expanded: false

    radius: expanded ? 26 : 19
    gradient: Gradient {
        GradientStop { position: 0.0; color: "#8C182233" }
        GradientStop { position: 0.55; color: "#73101724" }
        GradientStop { position: 1.0; color: "#590a0e16" }
    }
    border.width: 1
    border.color: expanded ? "#8ca9c7ff" : "#739ebfff"

    Behavior on radius { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

    // Frozen-glass sheen along the top edge.
    Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: 1
        anchors.leftMargin: 1
        anchors.rightMargin: 1
        height: parent.height * 0.42
        radius: parent.radius
        opacity: panel.expanded ? 0.55 : 0.4
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#38ffffff" }
            GradientStop { position: 1.0; color: "#00ffffff" }
        }
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
}

import QtQuick

Rectangle {
    id: panel
    property bool expanded: false

    radius: expanded ? 26 : 19
    gradient: Gradient {
        GradientStop { position: 0.0; color: "#B8162132" }
        GradientStop { position: 0.55; color: "#A60b111c" }
        GradientStop { position: 1.0; color: "#99080c14" }
    }
    border.width: 1
    border.color: expanded ? "#668bb3ff" : "#557aa2f7"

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
            GradientStop { position: 0.0; color: "#30ffffff" }
            GradientStop { position: 1.0; color: "#00ffffff" }
        }
        Behavior on opacity { NumberAnimation { duration: 160 } }
    }
}

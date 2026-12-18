import QtQuick
import QtQuick.Controls

Button {
    id: control
    property bool primary: false
    property string accent: "#7aa2f7"
    property string textColor: "#e6edf3"
    property string mutedColor: "#5b6678"

    implicitWidth: Math.max(60, contentItem.implicitWidth + 22)
    implicitHeight: 30
    hoverEnabled: true
    focusPolicy: Qt.NoFocus

    contentItem: Text {
        text: control.text
        font.pixelSize: 12
        color: {
            if (!control.enabled) {
                return control.mutedColor
            }
            if (control.primary || control.highlighted) {
                return "#0b0f17"
            }
            return control.textColor
        }
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    background: Rectangle {
        radius: 8
        color: {
            if (!control.enabled) {
                return "#121926"
            }
            if (control.primary || control.highlighted) {
                return control.down ? "#5f89de" : (control.hovered ? "#8fb3ff" : control.accent)
            }
            return control.down ? "#24314a" : (control.hovered ? "#1e2a3f" : "#161f2f")
        }
        border.width: (control.primary || control.highlighted) ? 0 : 1
        border.color: "#2a3347"
        opacity: control.enabled ? 1 : 0.75
    }
}

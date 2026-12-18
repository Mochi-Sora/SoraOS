import QtQuick
import QtQuick.Controls

ComboBox {
    id: control
    implicitWidth: 220
    implicitHeight: 30
    font.pixelSize: 12
    hoverEnabled: true

    contentItem: Text {
        leftPadding: 10
        rightPadding: 28
        text: control.displayText
        font: control.font
        color: control.enabled ? "#e6edf3" : "#5b6678"
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    indicator: Image {
        x: control.width - width - 9
        y: control.topPadding + (control.availableHeight - height) / 2
        width: 12
        height: 12
        source: "image://themeicon/pan-down"
        sourceSize.width: 12
        sourceSize.height: 12
        opacity: control.enabled ? 0.9 : 0.4
    }

    background: Rectangle {
        radius: 8
        color: control.popup.visible || control.down ? "#182234" : "#111827"
        border.width: 1
        border.color: control.activeFocus ? "#7aa2f7" : "#2a3347"
        opacity: control.enabled ? 1 : 0.6
    }

    delegate: ItemDelegate {
        id: optionDelegate
        required property var modelData
        required property int index
        width: control.popup.width - 8
        height: 28
        hoverEnabled: true
        contentItem: Text {
            text: control.textRole
                ? String(optionDelegate.modelData[control.textRole] ?? "")
                : String(optionDelegate.modelData ?? "")
            color: "#e6edf3"
            font.pixelSize: 11
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 6
            color: optionDelegate.highlighted ? "#24314a" : "transparent"
        }
    }

    popup: Popup {
        y: control.height + 4
        width: control.width
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 260)
        padding: 4

        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: control.popup.visible ? control.delegateModel : null
            currentIndex: control.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator { }
        }

        background: Rectangle {
            radius: 8
            color: "#0f1520"
            border.width: 1
            border.color: "#2a3347"
        }
    }
}

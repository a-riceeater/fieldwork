import QtQuick
import QtQuick.Templates as T

// Borderless icon button. A checked toggle fills with the control accent and turns its icon
// white, like the Mac toolbar's toggles.
T.AbstractButton {
    id: control
    property string iconName
    property string tip
    property int size: 28
    property int iconSize: 16
    property color iconColor: Theme.textPrimary
    property bool round: false

    implicitWidth: size
    implicitHeight: size
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: tip
    Accessible.role: checkable ? Accessible.CheckBox : Accessible.Button

    contentItem: Item {
        Icon {
            anchors.centerIn: parent
            name: control.iconName
            size: control.iconSize
            opacity: control.enabled ? 1 : 0.35
            color: control.checked ? Theme.onControl : control.iconColor
        }
    }
    background: Rectangle {
        radius: control.round ? height / 2 : Theme.radiusField
        color: control.checked ? (control.down ? Qt.darker(Theme.control, 1.15) : Theme.control)
             : control.down ? Theme.pressed : control.hovered && control.enabled ? Theme.hover : "transparent"
        border.width: control.visualFocus ? 1.5 : 0
        border.color: Theme.focusRing
    }
    FwToolTip {
        text: control.tip
        visible: control.hovered && control.tip.length > 0
    }
}

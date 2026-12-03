import QtQuick
import QtQuick.Templates as T

// Square icon button. Checkable buttons show their state with the accent; every button has a
// tooltip and an accessible name.
T.AbstractButton {
    id: control
    property string iconName
    property string tip
    property int size: Theme.controlStandard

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
            color: !control.enabled ? Theme.textDisabled : control.checked ? Theme.accentInk : Theme.textPrimary
        }
    }
    background: Rectangle {
        radius: Theme.radiusControl
        color: control.down ? Theme.controlPressed
             : control.checked ? Theme.accentFill
             : control.hovered ? Theme.controlHover : "transparent"
        border.width: control.visualFocus ? 1 : 0
        border.color: Theme.focusRing
    }
    FwToolTip {
        text: control.tip
        visible: control.hovered && control.tip.length > 0
    }
}

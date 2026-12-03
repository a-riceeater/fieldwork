import QtQuick
import QtQuick.Templates as T

// Text button with an optional leading icon. `prominent` marks the one primary action in a view.
T.AbstractButton {
    id: control
    property string iconName
    property string tip
    property bool prominent: false
    property int size: Theme.controlStandard

    implicitHeight: size
    implicitWidth: row.implicitWidth + 2 * Theme.space4
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: text
    Accessible.description: tip

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: Theme.space3
            Icon {
                visible: control.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                color: label.color
            }
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font.family: Theme.family
                font.pixelSize: Theme.body
                font.weight: control.prominent ? Font.DemiBold : Font.Normal
                color: !control.enabled ? Theme.textDisabled : control.prominent ? (Theme.dark ? "#0B1F20" : "#FFFFFF") : Theme.textPrimary
            }
        }
    }
    background: Rectangle {
        radius: Theme.radiusControl
        color: control.prominent ? (control.down ? Qt.darker(Theme.accentInk, 1.15) : control.hovered ? Qt.lighter(Theme.accentInk, 1.08) : Theme.accentInk)
             : control.down ? Theme.controlPressed : control.hovered ? Theme.controlHover : Theme.control
        border.width: control.visualFocus ? 1 : 0
        border.color: Theme.focusRing
    }
    FwToolTip {
        text: control.tip
        visible: control.hovered && control.tip.length > 0
    }
}

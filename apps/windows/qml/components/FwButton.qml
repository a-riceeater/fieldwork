import QtQuick
import QtQuick.Templates as T

// Text button with an optional leading icon. Secondary buttons sit on a dark (light: white)
// pill like the Mac's glass buttons; `prominent` fills with the control accent. `wide` fills
// the inspector's width with the label centered.
T.AbstractButton {
    id: control
    property string iconName
    property string tip
    property bool prominent: false
    property bool small: false
    property bool wide: false

    implicitHeight: small ? 22 : 26
    implicitWidth: row.implicitWidth + (small ? 16 : 24)
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: text || tip.split(/[:(]/)[0].trim()
    Accessible.description: tip

    contentItem: Item {
        Row {
            id: row
            anchors.centerIn: parent
            spacing: control.small ? 4 : 6
            opacity: control.enabled ? 1 : 0.35
            Icon {
                visible: control.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                size: control.small ? 12 : 14
                color: label.color
            }
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font.family: Theme.family
                font.pixelSize: control.small ? Theme.label : Theme.controlText
                font.weight: control.prominent ? Font.DemiBold : Font.Medium
                color: control.prominent ? Theme.onControl : Theme.textPrimary
            }
        }
    }
    background: Rectangle {
        radius: control.small ? 6 : Theme.radiusField
        color: control.prominent ? (control.down ? Qt.darker(Theme.control, 1.15) : control.hovered ? Qt.lighter(Theme.control, 1.08) : Theme.control)
             : control.down ? Theme.pressed : control.hovered && control.enabled ? Theme.primary(Theme.dark ? 0.1 : 0.04) : Theme.secondaryButton
        border.width: control.visualFocus ? 1.5 : (Theme.highContrast ? 1 : control.prominent || Theme.dark ? 0 : 1)
        border.color: control.visualFocus ? Theme.focusRing : Theme.hairline
        opacity: control.enabled || control.prominent ? 1 : 0.6
    }
    FwToolTip {
        text: control.tip
        visible: control.hovered && control.tip.length > 0
    }
}

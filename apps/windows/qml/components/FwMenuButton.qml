import QtQuick
import QtQuick.Templates as T

// A button that opens a pop-up menu. `glass` puts it in its own toolbar capsule with up/down
// chevrons ("Paper ⌃⌄"); otherwise it is borderless with a small down chevron ("1× ⌄").
T.AbstractButton {
    id: control
    property var entries: []
    property string iconName
    property string tip
    property bool glass: false
    property bool upDown: glass
    property int minimumWidth: 0
    property int fontSize: Theme.controlText
    property bool bold: false
    signal picked(var value)

    implicitHeight: glass ? 36 : 22
    implicitWidth: Math.max(minimumWidth, row.implicitWidth + (glass ? 28 : 8))
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: tip.length > 0 ? tip : text
    onClicked: popup.open()

    contentItem: Item {
        Row {
            id: row
            anchors.verticalCenter: parent.verticalCenter
            x: control.glass ? 14 : 4
            spacing: control.glass ? 8 : 3
            opacity: control.enabled ? 1 : 0.35
            Icon {
                visible: control.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: control.iconName
                size: 16
                color: Theme.textPrimary
            }
            Text {
                visible: control.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: control.text
                font.family: Theme.family
                font.pixelSize: control.glass ? Theme.body : control.fontSize
                font.weight: control.bold ? Font.DemiBold : Font.Medium
                font.features: Theme.tabular
                color: Theme.textPrimary
            }
        }
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: control.glass ? 10 : 0
            visible: control.glass || control.text.length > 0 || control.iconName.length > 0
            name: control.upDown ? "upDown" : "chevronDown"
            size: control.upDown ? 13 : 10
            color: Theme.textSecondary
            opacity: control.enabled ? 1 : 0.35
            x: control.glass ? 0 : row.x + row.width + 2
        }
    }
    background: Item {
        FwGlass {
            anchors.fill: parent
            visible: control.glass
        }
        Rectangle {
            anchors.fill: parent
            radius: control.glass ? height / 2 : 5
            color: control.down || popup.opened ? Theme.pressed : control.hovered ? Theme.hover : "transparent"
            border.width: control.visualFocus ? 1.5 : 0
            border.color: Theme.focusRing
        }
    }
    FwMenu {
        id: popup
        y: control.height + 4
        entries: control.entries
        onPicked: value => control.picked(value)
    }
    FwToolTip {
        text: control.tip
        visible: control.hovered && !popup.opened && control.tip.length > 0
    }
}

import QtQuick
import QtQuick.Templates as T

T.AbstractButton {
    id: segment
    property string iconName
    property string tip

    implicitWidth: iconName.length > 0 && text.length === 0 ? height + 4 : label.implicitWidth + (iconName.length > 0 ? 22 : 0) + 2 * Theme.space4
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.role: Accessible.PageTab
    Accessible.name: tip
    Accessible.checked: checked

    contentItem: Item {
        Row {
            anchors.centerIn: parent
            spacing: Theme.space2
            Icon {
                visible: segment.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: segment.iconName
                color: segment.checked ? Theme.accentInk : Theme.textPrimary
            }
            Text {
                id: label
                visible: segment.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: segment.text
                font.family: Theme.family
                font.pixelSize: Theme.body
                font.features: Theme.tabular
                color: segment.checked ? Theme.accentInk : Theme.textPrimary
            }
        }
    }
    background: Rectangle {
        radius: Theme.radiusControl - 1
        color: segment.checked ? Theme.panelRaised : segment.hovered ? Theme.controlHover : "transparent"
        border.width: segment.visualFocus ? 1 : 0
        border.color: Theme.focusRing
    }
    FwToolTip {
        text: segment.tip
        visible: segment.hovered && segment.tip.length > 0 && segment.tip !== segment.text
    }
}

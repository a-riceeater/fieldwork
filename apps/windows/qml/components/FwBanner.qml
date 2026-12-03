import QtQuick
import QtQuick.Layouts

// A one-line notice across the top of the editor (recovered changes, read-only shows), with an
// optional action and a dismiss button.
Rectangle {
    id: banner
    property string text
    property string iconName: "warning"
    property string actionText
    property bool dismissable: true
    signal action()
    signal dismissed()

    visible: text.length > 0
    implicitHeight: visible ? 34 : 0
    color: Theme.warningSoft
    Accessible.role: Accessible.AlertMessage
    Accessible.name: text

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.m
        anchors.rightMargin: Theme.s
        spacing: Theme.s
        Icon { name: banner.iconName; color: Theme.warning; size: 14 }
        Text {
            Layout.fillWidth: true
            text: banner.text
            elide: Text.ElideRight
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            font.weight: Font.Medium
            color: Theme.textPrimary
        }
        FwButton {
            visible: banner.actionText.length > 0
            small: true
            text: banner.actionText
            onClicked: banner.action()
        }
        FwIconButton {
            visible: banner.dismissable
            size: 22
            iconSize: 12
            iconName: "close"
            tip: "Dismiss"
            onClicked: banner.dismissed()
        }
    }
}

import QtQuick
import QtQuick.Templates as T

// A checkbox with its label (the Mac's Toggle in a form): an accent box with a check mark.
T.CheckBox {
    id: control
    implicitHeight: 22
    implicitWidth: box.width + 6 + label.implicitWidth
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: text
    indicator: Rectangle {
        id: box
        width: 14
        height: 14
        y: (control.height - height) / 2
        radius: 4
        color: control.checked ? Theme.control : Theme.primary(0.07)
        border.color: control.visualFocus ? Theme.focusRing : control.checked ? "transparent" : Theme.primary(0.25)
        border.width: control.visualFocus ? 1.5 : 1
        opacity: control.enabled ? 1 : 0.4
        Icon { anchors.centerIn: parent; visible: control.checked; name: "check"; size: 10; color: Theme.onControl }
    }
    contentItem: Text {
        id: label
        leftPadding: box.width + 6
        verticalAlignment: Text.AlignVCenter
        text: control.text
        font.family: Theme.family
        font.pixelSize: Theme.controlText
        color: Theme.textPrimary
        opacity: control.enabled ? 1 : 0.4
    }
}

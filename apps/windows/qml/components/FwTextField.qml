import QtQuick
import QtQuick.Templates as T

T.TextField {
    id: control
    implicitWidth: 96
    implicitHeight: Theme.controlDense
    leftPadding: Theme.space3
    rightPadding: Theme.space3
    verticalAlignment: TextInput.AlignVCenter
    font.family: Theme.family
    font.pixelSize: Theme.body
    font.features: Theme.tabular
    color: Theme.textPrimary
    placeholderTextColor: Theme.textDisabled
    selectionColor: Theme.selection
    selectedTextColor: Theme.textPrimary
    hoverEnabled: true
    Accessible.name: placeholderText

    background: Rectangle {
        radius: Theme.radiusControl
        color: control.activeFocus ? Theme.field : control.hovered ? Theme.controlHover : Theme.control
        border.width: 1
        border.color: control.activeFocus ? Theme.focusRing : "transparent"
    }

    Text {
        anchors.fill: parent
        leftPadding: control.leftPadding
        verticalAlignment: Text.AlignVCenter
        visible: control.text.length === 0 && !control.activeFocus
        text: control.placeholderText
        color: control.placeholderTextColor
        font: control.font
    }
}

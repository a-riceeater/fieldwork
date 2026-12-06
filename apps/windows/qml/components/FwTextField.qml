import QtQuick
import QtQuick.Templates as T

// An inline value field (the Mac's fwField): plain text on a soft rounded fill with an accent
// ring while editing.
T.TextField {
    id: control
    property bool capsule: false
    implicitWidth: 96
    implicitHeight: 23
    leftPadding: 8
    rightPadding: 8
    topPadding: 4
    bottomPadding: 4
    verticalAlignment: TextInput.AlignVCenter
    font.family: Theme.family
    font.pixelSize: Theme.controlText
    font.features: Theme.tabular
    color: Theme.textPrimary
    placeholderTextColor: Theme.textTertiary
    selectionColor: Theme.control
    selectedTextColor: Theme.onControl
    selectByMouse: true
    hoverEnabled: true
    Accessible.name: placeholderText

    background: Rectangle {
        radius: control.capsule ? height / 2 : Theme.radiusField
        color: Theme.primary(control.activeFocus ? 0.035 : 0.07)
        border.width: control.activeFocus ? 1.5 : Theme.highContrast ? 1 : 0
        border.color: control.activeFocus ? Theme.focusRing : Theme.hairline
        Behavior on color { ColorAnimation { duration: Theme.animate(120) } }
    }

    Text {
        anchors.fill: parent
        leftPadding: control.leftPadding
        rightPadding: control.rightPadding
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: control.horizontalAlignment === TextInput.AlignRight ? Text.AlignRight
                           : control.horizontalAlignment === TextInput.AlignHCenter ? Text.AlignHCenter : Text.AlignLeft
        visible: control.text.length === 0
        text: control.placeholderText
        color: control.placeholderTextColor
        font: control.font
        elide: Text.ElideRight
    }
}

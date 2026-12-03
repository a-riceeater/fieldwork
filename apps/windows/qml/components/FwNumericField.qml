import QtQuick

// A number with its unit: type a value, press Up/Down to step (Shift ×10, Alt ×0.1), or drag the
// label horizontally to scrub. Digits are tabular so values do not jitter while scrubbing.
Item {
    id: control
    property string label
    property real value: 0
    property real step: 1
    property real minimum: -1e9
    property real maximum: 1e9
    property int decimals: 1
    property string unit
    signal edited(real value)

    implicitWidth: 120
    implicitHeight: Theme.controlDense
    Accessible.role: Accessible.SpinBox
    Accessible.name: label
    Accessible.description: field.text + " " + unit

    function commit(v) {
        const clamped = Math.max(minimum, Math.min(maximum, v))
        const rounded = Number(clamped.toFixed(decimals))
        if (rounded !== value) {
            value = rounded
            edited(rounded)
        }
    }
    function stepSize(modifiers) {
        return modifiers & Qt.ShiftModifier ? step * 10 : modifiers & Qt.AltModifier ? step / 10 : step
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusControl
        color: field.activeFocus ? Theme.field : scrub.containsMouse || scrub.pressed ? Theme.controlHover : Theme.control
        border.width: 1
        border.color: field.activeFocus ? Theme.focusRing : "transparent"
    }

    Text {
        id: handle
        anchors.left: parent.left
        anchors.leftMargin: Theme.space3
        anchors.verticalCenter: parent.verticalCenter
        text: control.label
        font.family: Theme.family
        font.pixelSize: Theme.label
        font.weight: Font.Medium
        color: scrub.pressed ? Theme.accentInk : Theme.textSecondary
    }
    MouseArea {
        id: scrub
        anchors.left: parent.left
        width: handle.implicitWidth + 2 * Theme.space3
        height: parent.height
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        property real startX
        property real startValue
        onPressed: mouse => { startX = mouse.x; startValue = control.value }
        onPositionChanged: mouse => {
            if (!pressed) return
            const pixels = mouse.x - startX
            control.commit(startValue + Math.round(pixels / 3) * control.stepSize(mouse.modifiers))
        }
    }

    TextInput {
        id: field
        anchors.left: scrub.right
        anchors.right: unitText.left
        anchors.rightMargin: Theme.space2
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: TextInput.AlignRight
        text: control.value.toFixed(control.decimals)
        font.family: Theme.family
        font.pixelSize: Theme.body
        font.features: Theme.tabular
        color: Theme.textPrimary
        selectionColor: Theme.selection
        selectByMouse: true
        validator: DoubleValidator { decimals: control.decimals }
        Accessible.name: control.label + " value"
        onEditingFinished: control.commit(Number(text))
        Keys.onUpPressed: event => control.commit(control.value + control.stepSize(event.modifiers))
        Keys.onDownPressed: event => control.commit(control.value - control.stepSize(event.modifiers))
    }
    Text {
        id: unitText
        anchors.right: parent.right
        anchors.rightMargin: Theme.space3
        anchors.verticalCenter: parent.verticalCenter
        text: control.unit
        font.family: Theme.family
        font.pixelSize: Theme.label
        color: Theme.textSecondary
    }
}

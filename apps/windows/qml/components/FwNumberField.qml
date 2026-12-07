import QtQuick
import QtQuick.Layouts

// A labeled number (the Mac's NumberField): type a value and press Enter, or press Up/Down to
// step (Shift ×10, Alt ×0.1). Dragging the label scrubs the value. Digits are tabular.
FwRow {
    id: control
    property real value: 0
    property int places: 1
    property real step: 1
    property real minimum: -1e9
    property real maximum: 1e9
    /// What a screen reader calls the field when the visible label alone is ambiguous ("Trumpet count").
    property string accessibleName: label
    signal committed(real value)
    /// True from the first keystroke until the typed value is committed or abandoned; only then
    /// does the field hold its text against outside changes (undo, a drag, another field).
    property bool typing: false

    Accessible.role: Accessible.SpinBox
    Accessible.name: accessibleName

    // Emits the new value without assigning `value`, which would cut its binding to the model and
    // leave the field deaf to undo and other outside changes; the model answers through the binding,
    // and the field then shows what it kept (it may clamp or refuse).
    function commit(v) {
        typing = false
        const clamped = Math.max(minimum, Math.min(maximum, v))
        const rounded = Number(clamped.toFixed(places))
        field.text = rounded.toFixed(places)
        if (Math.abs(rounded - value) > Math.pow(10, -places) / 2) committed(rounded)
        Qt.callLater(() => { if (!control.typing) field.text = control.value.toFixed(control.places) })
    }
    function stepSize(modifiers) {
        return modifiers & Qt.ShiftModifier ? step * 10 : modifiers & Qt.AltModifier ? step / 10 : step
    }
    onValueChanged: if (!typing) field.text = value.toFixed(places)

    FwTextField {
        id: field
        width: 96
        horizontalAlignment: TextInput.AlignRight
        text: control.value.toFixed(control.places)
        Accessible.name: control.accessibleName
        onTextEdited: control.typing = true
        onActiveFocusChanged: if (!activeFocus) control.typing = false
        onEditingFinished: {
            control.typing = false
            const parsed = Number(text.trim())
            if (text.trim().length > 0 && isFinite(parsed)) control.commit(parsed)
            else text = control.value.toFixed(control.places)
        }
        // Assistive technology (UI Automation's Value pattern) sets the text without focusing the
        // field or pressing Enter; such a value commits at once. Typing still waits for Enter, and
        // the field showing its own value (a preset's count 0 under a minimum of 1) commits nothing.
        onTextChanged: {
            if (activeFocus || text === control.value.toFixed(control.places)) return
            const parsed = Number(text.trim())
            if (text.trim().length > 0 && isFinite(parsed)) control.commit(parsed)
        }
        Keys.onUpPressed: event => control.commit(control.value + control.stepSize(event.modifiers))
        Keys.onDownPressed: event => control.commit(control.value - control.stepSize(event.modifiers))
    }

    // Scrub by dragging the label, like a numeric field in a creative app.
    property real scrubStartX
    property real scrubStartValue
    labelArea.enabled: true
    Connections {
        target: control.labelArea
        function onPressed(mouse) { control.scrubStartX = mouse.x; control.scrubStartValue = control.value }
        function onPositionChanged(mouse) {
            if (control.labelArea.pressed)
                control.commit(control.scrubStartValue + Math.round((mouse.x - control.scrubStartX) / 4) * control.stepSize(mouse.modifiers))
        }
    }
}

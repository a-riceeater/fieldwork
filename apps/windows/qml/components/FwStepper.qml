import QtQuick

// Up/down arrows that step an integer (the Mac's Stepper). `value` follows its binding: a step
// only emits `stepped`, and the owner writes the new value back. Tab reaches it; Up and Down step.
Rectangle {
    id: stepper
    property int value
    property int minimum: 0
    property int maximum: 100
    property string title
    signal stepped(int value)
    function step(by) {
        const next = Math.max(stepper.minimum, Math.min(stepper.maximum, stepper.value + by))
        if (next !== stepper.value) stepper.stepped(next)
    }
    implicitWidth: 15
    implicitHeight: 22
    radius: 5
    color: Theme.primary(0.07)
    border.width: activeFocus ? 2 : 0
    border.color: Theme.focusRing
    activeFocusOnTab: enabled
    // Up and Down are not window shortcuts today; claiming them keeps it that way while focused.
    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Up || event.key === Qt.Key_Down
    Keys.onUpPressed: step(1)
    Keys.onDownPressed: step(-1)
    Accessible.role: Accessible.SpinBox
    Accessible.name: title
    Accessible.description: String(value)
    Accessible.focusable: true
    Accessible.onIncreaseAction: step(1)
    Accessible.onDecreaseAction: step(-1)
    Column {
        anchors.centerIn: parent
        Repeater {
            model: [1, -1]
            delegate: Item {
                required property int modelData
                width: 15
                height: 11
                Icon {
                    anchors.centerIn: parent
                    name: parent.modelData > 0 ? "chevronUp" : "chevronDown"
                    size: 10
                    color: Theme.textPrimary
                    opacity: (parent.modelData > 0 ? stepper.value < stepper.maximum : stepper.value > stepper.minimum) && stepper.enabled ? 1 : 0.3
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: stepper.step(parent.modelData)
                }
            }
        }
    }
}

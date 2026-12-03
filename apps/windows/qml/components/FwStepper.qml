import QtQuick

// Up/down arrows that step an integer (the Mac's Stepper).
Rectangle {
    id: stepper
    property int value
    property int minimum: 0
    property int maximum: 100
    property string title
    signal stepped(int value)
    implicitWidth: 15
    implicitHeight: 22
    radius: 5
    color: Theme.primary(0.07)
    Accessible.role: Accessible.SpinBox
    Accessible.name: title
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
                    onClicked: {
                        const next = Math.max(stepper.minimum, Math.min(stepper.maximum, stepper.value + parent.modelData))
                        if (next !== stepper.value) { stepper.value = next; stepper.stepped(next) }
                    }
                }
            }
        }
    }
}

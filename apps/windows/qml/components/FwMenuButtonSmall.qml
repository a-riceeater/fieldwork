import QtQuick

// A small secondary button that opens a menu (the navigator's Add Set and Draw Next Set).
FwButton {
    id: control
    property var entries: []
    signal picked(var value)
    small: true
    onClicked: menu.open()
    FwMenu {
        id: menu
        y: -implicitHeight - 4
        entries: control.entries
        onPicked: value => control.picked(value)
    }
}

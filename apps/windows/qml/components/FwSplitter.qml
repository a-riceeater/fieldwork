import QtQuick

// A draggable, accessible gap between floating panels. It shows a small accent grabber only
// while the pointer is over it or it is being dragged (the Mac's PaneDivider).
Item {
    id: splitter
    property bool vertical: true   // a vertical strip that resizes horizontally
    property real value
    property real minimum: 0
    property real maximum: 1e6
    property int direction: 1
    property string title
    signal moved(real value)

    implicitWidth: vertical ? Theme.divider : 0
    implicitHeight: vertical ? 0 : Theme.divider
    // Keyboard and screen readers move it in 16-point steps, as the Mac's PaneDivider adjusts.
    readonly property real step: 16
    function nudge(points) {
        splitter.moved(Math.max(splitter.minimum, Math.min(splitter.maximum, splitter.value + points)))
    }
    activeFocusOnTab: true
    // The window's Left, Right and Home shortcuts (previous and next set, go to start) wait while
    // the divider has focus.
    Keys.onShortcutOverride: event => event.accepted = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier)) &&
        [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End].indexOf(event.key) >= 0
    Keys.onPressed: event => {
        const forward = splitter.vertical ? Qt.Key_Right : Qt.Key_Down
        const back = splitter.vertical ? Qt.Key_Left : Qt.Key_Up
        if (event.key === forward) splitter.nudge(splitter.direction * splitter.step)
        else if (event.key === back) splitter.nudge(-splitter.direction * splitter.step)
        else if (event.key === Qt.Key_Home) splitter.moved(splitter.minimum)
        else if (event.key === Qt.Key_End) splitter.moved(Math.max(splitter.minimum, splitter.maximum))
        else return
        event.accepted = true
    }
    Accessible.role: Accessible.Slider
    Accessible.name: title
    Accessible.description: Math.round(value) + " points"
    Accessible.focusable: true
    Accessible.onIncreaseAction: nudge(step)
    Accessible.onDecreaseAction: nudge(-step)

    Rectangle {
        anchors.centerIn: parent
        width: splitter.vertical ? 3 : 36
        height: splitter.vertical ? 36 : 3
        radius: 1.5
        color: Theme.accent
        opacity: area.containsMouse || area.pressed || splitter.activeFocus ? 0.7 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion } }
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -1
        visible: splitter.activeFocus
        color: "transparent"
        radius: 3
        border.width: 2
        border.color: Theme.focusRing
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -3
        hoverEnabled: true
        cursorShape: splitter.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
        property real start
        property real startValue
        onPressed: mouse => {
            const p = mapToItem(null, mouse.x, mouse.y)
            start = splitter.vertical ? p.x : p.y
            startValue = splitter.value
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            const p = mapToItem(null, mouse.x, mouse.y)
            const delta = (splitter.vertical ? p.x : p.y) - start
            splitter.moved(Math.max(splitter.minimum, Math.min(splitter.maximum, startValue + splitter.direction * delta)))
        }
    }
}

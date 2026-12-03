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
    Accessible.role: Accessible.Separator
    Accessible.name: title

    Rectangle {
        anchors.centerIn: parent
        width: splitter.vertical ? 3 : 36
        height: splitter.vertical ? 36 : 3
        radius: 1.5
        color: Theme.accent
        opacity: area.containsMouse || area.pressed ? 0.7 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.motion } }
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

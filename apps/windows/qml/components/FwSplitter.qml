import QtQuick

// A 4 px gap between panels that resizes its neighbor. Shows an accent grip only on hover or
// drag, like the Mac's pane divider.
Item {
    id: splitter
    property bool vertical: true   // a vertical bar that moves horizontally
    property real value
    property real minimum: 0
    property real maximum: 1e6
    property int direction: 1
    property string title
    signal moved(real value)

    implicitWidth: vertical ? 4 : 0
    implicitHeight: vertical ? 0 : 4
    Accessible.role: Accessible.Separator
    Accessible.name: title

    Rectangle {
        anchors.centerIn: parent
        width: splitter.vertical ? 2 : 36
        height: splitter.vertical ? 36 : 2
        radius: 1
        color: Theme.accentInk
        opacity: area.containsMouse || area.pressed ? 0.8 : 0
    }
    MouseArea {
        id: area
        anchors.fill: parent
        anchors.margins: -2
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

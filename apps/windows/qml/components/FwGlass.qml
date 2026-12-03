import QtQuick
import QtQuick.Effects

// A capsule holding toolbar or transport controls (the Mac's floating glass), made opaque.
Item {
    id: glass
    default property alias content: row.data
    property int padding: 4
    property int spacing: 2
    property real radius: height / 2
    implicitWidth: row.implicitWidth + 2 * padding
    implicitHeight: row.implicitHeight + 2 * padding

    RectangularShadow {
        anchors.fill: shape
        offset.y: 1
        blur: 6
        radius: shape.radius
        color: Qt.rgba(0, 0, 0, Theme.dark ? 0.3 : 0.1)
    }
    Rectangle {
        id: shape
        anchors.fill: parent
        radius: glass.radius
        color: Theme.glass
        border.color: Theme.glassBorder
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: glass.spacing
    }
}

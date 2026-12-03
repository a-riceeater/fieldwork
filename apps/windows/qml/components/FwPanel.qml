import QtQuick
import QtQuick.Effects

// A floating panel inset from the window edge and its neighbors (the Mac's fwPanel): 18 px
// corners, a hairline border and a soft shadow. `opaque` panels such as the timeline use the
// surface color; the sidebars use the sidebar color.
Item {
    id: panel
    property bool opaque: false
    default property alias content: body.data
    readonly property alias body: body

    RectangularShadow {
        anchors.fill: shape
        offset.y: 1
        blur: 12
        radius: shape.radius
        color: Qt.rgba(0, 0, 0, Theme.dark ? 0.35 : 0.12)
    }
    Rectangle {
        id: shape
        anchors.fill: parent
        anchors.margins: Theme.panelInset
        radius: Theme.radiusFloating
        color: panel.opaque ? Theme.surface : Theme.sidebar
        border.color: Theme.hairline
        clip: true
        Item {
            id: body
            anchors.fill: parent
        }
    }
}

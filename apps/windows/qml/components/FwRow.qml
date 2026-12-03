import QtQuick
import QtQuick.Layouts

// Label on the leading edge, its control on the trailing edge (the Mac's InspectorRow).
RowLayout {
    id: row
    property string label
    default property alias control: slot.data
    // Disabled unless a subclass scrubs by dragging the label.
    property alias labelArea: labelMouse

    Layout.fillWidth: true
    spacing: Theme.s
    Text {
        Layout.fillWidth: true
        text: row.label
        elide: Text.ElideRight
        font.family: Theme.family
        font.pixelSize: Theme.controlText
        color: Theme.textPrimary
        MouseArea {
            id: labelMouse
            anchors.fill: parent
            enabled: false
            cursorShape: Qt.SizeHorCursor
        }
    }
    Item {
        id: slot
        implicitWidth: childrenRect.width
        implicitHeight: Math.max(23, childrenRect.height)
    }
}

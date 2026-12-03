import QtQuick
import QtQuick.Layouts

// Label on the leading edge, its control on the trailing edge.
RowLayout {
    id: row
    property string label
    default property alias control: slot.data

    Layout.fillWidth: true
    spacing: Theme.space4
    Text {
        Layout.fillWidth: true
        text: row.label
        elide: Text.ElideRight
        font.family: Theme.family
        font.pixelSize: Theme.body
        color: Theme.textPrimary
    }
    Item {
        id: slot
        implicitWidth: childrenRect.width
        implicitHeight: Theme.controlDense
    }
}

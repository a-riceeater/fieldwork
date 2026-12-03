import QtQuick
import QtQuick.Layouts

// A read-only fact with a small leading symbol (the Mac's InspectorFact).
RowLayout {
    property alias text: label.text
    property string iconName
    property color color: Theme.textSecondary
    Layout.fillWidth: true
    spacing: 6
    Icon { name: parent.iconName; size: 12; color: parent.color; Layout.alignment: Qt.AlignTop; Layout.topMargin: 1 }
    Text {
        id: label
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.family: Theme.family
        font.pixelSize: Theme.label
        font.features: Theme.tabular
        color: parent.color
    }
}

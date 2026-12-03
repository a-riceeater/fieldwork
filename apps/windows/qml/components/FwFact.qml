import QtQuick

// A read-only fact with a small leading icon, such as an arrival count.
Row {
    property alias text: label.text
    property string iconName
    spacing: Theme.space3
    Icon { name: parent.iconName; size: 12; color: Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
    Text {
        id: label
        font.family: Theme.family
        font.pixelSize: Theme.label
        font.features: Theme.tabular
        color: Theme.textSecondary
    }
}

import QtQuick
import QtQuick.Layouts

// Collapsible inspector section: a 26 px header (chevron, accent icon, semibold title) over
// rows on the panel surface, separated from the next section by a one-pixel divider.
Column {
    id: section
    property string title
    property string iconName
    property bool expanded: true
    default property alias content: body.data

    width: parent ? parent.width : 0
    spacing: 0
    Accessible.role: Accessible.Grouping
    Accessible.name: title

    Rectangle {
        width: parent.width
        height: Theme.controlStandard
        color: header.containsMouse ? Theme.controlHover : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: (section.expanded ? "Collapse " : "Expand ") + section.title
        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.space2
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.space2
            Icon { name: section.expanded ? "chevronDown" : "chevronRight"; color: Theme.textSecondary; size: 14; anchors.verticalCenter: parent.verticalCenter }
            Icon { name: section.iconName; color: Theme.accentInk; size: 14; anchors.verticalCenter: parent.verticalCenter; visible: section.iconName.length > 0 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: section.title
                font.family: Theme.family
                font.pixelSize: Theme.body
                font.weight: Font.DemiBold
                color: Theme.textPrimary
            }
        }
        MouseArea {
            id: header
            anchors.fill: parent
            hoverEnabled: true
            onClicked: section.expanded = !section.expanded
        }
    }
    ColumnLayout {
        id: body
        visible: section.expanded
        x: Theme.space4
        width: parent.width - 2 * Theme.space4
        spacing: Theme.space3
    }
    Item { width: 1; height: section.expanded ? Theme.space4 : 0 }
    Rectangle { width: parent.width; height: 1; color: Theme.divider }
}

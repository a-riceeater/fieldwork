import QtQuick
import QtQuick.Layouts

// A titled group of inspector rows (the Mac's InspectorSection): an accent symbol and a
// semibold title over rows on a soft, borderless 14 px surface. Unlike the Mac, the title
// collapses the group; a chevron at its trailing edge shows the state.
ColumnLayout {
    id: section
    property string title
    property string iconName
    property bool expanded: true
    default property alias content: body.data

    Layout.fillWidth: true
    spacing: Theme.s
    Accessible.role: Accessible.Grouping
    Accessible.name: title

    Item {
        Layout.fillWidth: true
        implicitHeight: 18
        Accessible.role: Accessible.Button
        Accessible.name: (section.expanded ? "Collapse " : "Expand ") + section.title
        Accessible.onPressAction: section.expanded = !section.expanded
        Row {
            x: Theme.xs
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Item {
                width: 16
                height: 16
                visible: section.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                Icon { anchors.centerIn: parent; name: section.iconName; size: 13; color: Theme.accent }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: section.title
                font.family: Theme.family
                font.pixelSize: Theme.body
                font.weight: Font.DemiBold
                font.features: Theme.tabular
                color: Theme.textPrimary
            }
        }
        Icon {
            anchors.right: parent.right
            anchors.rightMargin: Theme.xs
            anchors.verticalCenter: parent.verticalCenter
            name: "chevronDown"
            size: 12
            rotation: section.expanded ? 0 : -90
            color: Theme.textSecondary
            opacity: header.containsMouse ? 1 : 0.6
            Behavior on rotation { NumberAnimation { duration: Theme.motion } }
        }
        MouseArea {
            id: header
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: section.expanded = !section.expanded
        }
    }
    Rectangle {
        Layout.fillWidth: true
        visible: section.expanded
        implicitHeight: body.implicitHeight + 2 * Theme.m
        radius: Theme.radiusGroup
        color: Theme.groupFill
        ColumnLayout {
            id: body
            x: Theme.m
            y: Theme.m
            width: parent.width - 2 * Theme.m
            spacing: 10
        }
    }
}

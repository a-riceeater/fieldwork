import QtQuick
import QtQuick.Layouts

// Sets and roster. Rows are 24 px with tabular counts; the current set uses the selection fill.
Rectangle {
    id: navigator
    required property var bridge
    color: Theme.panel
    Accessible.role: Accessible.Pane
    Accessible.name: "Sets and roster"

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.controlProminent
            Layout.leftMargin: Theme.space4
            Layout.rightMargin: Theme.space2
            Text {
                Layout.fillWidth: true
                text: "Sets"
                font.family: Theme.family; font.pixelSize: Theme.body; font.weight: Font.DemiBold
                color: Theme.textPrimary
            }
            Text {
                text: navigator.bridge.sets.length
                font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
                color: Theme.textSecondary
            }
            FwIconButton { iconName: "plus"; size: Theme.controlDense; tip: "Add Set (Ctrl+Shift+N)" }
        }

        ListView {
            id: sets
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 3
            clip: true
            model: navigator.bridge.sets
            currentIndex: navigator.bridge.currentSet
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            Accessible.role: Accessible.List
            Accessible.name: "Sets"
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 24
                color: index === navigator.bridge.currentSet ? Theme.selection : rowArea.containsMouse ? Theme.controlHover : "transparent"
                Accessible.role: Accessible.ListItem
                Accessible.name: "Set " + modelData.label + ", count " + modelData.pulse
                Accessible.selected: index === navigator.bridge.currentSet
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.space4
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Set " + modelData.label
                    font.family: Theme.family; font.pixelSize: Theme.body; font.features: Theme.tabular
                    font.weight: index === navigator.bridge.currentSet ? Font.DemiBold : Font.Normal
                    color: Theme.textPrimary
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.space4
                    anchors.verticalCenter: parent.verticalCenter
                    text: "ct " + Math.round(modelData.pulse) + "  " + navigator.bridge.secondsLabel(modelData.seconds)
                    font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
                    color: Theme.textSecondary
                }
                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: navigator.bridge.currentSet = index
                }
            }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.divider }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.controlProminent
            Layout.leftMargin: Theme.space4
            Layout.rightMargin: Theme.space2
            Text {
                Layout.fillWidth: true
                text: "Roster"
                font.family: Theme.family; font.pixelSize: Theme.body; font.weight: Font.DemiBold
                color: Theme.textPrimary
            }
            FwIconButton { iconName: "people"; size: Theme.controlDense; tip: "Add Section" }
        }
        FwTextField {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.space4
            Layout.rightMargin: Theme.space4
            Layout.bottomMargin: Theme.space3
            placeholderText: "Search performers"
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 2
            clip: true
            model: navigator.bridge.sections
            boundsBehavior: Flickable.StopAtBounds
            Accessible.role: Accessible.List
            Accessible.name: "Sections"
            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width
                height: 24
                color: sectionArea.containsMouse ? Theme.controlHover : "transparent"
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData.name + ", " + modelData.count + " performers"
                Rectangle {
                    id: swatch
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.space4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 10; height: 10; radius: 5
                    color: Theme.sectionPalette[modelData.colorIndex % 10]
                }
                Text {
                    anchors.left: swatch.right
                    anchors.leftMargin: Theme.space3
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.name
                    font.family: Theme.family; font.pixelSize: Theme.body
                    color: Theme.textPrimary
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.space4
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.prefix + " · " + modelData.count
                    font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
                    color: Theme.textSecondary
                }
                MouseArea { id: sectionArea; anchors.fill: parent; hoverEnabled: true }
            }
        }
        Text {
            Layout.leftMargin: Theme.space4
            Layout.bottomMargin: Theme.space3
            text: navigator.bridge.performerCount + " performers"
            font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
            color: Theme.textSecondary
        }
    }
}

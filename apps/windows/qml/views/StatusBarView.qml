import QtQuick
import QtQuick.Layouts

Rectangle {
    id: status
    required property var bridge
    property string diagnostics
    implicitHeight: 22
    color: Theme.base
    Accessible.role: Accessible.StatusBar
    Accessible.name: "Set " + (bridge.sets[bridge.currentSet] || { label: "" }).label + ", " + bridge.selectionCount + " selected"

    Rectangle { width: parent.width; height: 1; color: Theme.divider }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.space4
        anchors.rightMargin: Theme.space4
        spacing: Theme.space5
        Text {
            text: "Set " + (status.bridge.sets[status.bridge.currentSet] || { label: "" }).label
            font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
            color: Theme.textPrimary
        }
        Text {
            text: status.bridge.selectionCount + " selected"
            font.family: Theme.family; font.pixelSize: Theme.label; font.features: Theme.tabular
            color: Theme.textSecondary
        }
        Row {
            spacing: Theme.space2
            Icon { name: "waveform"; size: 12; color: Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
            Text {
                text: "No audio · counts at 120 BPM"
                font.family: Theme.family; font.pixelSize: Theme.label
                color: Theme.textSecondary
            }
        }
        Item { Layout.fillWidth: true }
        Text {
            text: status.diagnostics
            font.family: Theme.family; font.pixelSize: Theme.caption; font.features: Theme.tabular
            color: Theme.textDisabled
        }
    }
}

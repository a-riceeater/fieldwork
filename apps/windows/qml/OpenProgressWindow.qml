import QtQuick
import QtQuick.Layouts
import Fieldwork

// Shown while a large show opens (the Mac's OpenProgress): one bar across the weighted steps and
// the list of steps with the current one marked.
Window {
    id: root
    required property DocumentController document
    readonly property var steps: ["Reading file", "Checking for damage", "Loading drill", "Saving a recovery copy", "Opening the editor"]
    width: 380
    height: 250
    flags: Qt.Dialog | Qt.WindowTitleHint | Qt.CustomizeWindowHint
    color: Theme.menu
    title: "Opening " + document.displayName

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 12
        Text {
            text: "Opening “" + root.document.displayName + "”"
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            font.family: Theme.family
            font.pixelSize: Theme.title
            font.weight: Font.Bold
            color: Theme.textPrimary
        }
        Rectangle {
            Layout.fillWidth: true
            height: 6
            radius: 3
            color: Theme.fieldFill
            Accessible.role: Accessible.ProgressBar
            Accessible.name: "Opening progress"
            Rectangle {
                width: parent.width * root.document.openProgress
                height: parent.height
                radius: 3
                color: Theme.control
                Behavior on width { NumberAnimation { duration: Theme.animate(120) } }
            }
        }
        Column {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: root.steps
                delegate: Row {
                    required property string modelData
                    required property int index
                    readonly property bool done: index < root.document.openStage
                    readonly property bool current: index === root.document.openStage
                    spacing: 8
                    Item {
                        width: 14
                        height: 18
                        Icon { anchors.centerIn: parent; visible: parent.parent.done; name: "check"; size: 12; color: Theme.accent }
                        Rectangle {
                            anchors.centerIn: parent
                            visible: parent.parent.current
                            width: 6; height: 6; radius: 3
                            color: Theme.control
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData + (current && root.document.openDetail.length > 0 ? " · " + root.document.openDetail : "")
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        font.weight: current ? Font.DemiBold : Font.Normal
                        font.features: Theme.tabular
                        color: done || current ? Theme.textPrimary : Theme.textTertiary
                    }
                }
            }
        }
    }
}

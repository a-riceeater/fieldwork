import QtQuick
import QtQuick.Layouts

// A small window for a message no editor window can show (a show that would not open, failed
// recovery). Closes itself on OK.
Window {
    id: root
    property string heading
    property string message
    width: 420
    height: Math.max(150, column.implicitHeight + 40)
    minimumWidth: 360
    flags: Qt.Dialog
    modality: Qt.ApplicationModal
    color: Theme.menu
    title: "Fieldwork"
    readonly property bool deleteOnClose: true

    ColumnLayout {
        id: column
        anchors.fill: parent
        anchors.margins: 20
        spacing: 10
        RowLayout {
            spacing: 12
            Layout.fillWidth: true
            Icon { name: "warning"; color: Theme.warning; size: 28; Layout.alignment: Qt.AlignTop }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: root.heading
                    wrapMode: Text.Wrap
                    font.family: Theme.family
                    font.pixelSize: Theme.title
                    font.weight: Font.Bold
                    color: Theme.textPrimary
                }
                Text {
                    Layout.fillWidth: true
                    text: root.message
                    visible: text.length > 0
                    wrapMode: Text.Wrap
                    font.family: Theme.family
                    font.pixelSize: Theme.body
                    color: Theme.textSecondary
                }
            }
        }
        Item { Layout.fillHeight: true }
        FwButton {
            Layout.alignment: Qt.AlignRight
            Layout.minimumWidth: 84
            text: "OK"
            prominent: true
            focus: true
            onClicked: root.close()
            Keys.onReturnPressed: root.close()
            Keys.onEscapePressed: root.close()
        }
    }
}

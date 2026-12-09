import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Templates as T

// A sheet-like alert over its window, like the Mac's: a heading, a message and a row of buttons,
// the last one the default (Enter) and any with `cancel: true` taking Escape. Picking a button
// emits `chosen(index)` and closes. Extra content (fields, lists) goes between message and buttons.
T.Popup {
    id: dialog
    property string heading
    property string message
    /// [{text, prominent, cancel, destructive}]
    property var buttons: [{ text: "OK", prominent: true }]
    property int preferredWidth: 420
    default property alias content: extra.data
    signal chosen(int index)

    function choose(index) {
        close()
        chosen(index)
    }

    parent: T.Overlay.overlay
    anchors.centerIn: parent
    modal: true
    focus: true
    padding: 22
    width: preferredWidth
    // Templates popups have no implicit size of their own.
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    closePolicy: T.Popup.NoAutoClose
    T.Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, Theme.dark ? 0.45 : 0.25) }

    // The keys below live on the content, so it takes focus whenever the dialog opens.
    onOpened: contentItem.forceActiveFocus()

    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.motion } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Theme.motion } }

    background: Rectangle {
        implicitWidth: dialog.preferredWidth
        radius: Theme.radiusFloating
        color: Theme.menu
        border.color: Theme.hairline
        RectangularShadow {
            z: -1
            anchors.fill: parent
            offset.y: 8
            blur: 32
            radius: parent.radius
            color: Qt.rgba(0, 0, 0, Theme.dark ? 0.5 : 0.22)
        }
    }

    contentItem: ColumnLayout {
        spacing: 10
        focus: true
        Accessible.role: Accessible.Dialog
        Accessible.name: dialog.heading
        Accessible.description: dialog.message
        Keys.onReturnPressed: dialog.choose(dialog.buttons.length - 1)
        Keys.onEnterPressed: dialog.choose(dialog.buttons.length - 1)
        Keys.onEscapePressed: {
            for (let i = 0; i < dialog.buttons.length; ++i)
                if (dialog.buttons[i].cancel) { dialog.choose(i); return }
        }
        Text {
            Layout.fillWidth: true
            text: dialog.heading
            visible: text.length > 0
            wrapMode: Text.Wrap
            font.family: Theme.family
            font.pixelSize: Theme.title
            font.weight: Font.Bold
            color: Theme.textPrimary
        }
        Text {
            Layout.fillWidth: true
            text: dialog.message
            visible: text.length > 0
            wrapMode: Text.Wrap
            font.family: Theme.family
            font.pixelSize: Theme.body
            lineHeight: 1.15
            color: Theme.textSecondary
        }
        ColumnLayout {
            id: extra
            Layout.fillWidth: true
            spacing: 8
            visible: children.length > 0
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 8
            Item { Layout.fillWidth: true }
            Repeater {
                model: dialog.buttons
                delegate: FwButton {
                    required property var modelData
                    required property int index
                    text: modelData.text
                    prominent: !!modelData.prominent
                    Layout.minimumWidth: 84
                    onClicked: dialog.choose(index)
                }
            }
        }
    }
}

import QtQuick
import QtQuick.Templates as T

// The menu bar, sharing the toolbar's row (docs/WINDOWS_PLAN.md §11): File Edit Drill View
// Playback Window Help. `menus` are [{title, entries}] with FwMenu entries; Alt+letter opens a
// menu by the title's first letter, Left/Right move between open menus.
Row {
    id: bar
    property var menus: []
    property int openIndex: -1
    signal picked(var value)

    function openMenu(index) {
        openIndex = (index + menus.length) % menus.length
    }
    spacing: 0
    Accessible.role: Accessible.MenuBar
    Accessible.name: "Menu bar"

    Repeater {
        id: titles
        model: bar.menus
        delegate: T.AbstractButton {
            id: title
            required property var modelData
            required property int index
            readonly property bool isOpen: bar.openIndex === index
            implicitWidth: label.implicitWidth + 16
            implicitHeight: 26
            hoverEnabled: true
            focusPolicy: Qt.NoFocus
            Accessible.role: Accessible.MenuItem
            Accessible.name: modelData.title
            onPressed: bar.openIndex = isOpen ? -1 : index
            // Moving across the bar while a menu is open switches menus, as on Windows.
            onHoveredChanged: if (hovered && bar.openIndex >= 0 && !isOpen) bar.openIndex = index
            background: Rectangle {
                radius: 6
                color: title.isOpen ? Theme.pressed : title.hovered ? Theme.hover : "transparent"
            }
            contentItem: Text {
                id: label
                text: title.modelData.title
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.family: Theme.family
                font.pixelSize: Theme.controlText
                color: Theme.textPrimary
            }
            FwMenu {
                id: menu
                y: title.height + 4
                entries: title.modelData.entries
                visible: title.isOpen
                closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent
                onClosed: if (bar.openIndex === title.index) bar.openIndex = -1
                onPicked: value => bar.picked(value)
                Keys.onLeftPressed: bar.openMenu(title.index - 1)
                Keys.onRightPressed: bar.openMenu(title.index + 1)
            }
        }
    }
    Repeater {
        model: bar.menus
        delegate: Item {
            required property var modelData
            required property int index
            Shortcut {
                sequence: "Alt+" + modelData.title.charAt(0)
                onActivated: bar.openIndex = index
            }
        }
    }
}

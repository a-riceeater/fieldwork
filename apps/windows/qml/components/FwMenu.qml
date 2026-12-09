import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T

// A pop-up menu like the Mac's: rounded raised surface, rows highlighted in the control accent,
// a checkmark beside the current choice. `entries` are {text, value, checked, enabled, separator,
// caption, shortcut}; picking one emits `picked(value)`.
T.Popup {
    id: menu
    property var entries: []
    signal picked(var value)
    // The keyboard-highlighted row (Up/Down, Home/End); Enter or Space picks it.
    property int currentIndex: -1

    function selectable(i) {
        const e = entries[i]
        return !!e && !e.separator && !e.caption && e.enabled !== false
    }
    function move(direction) {
        const n = entries.length
        let i = currentIndex
        for (let k = 0; k < n; ++k) {
            i = i < 0 ? (direction > 0 ? 0 : n - 1) : (i + direction + n) % n
            if (selectable(i)) { currentIndex = i; return }
        }
    }
    function pickCurrent() {
        if (!selectable(currentIndex)) return
        const value = entries[currentIndex].value
        close()
        picked(value)
    }
    onOpened: currentIndex = -1
    Keys.onUpPressed: move(-1)
    Keys.onDownPressed: move(1)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Home) { currentIndex = -1; move(1); event.accepted = true }
        else if (event.key === Qt.Key_End) { currentIndex = -1; move(-1); event.accepted = true }
    }
    Keys.onReturnPressed: pickCurrent()
    Keys.onEnterPressed: pickCurrent()
    Keys.onSpacePressed: pickCurrent()

    padding: 5
    implicitWidth: Math.max(160, column.implicitWidth + 2 * padding)
    implicitHeight: column.implicitHeight + 2 * padding
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent
    focus: true

    background: Item {
        RectangularShadow {
            anchors.fill: bg
            offset.y: 4
            blur: 18
            radius: bg.radius
            color: Qt.rgba(0, 0, 0, Theme.dark ? 0.45 : 0.18)
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Theme.radiusSmall
            color: Theme.menu
            border.color: Theme.hairline
        }
    }
    contentItem: Column {
        id: column
        Repeater {
            model: menu.entries
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool highlighted: enabledEntry && (area.containsMouse || menu.currentIndex === index)
                readonly property bool separator: !!modelData.separator
                readonly property bool caption: !!modelData.caption
                readonly property bool enabledEntry: !separator && !caption && modelData.enabled !== false
                width: Math.max(implicitWidth, column.width)
                implicitWidth: separator ? 0 : label.implicitWidth + 44 + (shortcutLabel.text.length > 0 ? shortcutLabel.implicitWidth + 28 : 0)
                height: separator ? 9 : caption ? label.implicitHeight + 6 : 24
                function pick() {
                    menu.close()
                    menu.picked(row.modelData.value)
                }
                // Each row is a menu item to screen readers, which can press it (UI Automation's Invoke).
                Accessible.role: separator ? Accessible.Separator : caption ? Accessible.StaticText : Accessible.MenuItem
                Accessible.name: separator ? "" : (modelData.text || "")
                Accessible.description: modelData.shortcut || ""
                Accessible.checkable: modelData.checked !== undefined
                Accessible.checked: !!modelData.checked
                Accessible.onPressAction: if (enabledEntry) pick()
                // Unavailable entries read as unavailable (UI Automation's IsEnabled).
                enabled: modelData.enabled !== false
                Rectangle {
                    visible: row.separator
                    anchors.verticalCenter: parent.verticalCenter
                    x: 8
                    width: parent.width - 16
                    height: 1
                    color: Theme.separator
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 5
                    visible: row.highlighted
                    color: Theme.control
                }
                Text {
                    visible: !!row.modelData.checked
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: "✓"
                    font.family: Theme.family
                    font.pixelSize: Theme.body
                    font.weight: Font.DemiBold
                    color: row.highlighted ? Theme.onControl : Theme.textPrimary
                }
                Text {
                    id: label
                    visible: !row.separator
                    x: 26
                    width: row.caption ? Math.min(implicitWidth, 240) : implicitWidth
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.text || ""
                    wrapMode: row.caption ? Text.Wrap : Text.NoWrap
                    font.family: Theme.family
                    font.pixelSize: row.caption ? Theme.label : Theme.body
                    font.features: Theme.tabular
                    color: row.caption || !row.enabledEntry ? Theme.textSecondary
                         : row.highlighted ? Theme.onControl : Theme.textPrimary
                }
                Text {
                    id: shortcutLabel
                    visible: !row.separator && !row.caption && text.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.shortcut || ""
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    color: row.highlighted ? Qt.rgba(1, 1, 1, 0.8) : Theme.textTertiary
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: row.enabledEntry
                    onEntered: menu.currentIndex = row.index
                    onClicked: row.pick()
                }
            }
        }
    }
}

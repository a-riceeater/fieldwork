import QtQuick
import QtQuick.Layouts
import Fieldwork

// Settings (per user, kept in %APPDATA%\Fieldwork): appearance, how the field is drawn, and the
// recent shows list. Editor preferences go through the shared editor so the Mac and Windows
// apps keep the same keys.
FwDialog {
    id: dialog
    required property var bridge
    readonly property var state: bridge.toolbar
    readonly property var styleValues: ["dark", "grass", "paper", "texturedGrass"]
    heading: "Settings"
    preferredWidth: 440
    buttons: [{ text: "Done", prominent: true, cancel: true }]

    FwRow {
        label: "Appearance"
        FwCapsuleTabs {
            width: 210
            title: "Appearance"
            tabs: ["System", "Light", "Dark"]
            currentIndex: App.appearance
            onActivated: index => App.appearance = index
        }
    }
    FwRow {
        label: "Field style"
        FwMenuButton {
            minimumWidth: 150
            readonly property var names: ["Default", "Grass", "Paper", "Textured Grass"]
            readonly property int current: Math.max(0, dialog.styleValues.indexOf(dialog.state.fieldStyle || "dark"))
            text: names[current]
            entries: [0, 1, 3, 2].map(v => ({ text: names[v], value: v, checked: current === v }))
            onPicked: value => dialog.bridge.intent({ type: "fieldStyle", style: dialog.styleValues[value] })
        }
    }
    FwRow {
        label: "Draw everyone as circles"
        Toggle {
            Accessible.name: "Draw everyone as circles"
            checked: !!dialog.state.circlesOnly
            onToggled: dialog.bridge.intent({ type: "preference", key: "circlesOnly", value: !checked })
        }
    }
    FwRow {
        label: "Always show performer labels"
        Toggle {
            Accessible.name: "Always show performer labels"
            checked: !!dialog.state.alwaysShowLabels
            onToggled: dialog.bridge.intent({ type: "preference", key: "alwaysShowLabels", value: !checked })
        }
    }
    FwRow {
        label: "Recent shows (" + App.recentFiles.length + ")"
        FwButton {
            small: true
            text: "Clear"
            enabled: App.recentFiles.length > 0
            onClicked: App.clearRecentFiles()
        }
    }

    component Toggle: Rectangle {
        id: toggle
        property bool checked
        signal toggled()
        implicitWidth: 34
        implicitHeight: 20
        radius: 10
        color: checked ? Theme.control : Theme.primary(0.16)
        activeFocusOnTab: true
        border.width: activeFocus ? 1.5 : Theme.highContrast ? 1 : 0
        border.color: activeFocus ? Theme.focusRing : Theme.hairline
        Accessible.role: Accessible.CheckBox
        Accessible.checked: checked
        Accessible.onPressAction: toggled()
        Accessible.onToggleAction: toggled()
        Behavior on color { ColorAnimation { duration: Theme.motion } }
        Rectangle {
            x: toggle.checked ? parent.width - width - 2 : 2
            y: 2
            width: 16; height: 16; radius: 8
            color: toggle.checked ? Theme.onControl : Theme.highContrast ? Theme.textPrimary : "#FFFFFF"
            Behavior on x { NumberAnimation { duration: Theme.motion } }
        }
        // The state comes from the editor; a click asks for the opposite.
        function flip() { toggled() }
        MouseArea { anchors.fill: parent; onClicked: toggle.flip() }
        Keys.onSpacePressed: flip()
    }
}

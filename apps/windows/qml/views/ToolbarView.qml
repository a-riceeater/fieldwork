import QtQuick
import QtQuick.Layouts
import Fieldwork

// The editor toolbar laid out like the Mac's, sharing its row with the menu bar on Windows: menus,
// history and the document name on the left, the tool picker centered, view toggles, field style,
// appearance, axis lock and export on the right.
Rectangle {
    id: toolbar
    required property var bridge
    required property var canvas
    property var menus: []
    property string documentName: bridge.title
    signal menuPicked(var value)
    // Tool, snap and view state come from the shared editor; controls send intents.
    readonly property var state: bridge.toolbar
    readonly property var toolNames: ["select", "line", "arc", "text", "curve"]
    readonly property var axisValues: ["none", "horizontal", "vertical"]
    readonly property var styleValues: ["dark", "grass", "paper", "texturedGrass"]
    readonly property int axisLock: Math.max(0, axisValues.indexOf(state.axisLock || "none"))
    function preference(key, value) { bridge.intent({ type: "preference", key: key, value: value }) }

    implicitHeight: Theme.toolbarHeight
    color: Theme.window
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Editor toolbar"

    readonly property var styleNames: ["Default", "Grass", "Paper", "Textured Grass"]
    readonly property var axisNames: ["Free", "Side-to-side", "Front-to-back"]

    Row {
        anchors.left: parent.left
        anchors.leftMargin: Theme.m
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.m
        MenuBarView {
            id: menuBar
            anchors.verticalCenter: parent.verticalCenter
            menus: toolbar.menus
            onPicked: value => toolbar.menuPicked(value)
        }
        FwGlass {
            padding: 4
            FwIconButton {
                round: true
                size: 28
                iconName: "undo"
                enabled: !!toolbar.state.canUndo
                tip: enabled ? "Undo " + (toolbar.state.undoName || "") + " (Ctrl+Z)" : "Nothing to undo"
                onClicked: toolbar.bridge.undo()
            }
            FwIconButton {
                round: true
                size: 28
                iconName: "redo"
                enabled: !!toolbar.state.canRedo
                tip: enabled ? "Redo " + (toolbar.state.redoName || "") + " (Ctrl+Y)" : "Nothing to redo"
                onClicked: toolbar.bridge.redo()
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: toolbar.documentName
            font.family: Theme.family
            font.pixelSize: Theme.title
            font.weight: Font.DemiBold
            color: Theme.textPrimary
            elide: Text.ElideRight
            width: Math.min(implicitWidth, toolPicker.x - x - 40)
        }
    }

    FwToolPicker {
        id: toolPicker
        anchors.centerIn: parent
        currentIndex: Math.max(0, toolbar.toolNames.indexOf(toolbar.state.tool || "select"))
        onActivated: index => toolbar.bridge.intent({ type: "tool", tool: toolbar.toolNames[index] })
        tools: [
            { icon: "select", tip: "Select (Ctrl+Alt+1)" },
            { icon: "line", tip: "Line (Ctrl+Alt+2): select performers, then drag on the field" },
            { icon: "arc", tip: "Arc (Ctrl+Alt+3)" },
            { text: "Aa", tip: "Text (Ctrl+Alt+4): select performers, type the text, then drag on the field" },
            { icon: "curve", tip: "Curve (Ctrl+Alt+5): click start and end, click between to shape, Enter to finish" }
        ]
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: Theme.m
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10
        FwGlass {
            padding: 4
            spacing: 4
            FwIconButton { size: 28; iconName: "snap"; checkable: true; checked: !!toolbar.state.snapEnabled; onToggled: toolbar.bridge.intent({ type: "snap", enabled: checked }); tip: "Snap to the step grid. Hold Alt while dragging to bypass." }
            FwIconButton { size: 28; iconName: "dotsGrid"; checkable: true; checked: !!toolbar.state.circlesOnly; onToggled: toolbar.preference("circlesOnly", checked); tip: "Draw everyone as a circle in their section color" }
            FwIconButton {
                size: 28
                iconName: "tag"
                checkable: true
                checked: !!toolbar.state.alwaysShowLabels
                onToggled: toolbar.preference("alwaysShowLabels", checked)
                tip: "Always show small performer labels, even when zoomed out"
            }
        }
        FwMenuButton {
            glass: true
            minimumWidth: 116
            text: toolbar.styleNames[toolbar.canvas.fieldStyle]
            tip: "Draw the field plain, as mowed grass or as graph paper"
            entries: [0, 1, 3, 2].map(v => ({ text: toolbar.styleNames[v], value: v, checked: toolbar.canvas.fieldStyle === v }))
            onPicked: value => toolbar.bridge.intent({ type: "fieldStyle", style: toolbar.styleValues[value] })
        }
        FwMenuButton {
            glass: true
            upDown: false
            iconName: "moon"
            tip: "Appearance"
            entries: ["System", "Light", "Dark"].map((t, i) => ({ text: t, value: i, checked: App.appearance === i }))
            onPicked: value => App.appearance = value
        }
        FwMenuButton {
            glass: true
            minimumWidth: 116
            text: toolbar.axisNames[toolbar.axisLock]
            tip: "Axis lock for drags"
            entries: toolbar.axisNames.map((t, i) => ({ text: t, value: i, checked: toolbar.axisLock === i }))
            onPicked: value => toolbar.bridge.intent({ type: "axisLock", axis: toolbar.axisValues[value] })
        }
        FwGlass {
            padding: 4
            FwIconButton { size: 28; round: true; iconName: "share"; tip: "Preview and export a coordinate PDF" }
        }
    }
}

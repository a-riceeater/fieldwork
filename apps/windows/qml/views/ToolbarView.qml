import QtQuick
import QtQuick.Layouts

// Editor toolbar: history on the left, drawing tools in the center, view toggles and export on the
// right, mirroring the Mac toolbar groups (docs/PARITY.md, Workspace).
Rectangle {
    id: toolbar
    required property var bridge
    required property var canvas
    property int tool: 0
    property bool snap: true
    property bool circles: false

    implicitHeight: 40
    color: Theme.panel
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Editor toolbar"

    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.divider }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.space4
        anchors.rightMargin: Theme.space4
        spacing: Theme.space2

        FwIconButton {
            iconName: "undo"
            enabled: toolbar.bridge.undoName.length > 0
            tip: enabled ? "Undo " + toolbar.bridge.undoName + " (Ctrl+Z)" : "Nothing to undo"
            onClicked: toolbar.bridge.undo()
        }
        FwIconButton {
            iconName: "redo"
            enabled: toolbar.bridge.redoName.length > 0
            tip: enabled ? "Redo " + toolbar.bridge.redoName + " (Ctrl+Y)" : "Nothing to redo"
            onClicked: toolbar.bridge.redo()
        }

        Item { Layout.fillWidth: true }

        FwSegmented {
            title: "Drawing tool"
            currentIndex: toolbar.tool
            onActivated: index => toolbar.tool = index
            segments: [
                { icon: "select", tip: "Select (Ctrl+Alt+1)" },
                { icon: "line", tip: "Line (Ctrl+Alt+2): select performers, then drag on the field" },
                { icon: "arc", tip: "Arc (Ctrl+Alt+3)" },
                { icon: "text", tip: "Text (Ctrl+Alt+4)" },
                { icon: "curve", tip: "Curve (Ctrl+Alt+5): click start and end, click between to shape" }
            ]
        }

        Item { Layout.fillWidth: true }

        FwIconButton { iconName: "snap"; checkable: true; checked: toolbar.snap; onToggled: toolbar.snap = checked; tip: "Snap to the step grid. Hold Alt while dragging to bypass." }
        FwIconButton { iconName: "circles"; checkable: true; checked: toolbar.circles; onToggled: toolbar.circles = checked; tip: "Draw everyone as a circle in their section color" }
        FwIconButton {
            iconName: "tag"
            checkable: true
            checked: toolbar.canvas.showLabels
            onToggled: toolbar.canvas.showLabels = checked
            tip: "Always show performer labels"
        }
        FwSegmented {
            title: "Field style"
            size: Theme.controlStandard
            currentIndex: toolbar.canvas.fieldStyle
            onActivated: index => toolbar.canvas.fieldStyle = index
            segments: [{ text: "Default", tip: "Plain field with checkpoint lines" }, { text: "Grass", tip: "Mowed grass" }, { text: "Paper", tip: "Graph paper" }]
        }
        FwIconButton {
            iconName: "moon"
            checkable: true
            checked: Theme.dark
            onToggled: Theme.dark = checked
            tip: "Dark appearance"
        }
        Rectangle { width: 1; height: 20; color: Theme.divider; Layout.leftMargin: Theme.space2; Layout.rightMargin: Theme.space2 }
        FwButton { text: "Export"; iconName: "export"; prominent: true; tip: "Preview and export a coordinate PDF" }
    }
}

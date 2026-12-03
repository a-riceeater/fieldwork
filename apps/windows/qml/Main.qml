import QtQuick
import QtQuick.Layouts
import Fieldwork

// W0 visual prototype of the editor window: toolbar, navigator, canvas, inspector, timeline and
// status bar with the Fieldwork style (docs/WINDOWS_PLAN.md §11, §12). Native decorations.
Window {
    id: root
    required property EditorBridge bridge
    property bool dark: true
    property int fieldStyle: 0
    property bool showLabels: false
    property bool focusMode: false
    property real navigatorWidth: 220
    property real inspectorWidth: 260
    property real timelineHeight: 180
    readonly property Item canvasItem: canvas
    readonly property Item timelineItem: timelinePanel.timeline

    width: 1440
    height: 900
    minimumWidth: 1024
    minimumHeight: 720
    visible: true
    color: Theme.base
    title: bridge.title + " — Fieldwork"
    Component.onCompleted: Theme.dark = root.dark

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ToolbarView {
            Layout.fillWidth: true
            visible: !root.focusMode
            bridge: root.bridge
            canvas: canvas
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            NavigatorView {
                visible: !root.focusMode
                Layout.fillHeight: true
                Layout.preferredWidth: root.navigatorWidth
                bridge: root.bridge
            }
            FwSplitter {
                visible: !root.focusMode
                Layout.fillHeight: true
                title: "Sets panel width"
                value: root.navigatorWidth
                minimum: 160
                maximum: 320
                onMoved: v => root.navigatorWidth = v
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                FieldCanvas {
                    id: canvas
                    objectName: "canvas"
                    anchors.fill: parent
                    bridge: root.bridge
                    dark: Theme.dark
                    fieldStyle: root.fieldStyle
                    showLabels: root.showLabels
                    focus: true
                    Accessible.role: Accessible.Graphic
                    // Per-performer children come from a QAccessibleInterface over CanvasScene in W4.
                    Accessible.name: "Field, set " + (root.bridge.sets[root.bridge.currentSet] || { label: "" }).label + ", "
                                     + root.bridge.performerCount + " performers, " + root.bridge.selectionCount + " selected"
                }
                CanvasToolCluster {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.space4
                    canvas: canvas
                    onFocusToggled: root.focusMode = !root.focusMode
                }
            }
            FwSplitter {
                visible: !root.focusMode
                Layout.fillHeight: true
                title: "Inspector width"
                direction: -1
                value: root.inspectorWidth
                minimum: 240
                maximum: 360
                onMoved: v => root.inspectorWidth = v
            }
            InspectorView {
                visible: !root.focusMode
                Layout.fillHeight: true
                Layout.preferredWidth: root.inspectorWidth
                bridge: root.bridge
            }
        }

        FwSplitter {
            visible: !root.focusMode
            vertical: false
            Layout.fillWidth: true
            title: "Timeline height"
            direction: -1
            value: root.timelineHeight
            minimum: 140
            maximum: 420
            onMoved: v => root.timelineHeight = v
        }
        TimelinePanel {
            id: timelinePanel
            visible: !root.focusMode
            Layout.fillWidth: true
            Layout.preferredHeight: root.timelineHeight
            bridge: root.bridge
        }
        StatusBarView {
            Layout.fillWidth: true
            bridge: root.bridge
            diagnostics: canvas.stats
        }
    }

    Shortcut { sequence: "Space"; onActivated: root.bridge.playing = !root.bridge.playing }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: root.bridge.undo() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; onActivated: root.bridge.redo() }
    Shortcut { sequence: "Right"; onActivated: root.bridge.currentSet = root.bridge.currentSet + 1 }
    Shortcut { sequence: "Left"; onActivated: root.bridge.currentSet = root.bridge.currentSet - 1 }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: root.focusMode = !root.focusMode }
    Shortcut { sequence: "Ctrl+0"; onActivated: canvas.fit() }
    Shortcut { sequences: ["Ctrl+=", "Ctrl++"]; onActivated: canvas.zoomBy(1.25) }
    Shortcut { sequence: "Ctrl+-"; onActivated: canvas.zoomBy(1 / 1.25) }
}

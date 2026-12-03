import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Fieldwork

// The editor window laid out like the Mac's: toolbar; navigator | field | inspector over the
// timeline, with panels floating 6 px from the window edge and each other; status bar.
Window {
    id: root
    required property EditorBridge bridge
    property bool dark: true
    // View preferences live in the shared editor (persisted per user); the canvas follows them.
    readonly property var fieldStyles: ["dark", "grass", "paper", "texturedGrass"]
    readonly property int fieldStyle: Math.max(0, fieldStyles.indexOf(bridge.toolbar.fieldStyle || "dark"))
    readonly property bool showLabels: !!bridge.toolbar.alwaysShowLabels
    property bool focusMode: false
    // 0 follows Windows, 1 light, 2 dark.
    property int appearance: dark ? 2 : 1
    property real navigatorWidth: Theme.navigatorWidth
    property real inspectorWidth: Theme.inspectorWidth
    property real timelineHeight: Theme.timelineHeight
    readonly property Item canvasItem: canvas
    readonly property Item timelineItem: timelinePanel.timeline

    width: 1440
    height: 960
    minimumWidth: 1024
    minimumHeight: 720
    visible: true
    color: Theme.window
    title: bridge.title + " — Fieldwork"

    function applyAppearance() {
        Theme.dark = appearance === 0 ? Application.styleHints.colorScheme === Qt.ColorScheme.Dark : appearance === 2
    }
    onAppearanceChanged: applyAppearance()
    Component.onCompleted: applyAppearance()
    Connections {
        target: Application.styleHints
        function onColorSchemeChanged() { root.applyAppearance() }
    }

    // Pane sizes fitted to the window, as the Mac's EditorPaneSizes.fitted(to:).
    readonly property real fittedInspector: Math.min(inspectorWidth, Math.max(240, width - 420 - 160 - 2 * Theme.divider))
    readonly property real fittedNavigator: Math.min(navigatorWidth, Math.max(160, width - 420 - fittedInspector - 2 * Theme.divider))
    readonly property real fittedTimeline: Math.min(timelineHeight, Math.max(170, height - Theme.toolbarHeight - 360 - Theme.divider))

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ToolbarView {
            Layout.fillWidth: true
            bridge: root.bridge
            canvas: canvas
            appearance: root.appearance
            onAppearancePicked: value => root.appearance = value
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            NavigatorView {
                visible: !root.focusMode
                Layout.fillHeight: true
                Layout.preferredWidth: root.fittedNavigator
                bridge: root.bridge
            }
            FwSplitter {
                visible: !root.focusMode
                Layout.fillHeight: true
                title: "Sets panel width"
                value: root.fittedNavigator
                minimum: 160
                maximum: Math.min(320, Math.max(160, root.width - root.fittedInspector - 428))
                onMoved: v => root.navigatorWidth = v
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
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
                    Accessible.name: "Field, " + caption.text + ", " + root.bridge.performerCount + " performers, "
                                     + root.bridge.selectionCount + " selected"
                }
                // The canvas caption: the set and its place in the music, or the move while between sets.
                Rectangle {
                    x: Theme.panelInset
                    y: Theme.panelInset
                    width: caption.implicitWidth + 12
                    height: caption.implicitHeight + 6
                    radius: 6
                    color: Qt.rgba(0, 0, 0, canvas.fieldStyle === 2 ? 0.7 : 0.35)
                    Text {
                        id: caption
                        anchors.centerIn: parent
                        readonly property var set: root.bridge.sets[root.bridge.currentSet] || ({ label: "", pulse: 0, seconds: 0 })
                        readonly property bool betweenSets: root.bridge.playing || Math.abs(root.bridge.pulse - set.pulse) > 1e-6
                        text: betweenSets
                              ? root.bridge.moveCountLabel(root.bridge.pulse, 1) + (root.bridge.playing ? "" : " · select a set to edit")
                              : "Set " + set.label + (root.bridge.musicLabel(set.seconds).length > 0 ? " · " + root.bridge.musicLabel(set.seconds) : "")
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        font.weight: Font.DemiBold
                        font.features: Theme.tabular
                        color: Qt.rgba(1, 1, 1, 0.85)
                    }
                }
                CanvasToolCluster {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.m
                    canvas: canvas
                    focusMode: root.focusMode
                    onFocusToggled: root.focusMode = !root.focusMode
                }
            }
            FwSplitter {
                visible: !root.focusMode
                Layout.fillHeight: true
                title: "Inspector width"
                direction: -1
                value: root.fittedInspector
                minimum: 240
                maximum: Math.min(360, Math.max(240, root.width - root.fittedNavigator - 428))
                onMoved: v => root.inspectorWidth = v
            }
            InspectorView {
                visible: !root.focusMode
                Layout.fillHeight: true
                Layout.preferredWidth: root.fittedInspector
                bridge: root.bridge
            }
        }

        FwSplitter {
            visible: !root.focusMode
            vertical: false
            Layout.fillWidth: true
            title: "Timeline height"
            direction: -1
            value: root.fittedTimeline
            minimum: 170
            maximum: Math.min(420, Math.max(170, root.height - 364))
            onMoved: v => root.timelineHeight = v
        }
        TimelinePanel {
            id: timelinePanel
            visible: !root.focusMode
            Layout.fillWidth: true
            Layout.preferredHeight: root.fittedTimeline
            bridge: root.bridge
            onImportAudio: audioDialog.open()
        }
        StatusBarView {
            visible: !root.focusMode
            Layout.fillWidth: true
            bridge: root.bridge
            diagnostics: canvas.stats
        }
    }

    FileDialog {
        id: audioDialog
        title: "Import Audio"
        nameFilters: ["WAV audio (*.wav)"]
        onAccepted: root.bridge.importAudio(selectedFile)
    }

    Shortcut { sequence: "Space"; onActivated: root.bridge.playing = !root.bridge.playing }
    Shortcut { sequences: [StandardKey.Save]; enabled: root.bridge.documentPath.length > 0; onActivated: root.bridge.save() }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: root.bridge.undo() }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; onActivated: root.bridge.redo() }
    Shortcut { sequence: "Right"; onActivated: root.bridge.stepSet(1) }
    Shortcut { sequence: "Left"; onActivated: root.bridge.stepSet(-1) }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: root.focusMode = !root.focusMode }
    Shortcut { sequence: "Ctrl+0"; onActivated: canvas.fit() }
    Shortcut { sequences: ["Ctrl+=", "Ctrl++"]; onActivated: canvas.zoomBy(1.25) }
    Shortcut { sequence: "Ctrl+-"; onActivated: canvas.zoomBy(1 / 1.25) }
}

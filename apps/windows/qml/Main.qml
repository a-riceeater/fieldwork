import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Fieldwork

// The editor window laid out like the Mac's: menus and toolbar in one row; navigator | field |
// inspector over the timeline, with panels floating 6 px from the window edge and each other;
// status bar. One window per open show; closing asks about unsaved changes.
Window {
    id: root
    required property DocumentController document
    required property EditorBridge bridge
    // View preferences live in the shared editor (persisted per user); the canvas follows them.
    readonly property var fieldStyles: ["dark", "grass", "paper", "texturedGrass"]
    readonly property int fieldStyle: Math.max(0, fieldStyles.indexOf(bridge.toolbar.fieldStyle || "dark"))
    readonly property bool showLabels: !!bridge.toolbar.alwaysShowLabels
    // Hide Panels is the shared editor's focus state, so the canvas and the tour see it too.
    readonly property bool focusMode: !!bridge.toolbar.focusesCanvas
    function toggleFocus() { bridge.intent({ type: "focusCanvas", focused: !focusMode }) }
    // Pane sizes are per user (docs/WINDOWS_PLAN.md §11).
    property real navigatorWidth: App.setting("workspace/navigatorWidth", Theme.navigatorWidth)
    property real inspectorWidth: App.setting("workspace/inspectorWidth", Theme.inspectorWidth)
    property real timelineHeight: App.setting("workspace/timelineHeight", Theme.timelineHeight)
    onNavigatorWidthChanged: App.setSetting("workspace/navigatorWidth", navigatorWidth)
    onInspectorWidthChanged: App.setSetting("workspace/inspectorWidth", inspectorWidth)
    onTimelineHeightChanged: App.setSetting("workspace/timelineHeight", timelineHeight)
    readonly property Item canvasItem: canvas
    readonly property Item timelineItem: timelinePanel.timeline

    width: App.setting("workspace/windowWidth", 1440)
    height: App.setting("workspace/windowHeight", 960)
    minimumWidth: 1024
    minimumHeight: 720
    color: Theme.window
    title: document.windowTitle

    // Closing: unsaved changes are saved, discarded or the close is cancelled.
    property bool closeConfirmed: false
    property bool closeAfterSave: false
    onClosing: close => {
        if (!closeConfirmed && document.dirty) {
            close.accepted = false
            raise()
            requestActivate()
            closeDialog.open()
            return
        }
        if (visibility !== Window.FullScreen && visibility !== Window.Maximized) {
            App.setSetting("workspace/windowWidth", width)
            App.setSetting("workspace/windowHeight", height)
        }
        App.windowClosed(root)
    }
    Connections {
        target: root.document
        function onSaveAsRequested() { saveDialog.open() }
        function onSaved() {
            if (root.closeAfterSave) {
                root.closeConfirmed = true
                root.close()
            }
        }
    }
    function showImportReport(importer, report) { importReportDialog.show(importer, report) }
    function showProblem(heading, message) {
        closeAfterSave = false
        App.cancelQuit()
        problemDialog.heading = heading
        problemDialog.message = message
        problemDialog.open()
    }
    function toggleFullScreen() {
        visibility = visibility === Window.FullScreen ? Window.AutomaticVisibility : Window.FullScreen
    }

    // Menus (the Mac's MainMenu). Values are actions for run().
    readonly property var toolState: bridge.toolbar
    readonly property var menus: [
        { title: "File", entries: [
            { text: "New Show…", value: "newShow", shortcut: "Ctrl+N" },
            { text: "Try the Sample Show", value: "sample" },
            { text: "Open…", value: "open", shortcut: "Ctrl+O" },
            { separator: true },
            { caption: true, text: App.recentFiles.length > 0 ? "Open Recent" : "No Recent Shows" }
        ].concat(App.recentFiles.slice(0, 6).map(f => ({ text: App.baseNameOf(f), value: "recent:" + f }))).concat(
            App.recentFiles.length > 0 ? [{ text: "Clear Menu", value: "clearRecent" }] : []).concat([
            { separator: true },
            { text: "Close", value: "close", shortcut: "Ctrl+W" },
            { text: "Save", value: "save", shortcut: "Ctrl+S", enabled: !bridge.readOnlyReason },
            { text: "Save As…", value: "saveAs", shortcut: "Ctrl+Shift+S" },
            { text: "Revert to Saved", value: "revert", enabled: document.canRevert },
            { separator: true },
            { text: "Project Settings…", value: "projectSettings", shortcut: "Ctrl+Alt+," },
            { separator: true },
            { text: "Import Audio…", value: "importAudio", shortcut: "Ctrl+Shift+I" },
            { text: "Export Coordinates…", value: "exportCoordinates", shortcut: "Ctrl+Shift+E" },
            { text: "Settings…", value: "settings", shortcut: "Ctrl+," },
            { separator: true },
            { text: "Exit", value: "quit", shortcut: "Ctrl+Q" }
        ]) },
        { title: "Edit", entries: [
            { text: bridge.undoName ? "Undo " + bridge.undoName : "Undo", value: "undo", shortcut: "Ctrl+Z", enabled: !!toolState.canUndo },
            { text: bridge.redoName ? "Redo " + bridge.redoName : "Redo", value: "redo", shortcut: "Ctrl+Y", enabled: !!toolState.canRedo },
            { separator: true },
            { text: "Select All", value: "selectAll", shortcut: "Ctrl+A" },
            { text: "Deselect All", value: "clearSelection", shortcut: "Ctrl+Shift+A" }
        ] },
        { title: "Drill", entries: [
            { text: "Select", value: "tool:select", shortcut: "Ctrl+Alt+1", checked: toolState.tool === "select" },
            { text: "Line", value: "tool:line", shortcut: "Ctrl+Alt+2", checked: toolState.tool === "line" },
            { text: "Arc", value: "tool:arc", shortcut: "Ctrl+Alt+3", checked: toolState.tool === "arc" },
            { text: "Text", value: "tool:text", shortcut: "Ctrl+Alt+4", checked: toolState.tool === "text" },
            { text: "Curve", value: "tool:curve", shortcut: "Ctrl+Alt+5", checked: toolState.tool === "curve" },
            { separator: true },
            { text: "Place All Unplaced", value: "placeUnplaced" },
            { text: "Arrange Selection in a Line", value: "shape:line", enabled: bridge.selectionCount > 1 },
            { text: "Arrange Selection in an Arc", value: "shape:arc", enabled: bridge.selectionCount > 1 },
            { text: "Arrange Selection in a Block", value: "shape:block", enabled: bridge.selectionCount > 1 },
            { text: "Arrange Selection in a Circle", value: "shape:circle", enabled: bridge.selectionCount > 1 },
            { separator: true },
            { text: "Add 16-Count Set", value: "addSet16", shortcut: "Ctrl+Enter" },
            { text: "Add 8-Count Set", value: "addSet8", shortcut: "Ctrl+Alt+Enter" },
            { text: "Draw Next Set", value: "drawNextSet", shortcut: "Ctrl+Shift+D" },
            { text: "Delete Set", value: "deleteSet", shortcut: "Ctrl+Shift+Backspace", enabled: bridge.sets.length > 1 },
            { text: "Split Move at Playhead", value: "splitMoveAtPlayhead" },
            { text: "Add Note", value: "addNote", shortcut: "Ctrl+Alt+N" },
            { separator: true },
            { text: "Previous Set", value: "previousSet", shortcut: "Ctrl+[" },
            { text: "Next Set", value: "nextSet", shortcut: "Ctrl+]" },
            { text: "Snap to Grid", value: "snap", shortcut: "Ctrl+G", checked: !!toolState.snapEnabled }
        ] },
        { title: "View", entries: [
            { text: "Fit Field", value: "fit", shortcut: "Ctrl+0" },
            { text: "Fit Selection", value: "fitSelection", shortcut: "Ctrl+Alt+0", enabled: bridge.selectionCount > 0 },
            { text: "Zoom In", value: "zoomIn", shortcut: "Ctrl+=" },
            { text: "Zoom Out", value: "zoomOut", shortcut: "Ctrl+-" },
            { separator: true },
            { text: "Draw Everyone as Circles", value: "circles", shortcut: "Ctrl+Alt+O", checked: !!toolState.circlesOnly },
            { text: "Always Show Performer Labels", value: "labels", checked: !!toolState.alwaysShowLabels },
            { separator: true },
            { caption: true, text: "Field Style" }
        ].concat(["Default", "Grass", "Textured Grass", "Paper"].map((t, i) => {
            const v = [0, 1, 3, 2][i]
            return { text: t, value: "fieldStyle:" + v, checked: root.fieldStyle === v }
        })).concat([
            { caption: true, text: "Appearance" }
        ]).concat(["System", "Light", "Dark"].map((t, i) => ({ text: t, value: "appearance:" + i, checked: App.appearance === i }))).concat([
            { separator: true },
            { text: root.focusMode ? "Show Panels" : "Hide Panels", value: "focus", shortcut: "Ctrl+Shift+F" },
            { text: root.visibility === Window.FullScreen ? "Exit Full Screen" : "Full Screen", value: "fullScreen", shortcut: "F11" }
        ]) },
        { title: "Playback", entries: [
            { text: bridge.playing ? "Pause" : "Play", value: "play", shortcut: "Space" },
            { text: "Go to Start", value: "start", shortcut: "Home" },
            { text: "Whole Counts Only", value: "countsOnly" }
        ] },
        { title: "Window", entries: [
            { text: "Welcome to Fieldwork", value: "welcome", shortcut: "Ctrl+Shift+1" }
        ] },
        { title: "Help", entries: [
            { text: "Getting Started", value: "tour" }
        ] }
    ]

    function run(action) {
        const text = String(action)
        const colon = text.indexOf(":")
        const name = colon < 0 ? text : text.slice(0, colon)
        const arg = colon < 0 ? "" : text.slice(colon + 1)
        switch (name) {
        case "newShow": App.showWelcome(true); break
        case "sample": App.openSample(); break
        case "open": openDialog.open(); break
        case "recent": App.openPath(arg); break
        case "clearRecent": App.clearRecentFiles(); break
        case "close": root.close(); break
        case "save": document.save(); break
        case "saveAs": saveDialog.open(); break
        case "revert": revertDialog.open(); break
        case "importAudio": audioDialog.open(); break
        case "settings": settingsDialog.open(); break
        case "projectSettings": projectSettingsDialog.open(); break
        case "exportCoordinates": exportDialog.open(); break
        case "quit": App.quit(); break
        case "undo": bridge.undo(); break
        case "redo": bridge.redo(); break
        case "selectAll": case "clearSelection": case "placeUnplaced": case "drawNextSet": case "deleteSet":
        case "splitMoveAtPlayhead": case "addNote": case "countsOnly":
            bridge.intent({ type: name }); break
        case "tool": bridge.intent({ type: "tool", tool: arg }); break
        case "shape": bridge.intent({ type: "placeSelection", shape: arg }); break
        case "addSet16": bridge.intent({ type: "addSet", counts: 16 }); break
        case "addSet8": bridge.intent({ type: "addSet", counts: 8 }); break
        case "previousSet": bridge.stepSet(-1); break
        case "nextSet": bridge.stepSet(1); break
        case "snap": bridge.intent({ type: "snap", enabled: !toolState.snapEnabled }); break
        case "fit": canvas.command("fitField"); break
        case "fitSelection": canvas.command("fitSelection"); break
        case "zoomIn": canvas.command("zoomIn"); break
        case "zoomOut": canvas.command("zoomOut"); break
        case "circles": bridge.intent({ type: "preference", key: "circlesOnly", value: !toolState.circlesOnly }); break
        case "labels": bridge.intent({ type: "preference", key: "alwaysShowLabels", value: !toolState.alwaysShowLabels }); break
        case "fieldStyle": bridge.intent({ type: "fieldStyle", style: fieldStyles[Number(arg)] }); break
        case "appearance": App.appearance = Number(arg); break
        case "focus": toggleFocus(); break
        case "fullScreen": toggleFullScreen(); break
        case "play": bridge.playing = !bridge.playing; break
        case "start": bridge.seekSeconds(0); break
        case "welcome": App.showWelcome(); break
        case "tour": bridge.intent({ type: "restartTour" }); break
        }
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
            menus: root.menus
            documentName: root.document.displayName
            onMenuPicked: value => root.run(value)
        }

        FwBanner {
            Layout.fillWidth: true
            text: root.bridge.recoveredBanner
            iconName: "warning"
            actionText: "Save…"
            onAction: root.document.save()
            onDismissed: root.bridge.intent({ type: "dismissRecovered" })
        }
        FwBanner {
            Layout.fillWidth: true
            text: root.bridge.readOnlyReason.length > 0 ? root.bridge.readOnlyReason + " Changes can be saved as a copy." : ""
            iconName: "warning"
            dismissable: false
            actionText: "Save As…"
            onAction: saveDialog.open()
        }
        // A background arrangement runs; its result applies only if nothing changed meanwhile.
        FwBanner {
            Layout.fillWidth: true
            text: root.bridge.arranging ? "Arranging performers…" : ""
            iconName: "sparkle"
            dismissable: false
            actionText: "Cancel"
            onAction: root.bridge.intent({ type: "cancelArrangement" })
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
                id: canvasArea
                objectName: "tour.canvas.field"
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
                    // Narrator reads the summary and each performer from platform/CanvasAccessibility;
                    // the role marks the canvas as an element for its parent's child list.
                    Accessible.role: Accessible.Canvas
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
                CanvasBars {
                    anchors.fill: parent
                    bridge: root.bridge
                    canvas: canvas
                }
                // With the panels hidden: play and scrub, fading like video controls while playing.
                FocusPlaybackBar {
                    id: focusBar
                    property bool shown: true
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.m
                    bridge: root.bridge
                    visible: opacity > 0
                    opacity: root.focusMode && !root.bridge.toolbar.drafting && shown ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.motion * 2 } }
                    function reveal() {
                        shown = true
                        hideTimer.restart()
                    }
                    onHeldChanged: reveal()
                    Connections {
                        target: root.bridge
                        function onPlayingChanged() { focusBar.reveal() }
                    }
                    Timer {
                        id: hideTimer
                        interval: 2500
                        onTriggered: if (root.bridge.playing && !focusBar.held) focusBar.shown = false
                    }
                }
                HoverHandler {
                    onPointChanged: focusBar.reveal()
                }
                CanvasToolCluster {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.m
                    canvas: canvas
                    focusMode: root.focusMode
                    onFocusToggled: root.toggleFocus()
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
            saveState: root.document.saveState
            diagnostics: canvas.stats
        }
    }

    EditorPrompts { bridge: root.bridge }
    CoachMark {
        anchors.fill: parent
        z: 10
        bridge: root.bridge
        root: root.contentItem
    }

    FileDialog {
        id: audioDialog
        title: "Import Audio"
        nameFilters: ["Audio (*.wav *.mp3)", "WAV audio (*.wav)", "MP3 audio (*.mp3)"]
        onAccepted: root.bridge.importAudio(selectedFile)
    }

    FileDialog {
        id: saveDialog
        title: "Save Show"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "fieldwork"
        nameFilters: ["Fieldwork shows (*.fieldwork)"]
        selectedFile: root.document.suggestedSaveUrl()
        onAccepted: root.document.saveAs(selectedFile)
        onRejected: {
            root.closeAfterSave = false
            App.cancelQuit()
        }
    }
    FileDialog {
        id: openDialog
        title: "Open Show"
        nameFilters: ["Shows and drills (*.fieldwork *.3du)", "Fieldwork shows (*.fieldwork)", "Drills to import (*.3du)"]
        onAccepted: App.open(selectedFile)
    }

    FwDialog {
        id: closeDialog
        heading: "Do you want to save the changes made to “" + root.document.displayName + "”?"
        message: "Your changes will be lost if you don't save them."
        buttons: [{ text: "Don't Save" }, { text: "Cancel", cancel: true }, { text: "Save", prominent: true }]
        onChosen: index => {
            if (index === 0) {
                root.closeConfirmed = true
                root.close()
            } else if (index === 1) {
                App.cancelQuit()
            } else {
                root.closeAfterSave = true
                root.document.save()
            }
        }
    }
    FwDialog {
        id: revertDialog
        heading: "Revert “" + root.document.displayName + "” to the last saved version?"
        message: "Your current changes will be lost."
        buttons: [{ text: "Cancel", cancel: true }, { text: "Revert", prominent: true }]
        onChosen: index => { if (index === 1) root.document.revert() }
    }
    FwDialog {
        id: problemDialog
        buttons: [{ text: "OK", prominent: true, cancel: true }]
    }
    SettingsDialog {
        id: settingsDialog
        bridge: root.bridge
    }
    ProjectSettingsDialog {
        id: projectSettingsDialog
        bridge: root.bridge
    }
    ExportDialog {
        id: exportDialog
        bridge: root.bridge
        // Beside the show ("Halftime coordinates.pdf"), or in Documents while it is untitled.
        suggestedFile: String(root.document.suggestedSaveUrl()).replace(/\.fieldwork$/i, "") + " coordinates.pdf"
    }
    ImportReportDialog { id: importReportDialog }

    Shortcut { sequence: "Space"; onActivated: root.run("play") }
    Shortcut { sequence: "Home"; onActivated: root.run("start") }
    Shortcut { sequences: [StandardKey.New]; onActivated: root.run("newShow") }
    Shortcut { sequences: [StandardKey.Open]; onActivated: root.run("open") }
    Shortcut { sequences: [StandardKey.Save]; onActivated: root.run("save") }
    Shortcut { sequence: "Ctrl+Shift+S"; onActivated: root.run("saveAs") }
    Shortcut { sequence: "Ctrl+W"; onActivated: root.run("close") }
    Shortcut { sequence: "Ctrl+Q"; context: Qt.ApplicationShortcut; onActivated: root.run("quit") }
    Shortcut { sequence: "Ctrl+,"; onActivated: root.run("settings") }
    Shortcut { sequence: "Ctrl+Shift+I"; onActivated: root.run("importAudio") }
    Shortcut { sequence: "Ctrl+Alt+,"; onActivated: root.run("projectSettings") }
    Shortcut { sequence: "Ctrl+Shift+E"; onActivated: root.run("exportCoordinates") }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: root.run("undo") }
    Shortcut { sequences: [StandardKey.Redo, "Ctrl+Shift+Z"]; onActivated: root.run("redo") }
    Shortcut { sequence: "Ctrl+A"; onActivated: root.run("selectAll") }
    Shortcut { sequence: "Ctrl+Shift+A"; onActivated: root.run("clearSelection") }
    Shortcut { sequence: "Ctrl+Alt+1"; onActivated: root.run("tool:select") }
    Shortcut { sequence: "Ctrl+Alt+2"; onActivated: root.run("tool:line") }
    Shortcut { sequence: "Ctrl+Alt+3"; onActivated: root.run("tool:arc") }
    Shortcut { sequence: "Ctrl+Alt+4"; onActivated: root.run("tool:text") }
    Shortcut { sequence: "Ctrl+Alt+5"; onActivated: root.run("tool:curve") }
    Shortcut { sequences: ["Ctrl+Return", "Ctrl+Enter"]; onActivated: root.run("addSet16") }
    Shortcut { sequences: ["Ctrl+Alt+Return", "Ctrl+Alt+Enter"]; onActivated: root.run("addSet8") }
    Shortcut { sequence: "Ctrl+Shift+D"; onActivated: root.run("drawNextSet") }
    Shortcut { sequence: "Ctrl+Shift+Backspace"; onActivated: root.run("deleteSet") }
    Shortcut { sequence: "Ctrl+Alt+N"; onActivated: root.run("addNote") }
    Shortcut { sequence: "Ctrl+["; onActivated: root.run("previousSet") }
    Shortcut { sequence: "Ctrl+]"; onActivated: root.run("nextSet") }
    Shortcut { sequence: "Ctrl+G"; onActivated: root.run("snap") }
    Shortcut { sequence: "Ctrl+Alt+O"; onActivated: root.run("circles") }
    Shortcut { sequence: "Ctrl+Shift+1"; onActivated: root.run("welcome") }
    Shortcut { sequence: "F11"; onActivated: root.run("fullScreen") }
    Shortcut { sequence: "Right"; onActivated: root.bridge.stepSet(1) }
    Shortcut { sequence: "Left"; onActivated: root.bridge.stepSet(-1) }
    Shortcut { sequence: "Ctrl+Shift+F"; onActivated: root.run("focus") }
    Shortcut { sequence: "Ctrl+0"; onActivated: root.run("fit") }
    Shortcut { sequence: "Ctrl+Alt+0"; onActivated: root.run("fitSelection") }
    Shortcut { sequences: ["Ctrl+=", "Ctrl++"]; onActivated: root.run("zoomIn") }
    Shortcut { sequence: "Ctrl+-"; onActivated: root.run("zoomOut") }
}

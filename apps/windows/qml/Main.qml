import QtQuick
import Fieldwork

Window {
    id: root
    required property EditorBridge bridge
    property bool dark: true
    property int fieldStyle: 0
    property bool showLabels: false
    readonly property Item canvasItem: canvas
    readonly property Item timelineItem: timeline

    width: 1440
    height: 900
    visible: true
    color: dark ? "#111318" : "#E8EBF0"
    title: bridge.title + " — Fieldwork"

    FieldCanvas {
        id: canvas
        objectName: "canvas"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: timeline.top
        bridge: root.bridge
        dark: root.dark
        fieldStyle: root.fieldStyle
        showLabels: root.showLabels
        focus: true
    }

    Timeline {
        id: timeline
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        height: 120
        bridge: root.bridge
        dark: root.dark
    }

    Text {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 6
        color: root.dark ? "#9AA3B5" : "#5A6070"
        font.pixelSize: 11
        font.features: { "tnum": 1 }
        text: "Set " + (root.bridge.currentSet + 1) + " · " + root.bridge.secondsLabel(root.bridge.seconds) + " · " + canvas.stats
    }

    Shortcut { sequence: "Space"; onActivated: root.bridge.playing = !root.bridge.playing }
    Shortcut { sequences: [StandardKey.Undo]; onActivated: root.bridge.undo() }
    Shortcut { sequences: [StandardKey.Redo]; onActivated: root.bridge.redo() }
    Shortcut { sequence: "Right"; onActivated: root.bridge.currentSet = root.bridge.currentSet + 1 }
    Shortcut { sequence: "Left"; onActivated: root.bridge.currentSet = root.bridge.currentSet - 1 }
    Shortcut { sequence: "1"; onActivated: root.fieldStyle = 0 }
    Shortcut { sequence: "2"; onActivated: root.fieldStyle = 1 }
    Shortcut { sequence: "3"; onActivated: root.fieldStyle = 2 }
    Shortcut { sequence: "L"; onActivated: root.showLabels = !root.showLabels }
    Shortcut { sequence: "D"; onActivated: root.dark = !root.dark }
    Shortcut { sequence: "Ctrl+0"; onActivated: canvas.fit() }
}

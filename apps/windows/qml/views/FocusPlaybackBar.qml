import QtQuick
import QtQuick.Layouts

// Play and scrub with the panels hidden (the Mac's FocusPlaybackBar). `held` is true while the
// pointer is over it or scrubbing, so the window's auto-hide leaves it up.
FwGlass {
    id: bar
    required property var bridge
    readonly property bool held: hover.hovered || scrub.pressed
    readonly property real duration: Math.max(bridge.durationSeconds, 0.001)
    padding: 6
    spacing: Theme.m
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Playback"
    HoverHandler { id: hover }

    FwIconButton {
        anchors.verticalCenter: parent.verticalCenter
        size: 28
        iconName: bar.bridge.playing ? "pause" : "play"
        tip: bar.bridge.playing ? "Pause (Space)" : "Play (Space)"
        Accessible.name: bar.bridge.playing ? "Pause" : "Play"
        onClicked: bar.bridge.intent({ type: "togglePlay" })
    }
    Item {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: 300
        height: 18
        readonly property real progress: Math.min(Math.max(bar.bridge.seconds / bar.duration, 0), 1)
        Accessible.role: Accessible.Slider
        Accessible.name: "Playback position"
        Accessible.description: bar.bridge.clockLabel(bar.bridge.seconds)
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Theme.primary(0.15) }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width * track.progress; height: 4; radius: 2; color: Theme.accent }
        Rectangle {
            readonly property real d: scrub.pressed ? 14 : 10
            anchors.verticalCenter: parent.verticalCenter
            x: track.width * track.progress - d / 2
            width: d
            height: d
            radius: d / 2
            color: "white"
            Behavior on width { NumberAnimation { duration: Theme.animate(120) } }
        }
        MouseArea {
            id: scrub
            anchors.fill: parent
            function seek(x) { bar.bridge.seekSeconds(Math.min(Math.max(x / Math.max(width, 1), 0), 1) * bar.duration) }
            onPressed: mouse => seek(mouse.x)
            onPositionChanged: mouse => { if (pressed) seek(mouse.x) }
        }
    }
    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: bar.bridge.clockLabel(Math.max(bar.bridge.seconds, 0)) + " / " + bar.bridge.clockLabel(bar.duration)
        font.family: Theme.family
        font.pixelSize: Theme.label
        font.features: Theme.tabular
        color: Theme.textSecondary
    }
    Item { width: 4; height: 1 }
}

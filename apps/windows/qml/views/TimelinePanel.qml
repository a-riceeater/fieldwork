import QtQuick
import QtQuick.Layouts
import Fieldwork

// Transport row over the timeline. Readouts are tabular and update with the playhead.
Rectangle {
    id: panel
    required property var bridge
    property alias timeline: timeline
    property int rateIndex: 2
    readonly property int setIndex: {
        const sets = bridge.sets
        let k = 0
        while (k + 1 < sets.length && sets[k + 1].pulse <= bridge.pulse + 1e-9) ++k
        return k
    }
    color: Theme.panel
    Accessible.role: Accessible.Pane
    Accessible.name: "Timeline"

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            Layout.leftMargin: Theme.space4
            Layout.rightMargin: Theme.space4
            spacing: Theme.space4

            FwIconButton {
                iconName: panel.bridge.playing ? "pause" : "play"
                tip: panel.bridge.playing ? "Pause (Space)" : "Play (Space)"
                onClicked: panel.bridge.playing = !panel.bridge.playing
            }
            Text {
                text: panel.bridge.secondsLabel(panel.bridge.seconds) + " / " + panel.bridge.secondsLabel(panel.bridge.durationSeconds)
                font.family: Theme.family; font.pixelSize: Theme.body; font.features: Theme.tabular
                color: Theme.textPrimary
                Accessible.role: Accessible.StaticText
                Accessible.name: "Playback position " + text
            }
            Text {
                readonly property var sets: panel.bridge.sets
                readonly property var from: sets[panel.setIndex] || ({ pulse: 0, label: "" })
                readonly property var to: sets[panel.setIndex + 1]
                text: to ? "Set " + from.label + " → " + to.label + " · count " + Math.floor(panel.bridge.pulse - from.pulse + 1) + " of " + Math.round(to.pulse - from.pulse)
                         : "Set " + from.label
                font.family: Theme.family; font.pixelSize: Theme.body; font.features: Theme.tabular
                color: Theme.textSecondary
            }
            Item { Layout.fillWidth: true }
            Text { text: "Rate"; font.family: Theme.family; font.pixelSize: Theme.label; color: Theme.textSecondary }
            FwSegmented {
                title: "Playback rate"
                size: Theme.controlDense
                currentIndex: panel.rateIndex
                onActivated: index => panel.rateIndex = index
                segments: [{ text: "0.5×" }, { text: "0.75×" }, { text: "1×" }]
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.divider }
        Timeline {
            id: timeline
            Layout.fillWidth: true
            Layout.fillHeight: true
            bridge: panel.bridge
            dark: Theme.dark
            Accessible.role: Accessible.Slider
            Accessible.name: "Timeline, " + panel.bridge.sets.length + " sets. Click to move the playhead."
        }
    }
}

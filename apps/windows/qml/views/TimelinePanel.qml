import QtQuick
import QtQuick.Layouts
import Fieldwork

// Transport, alignment controls and the timeline lanes on an opaque floating panel (the Mac's
// TimelinePanel).
FwPanel {
    id: panel
    required property var bridge
    property alias timeline: lanes
    readonly property bool wholeCounts: !!bridge.toolbar.wholeCountsOnly
    opaque: true
    Accessible.role: Accessible.Pane
    Accessible.name: "Timeline"

    signal importAudio()
    readonly property var rates: [{ value: 0.5, title: "0.5×" }, { value: 0.75, title: "0.75×" }, { value: 1, title: "1×" }]
    readonly property var alignSet: bridge.sets[bridge.inspector.alignSet || 0] || ({ label: "" })

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s
            Layout.rightMargin: Theme.s
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            spacing: Theme.m

            FwGlass {
                padding: 4
                spacing: 2
                FwIconButton { size: 24; round: true; iconName: "backwardEnd"; iconSize: 13; tip: "Previous set"; onClicked: panel.bridge.stepSet(-1) }
                Item {
                    objectName: "tour.transport.play"
                    width: 24
                    height: 24
                    Accessible.role: Accessible.Button
                    Accessible.name: panel.bridge.playing ? "Pause" : "Play"
                    Accessible.description: "Space"
                    Accessible.onPressAction: panel.bridge.playing = !panel.bridge.playing
                    Rectangle {
                        anchors.fill: parent
                        radius: 12
                        color: playArea.pressed ? Qt.darker(Theme.accent, 1.15) : Theme.accent
                    }
                    Icon { anchors.centerIn: parent; name: panel.bridge.playing ? "pause" : "play"; size: 11; color: Theme.onAccent }
                    MouseArea { id: playArea; anchors.fill: parent; hoverEnabled: true; onClicked: panel.bridge.playing = !panel.bridge.playing }
                    FwToolTip { text: panel.bridge.playing ? "Pause (Space)" : "Play (Space)"; visible: playArea.containsMouse }
                }
                FwIconButton { size: 24; round: true; iconName: "forwardEnd"; iconSize: 13; tip: "Next set"; onClicked: panel.bridge.stepSet(1) }
                FwIconButton { size: 24; round: true; iconName: "scissors"; iconSize: 14; enabled: !!panel.bridge.inspector.playheadSplit && panel.bridge.editable; tip: "Pause between two sets to split the move there"; onClicked: panel.bridge.intent({ type: "splitMoveAtPlayhead" }) }
                FwMenuButton {
                    text: (panel.rates.find(r => Math.abs(r.value - panel.bridge.rate) < 1e-6) || panel.rates[2]).title
                    bold: true
                    tip: "Playback rate and settings (rate does not change pins or timing)"
                    implicitHeight: 24
                    entries: panel.rates.map(r => ({ text: r.title, value: r.value, checked: Math.abs(r.value - panel.bridge.rate) < 1e-6 }))
                             .concat([{ separator: true }, { text: "Whole Counts Only", value: "whole", checked: panel.wholeCounts },
                                      { caption: true, text: "Hide fractional counts and snap to the nearest count when pausing." }])
                    onPicked: value => {
                        if (value === "whole") panel.bridge.intent({ type: "preference", key: "wholeCountsOnly", value: !panel.wholeCounts })
                        else panel.bridge.rate = value
                    }
                }
            }

            // Readout: the playhead time, its place in the music and in the move.
            FwTextField {
                id: timeField
                implicitWidth: 96
                implicitHeight: 24
                horizontalAlignment: TextInput.AlignHCenter
                font.pixelSize: Theme.body
                font.weight: Font.Medium
                text: panel.bridge.clockLabel(panel.bridge.seconds)
                Accessible.name: "Playhead time"
                onEditingFinished: {
                    const m = text.trim().match(/^(-)?(?:(\d+):)?(\d+(?:\.\d+)?)$/)
                    if (m) panel.bridge.seekSeconds((m[1] ? -1 : 1) * ((m[2] ? Number(m[2]) * 60 : 0) + Number(m[3])))
                    text = Qt.binding(() => panel.bridge.clockLabel(panel.bridge.seconds))
                }
                FwToolTip { text: "Type a time such as 0:12.400 and press Enter"; visible: timeField.hovered && !timeField.activeFocus }
            }
            Text {
                Layout.minimumWidth: 80
                text: panel.bridge.musicLabel(panel.bridge.seconds)
                font.family: Theme.family
                font.pixelSize: Theme.controlText
                font.features: Theme.tabular
                color: Theme.textPrimary
            }
            Text {
                text: panel.bridge.moveCountLabel(panel.bridge.pulse, 2)
                font.family: Theme.family
                font.pixelSize: Theme.controlText
                font.features: Theme.tabular
                color: Theme.textSecondary
            }
            Item { Layout.fillWidth: true }

            RowLayout {
                id: alignPosition
                spacing: Theme.xs
                property var inputs: []
                Repeater {
                    model: ["Measure", "Beat"]
                    delegate: Rectangle {
                        required property string modelData
                        implicitWidth: posRow.implicitWidth + 16
                        implicitHeight: 24
                        radius: Theme.radiusField
                        color: Theme.fieldFill
                        Row {
                            id: posRow
                            anchors.centerIn: parent
                            spacing: 4
                            Text { text: parent.parent.modelData; font.family: Theme.family; font.pixelSize: Theme.controlText; color: Theme.textSecondary }
                            TextInput {
                                width: 30
                                text: "1"
                                activeFocusOnTab: true
                                onActiveFocusChanged: if (activeFocus) selectAll()
                                // The input itself carries the name, so a screen reader reads and sets "Measure".
                                Accessible.name: parent.parent.modelData
                                Component.onCompleted: alignPosition.inputs.push(this)
                                font.family: Theme.family
                                font.pixelSize: Theme.controlText
                                font.features: Theme.tabular
                                color: Theme.textPrimary
                                selectByMouse: true
                                validator: IntValidator { bottom: 0; top: 999 }
                            }
                        }
                    }
                }
            }
            // Pins go wherever the playhead is, between sets included, as on the Mac; only a
            // read-only show refuses them.
            FwButton {
                objectName: "tour.timeline.alignHere"
                text: "Align Here"
                iconName: "pin"
                prominent: true
                enabled: panel.bridge.hasAudio && !panel.bridge.readOnlyReason
                tip: "Pin the measure and beat to the playhead's exact sample"
                onClicked: panel.bridge.intent({ type: "alignHere", measure: Number(alignPosition.inputs[0].text) || 1,
                                                 beat: Number(alignPosition.inputs[1].text) || 1 })
            }
            FwButton {
                text: "Align Set " + panel.alignSet.label + " Here"
                iconName: "flagFill"
                enabled: panel.bridge.hasAudio && !panel.bridge.readOnlyReason
                tip: "Pin the arrival of the set you last chose to the playhead, wherever it is in the music"
                onClicked: panel.bridge.intent({ type: "alignSelectedSetHere" })
            }
        }
        Timeline {
            id: lanes
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.bottomMargin: 4
            bridge: panel.bridge
            dark: Theme.dark
            Accessible.role: Accessible.Slider
            Accessible.name: "Timeline, " + panel.bridge.sets.length + (panel.bridge.sets.length === 1 ? " set, " : " sets, ") + panel.bridge.audioPins
                             + (panel.bridge.audioPins === 1 ? " audio pin" : " audio pins") + ". Click to move the playhead; drag a pin to move it."
            onAnchorMenuRequested: (index, label, x, y) => {
                anchorMenu.anchor = index
                anchorMenu.entries = [{ text: "Remove Anchor " + label, value: "remove", enabled: panel.bridge.editable }]
                anchorMenu.x = x
                anchorMenu.y = y
                anchorMenu.open()
            }
            FwMenu {
                id: anchorMenu
                property int anchor: -1
                onPicked: value => { if (value === "remove") panel.bridge.intent({ type: "removeAnchor", anchor: anchorMenu.anchor }) }
            }

            // Without audio, the waveform lane says what's missing and the two ways forward.
            RowLayout {
                visible: !panel.bridge.hasAudio
                x: Theme.m
                y: 36
                height: Math.max(0, lanes.height - 36 - 44)
                spacing: Theme.s
                Icon { name: "waveform"; size: 14; color: Theme.textSecondary }
                Text {
                    text: "No music yet. Counts follow the tempo."
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    color: Theme.textSecondary
                }
                FwButton { objectName: "tour.timeline.importAudio"; small: true; prominent: true; text: "Import Audio…"; iconName: "waveform"; onClicked: panel.importAudio() }
                FwButton {
                    small: true
                    visible: !panel.bridge.countsMode
                    text: "Continue Without Music"
                    tip: "Continue without music; playback follows the tempo map"
                    onClicked: panel.bridge.intent({ type: "countsOnly" })
                }
            }
        }
    }
}

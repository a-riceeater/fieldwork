import QtQuick
import QtQuick.Layouts

// Context inspector on a floating panel (the Mac's InspectorView): the set, tempo and warnings
// with nothing selected; the selection otherwise. Sections collapse from their titles.
// Every edit is an intent to the shared editor (ABI v2); values come back through the bridge.
FwPanel {
    id: inspector
    required property var bridge
    readonly property var set: bridge.sets[bridge.currentSet] || ({ label: "", pulse: 0, seconds: 0, preset: true, moveCounts: 0, arrivalCount: 0, rehearsalMark: "", measureMarker: "" })
    readonly property bool preset: set.preset === true
    Accessible.role: Accessible.Pane
    Accessible.name: "Inspector"

    function number(v) { return Math.abs(v - Math.round(v)) < 1e-9 ? String(Math.round(v)) : v.toFixed(2) }
    function bpm(v) { return Math.abs(v - Math.round(v)) < 1e-9 ? String(Math.round(v)) : v.toFixed(1) }
    function tempoFact() {
        if (inspector.set.tempoLow === undefined) return ""
        const low = bpm(inspector.set.tempoLow), high = bpm(inspector.set.tempoHigh)
        if (inspector.preset) return "Tempo at this set: " + low + " BPM"
        return low === high ? "This move: " + low + " BPM" : "This move changes tempo: " + low + "–" + high + " BPM"
    }

    Flickable {
        anchors.fill: parent
        contentHeight: column.implicitHeight + 2 * Theme.m
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            x: Theme.m
            y: Theme.m
            width: parent.width - 2 * Theme.m
            spacing: Theme.l

            // Selection
            FwSection {
                visible: inspector.bridge.selectionCount > 0
                title: inspector.bridge.selectionCount === 1 ? "1 performer" : inspector.bridge.selectionCount + " performers"
                iconName: inspector.bridge.selectionCount === 1 ? "person" : "people"
                FwFact { iconName: "person"; text: "Drag on the field to move them; hold Alt to bypass the grid." }
            }

            FwSection {
                visible: inspector.bridge.selectionCount === 0
                title: "Set"
                iconName: "flag"
                FwRow {
                    label: "Label"
                    FwTextField {
                        width: 96
                        text: inspector.set.label
                        enabled: inspector.bridge.editable
                        Accessible.name: "Set label"
                        onEditingFinished: if (text !== inspector.set.label) inspector.bridge.intent({ type: "renameSet", label: text })
                    }
                }
                FwRow {
                    label: "Rehearsal mark"
                    FwTextField {
                        width: 96
                        text: inspector.set.rehearsalMark
                        placeholderText: "None"
                        enabled: inspector.bridge.editable
                        Accessible.name: "Rehearsal mark"
                        onEditingFinished: if (text !== inspector.set.rehearsalMark) inspector.bridge.intent({ type: "setMarkers", rehearsalMark: text })
                    }
                }
                FwRow {
                    label: "Measures"
                    FwTextField {
                        width: 96
                        text: inspector.set.measureMarker
                        enabled: inspector.bridge.editable
                        onEditingFinished: if (text !== inspector.set.measureMarker) inspector.bridge.intent({ type: "setMarkers", measureMarker: text })
                        placeholderText: inspector.bridge.countsMode ? "e.g. 222-223" : inspector.bridge.musicLabel(inspector.set.seconds)
                        Accessible.name: "Measures"
                    }
                }
                FwFact { iconName: "flagCheckered"; text: "Arrives on count " + inspector.number(inspector.set.arrivalCount) }
                FwFact { visible: inspector.preset; iconName: "figure"; text: "Preset · count 0" }
                FwNumberField {
                    visible: !inspector.preset
                    label: "Move counts"
                    places: 0
                    minimum: 1
                    value: inspector.set.moveCounts
                    enabled: inspector.bridge.editable
                    // Committing assigns `value`; bind it back to the set so the editor's answer shows.
                    onCommitted: v => {
                        inspector.bridge.intent({ type: "setMoveCounts", counts: Math.round(v) })
                        value = Qt.binding(() => inspector.set.moveCounts)
                    }
                }
                FwCaption { visible: !inspector.preset; text: "Later sets shift so their moves keep their lengths." }
                RowLayout {
                    id: split
                    visible: !inspector.preset && inspector.set.moveCounts > 1 && Math.abs(inspector.set.moveCounts - Math.round(inspector.set.moveCounts)) < 1e-9
                    property int count: Math.max(1, Math.floor(inspector.set.moveCounts / 2))
                    Layout.fillWidth: true
                    spacing: Theme.s
                    Text {
                        text: "Split at count " + split.count
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        font.features: Theme.tabular
                        color: Theme.textPrimary
                    }
                    FwStepper {
                        title: "Split at count"
                        value: split.count
                        minimum: 1
                        maximum: Math.max(1, Math.round(inspector.set.moveCounts) - 1)
                        onStepped: v => split.count = v
                    }
                    Item { Layout.fillWidth: true }
                    FwMenuButton {
                        text: "Split"
                        enabled: inspector.bridge.editable
                        onPicked: value => inspector.bridge.intent({ type: "splitMove", count: value })
                        tip: "Add a subset partway through this move. Its positions come from the move itself."
                        entries: {
                            const total = Math.round(inspector.set.moveCounts)
                            const at = c => Math.min(Math.max(c, 1), total - 1)
                            return [{ text: "At Count " + split.count, value: split.count }, { separator: true },
                                    { text: "Quarter · Count " + at(Math.floor(total / 4)), value: at(Math.floor(total / 4)) },
                                    { text: "Halfway · Count " + at(Math.floor(total / 2)), value: at(Math.floor(total / 2)) },
                                    { text: "Three Quarters · Count " + at(Math.floor(total * 3 / 4)), value: at(Math.floor(total * 3 / 4)) }]
                        }
                    }
                }
                FwButton {
                    Layout.fillWidth: true
                    text: "Add Note"
                    iconName: "noteAdd"
                    tip: "Add a text box on the field at this set"
                    enabled: inspector.bridge.editable
                    onClicked: inspector.bridge.intent({ type: "addNote" })
                }
            }

            FwSection {
                visible: inspector.bridge.selectionCount === 0
                title: inspector.bridge.countsMode ? "Tempo" : "Music and counts"
                iconName: "metronome"
                FwCaption { text: inspector.number(inspector.bridge.totalPulses) + " counts · " + inspector.bridge.audioPins + " audio pin" + (inspector.bridge.audioPins === 1 ? "" : "s") }
                FwFact { visible: text.length > 0; iconName: "metronome"; text: inspector.tempoFact() }
                FwNumberField {
                    id: tempoField
                    function rebind() { value = Qt.binding(() => inspector.set.tempoLow !== undefined ? inspector.set.tempoLow : 120) }
                    Connections { target: inspector.bridge; function onCurrentSetChanged() { tempoField.rebind() } }
                    label: "Tempo (BPM)"
                    places: 1
                    minimum: 20
                    maximum: 400
                    value: inspector.set.tempoLow !== undefined ? inspector.set.tempoLow : 120
                }
                FwButton {
                    Layout.fillWidth: true
                    text: inspector.bridge.countsMode ? "Set Tempo for This Move" : "Change Tempo"
                    iconName: "metronome"
                    // The measures-mode tempo sheet (a measure range) arrives with the dialogs in W4.
                    enabled: inspector.bridge.editable && inspector.bridge.countsMode && !inspector.preset
                    onClicked: {
                        inspector.bridge.intent({ type: "setMoveTempo", bpm: tempoField.value })
                        tempoField.rebind()
                    }
                }
                FwCaption {
                    visible: inspector.bridge.countsMode
                    text: "Counts only: sets are pages of counts and meters are ignored. With music, pin each page with Align Set Here instead of changing tempo."
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    FwCaption { text: "When tempo changes, preserve" }
                    FwCapsuleTabs {
                        Layout.fillWidth: true
                        title: "When tempo changes, preserve"
                        tabs: ["Audio pins", "Notated tempo"]
                        currentIndex: inspector.bridge.fitMode === "preserveNotatedTempo" ? 1 : 0
                        onActivated: index => inspector.bridge.intent({ type: "fitMode", mode: index === 1 ? "preserveNotatedTempo" : "preserveAudioPins" })
                    }
                }
            }

            // Warnings: one group with its own disclosure, as on the Mac.
            Rectangle {
                id: warnings
                visible: inspector.bridge.selectionCount === 0
                property bool expanded: false
                Layout.fillWidth: true
                implicitHeight: warningsColumn.implicitHeight + 2 * Theme.m
                radius: Theme.radiusGroup
                color: Theme.groupFill
                Accessible.role: Accessible.Grouping
                Accessible.name: "Warnings (" + inspector.bridge.warningCount + ")"
                ColumnLayout {
                    id: warningsColumn
                    x: Theme.m
                    y: Theme.m
                    width: parent.width - 2 * Theme.m
                    spacing: Theme.s
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 20
                        RowLayout {
                            anchors.fill: parent
                            spacing: 6
                            Icon { name: "chevronRight"; size: 12; color: Theme.textSecondary; rotation: warnings.expanded ? 90 : 0; Behavior on rotation { NumberAnimation { duration: Theme.motion } } }
                            Item {
                                implicitWidth: 16
                                implicitHeight: 16
                                Icon { anchors.centerIn: parent; name: "warning"; size: 13; color: inspector.bridge.warningCount > 0 ? Theme.warning : Theme.textSecondary }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: "Warnings"
                                font.family: Theme.family
                                font.pixelSize: Theme.body
                                font.weight: Font.DemiBold
                                color: Theme.textPrimary
                            }
                            FwChip {
                                text: inspector.bridge.warningCount.toLocaleString(Qt.locale("en_US"), "f", 0)
                                fontSize: Theme.label
                                ink: inspector.bridge.warningCount > 0 ? Theme.warning : Theme.textSecondary
                                fill: inspector.bridge.warningCount > 0 ? Theme.warningSoft : Theme.primary(0.14)
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: warnings.expanded = !warnings.expanded }
                    }
                    FwCaption {
                        visible: warnings.expanded
                        text: inspector.bridge.warningCount === 0 ? "No stride, bounds or missing-position warnings."
                            : inspector.bridge.warningCount.toLocaleString(Qt.locale("en_US"), "f", 0) + " stride, bounds or missing-position warnings in this movement."
                    }
                    FwCaption { visible: warnings.expanded; text: "Warnings are design aids, not safety guarantees." }
                }
            }
        }
    }
}

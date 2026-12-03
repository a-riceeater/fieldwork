import QtQuick
import QtQuick.Layouts

// Music and counts (the Mac's TimingInspector). Counts only: this move's tempo. With music and no
// sets or pins yet: meter, march count, tempo and length. Otherwise: a tempo over a measure range.
// Either way, whether tempo changes preserve audio pins or the notated tempo.
FwSection {
    id: timing
    required property var bridge
    required property var set
    property bool preset: false
    property string tempoFact: ""
    property string totalCounts: "0"
    readonly property var info: bridge.context.timing || ({ measures: 0, anchors: 0, configurable: false })
    readonly property bool counts: bridge.countsMode
    readonly property bool editable: bridge.editable
    readonly property string pins: info.anchors + " audio pin" + (info.anchors === 1 ? "" : "s")

    title: counts ? "Tempo" : "Music and counts"
    iconName: "metronome"

    // Field values, reloaded from the show when it changes (the Mac's onAppear and onChange).
    property int numerator: 4
    property int denominator: 4
    property int pulse: 0
    property real bpm: 120
    property int measures: 32
    property int tempoFrom: 1
    property int tempoTo: 1
    property real tempoBPM: 120
    function load() {
        if (info.numerator !== undefined) {
            numerator = info.numerator
            denominator = info.denominator
            measures = info.measures
            if (info.bpm !== undefined) bpm = tempoBPM = info.bpm
        }
        if (counts && set.tempoLow !== undefined) tempoBPM = set.tempoLow
    }
    onInfoChanged: load()
    onSetChanged: if (counts && set.tempoLow !== undefined) tempoBPM = set.tempoLow
    Component.onCompleted: load()

    FwCaption {
        text: timing.counts ? timing.totalCounts + " counts · " + timing.pins
                            : timing.info.measures + " measures · " + (timing.info.meter || "") + " · " + timing.pins
    }
    FwFact { visible: timing.counts && text.length > 0; iconName: "metronome"; text: timing.tempoFact }

    // Tempo (counts only, or a measure range with music).
    FwRow {
        visible: !timing.counts && !timing.info.configurable
        label: "From m" + timing.tempoFrom
        FwStepper { title: "From measure"; value: timing.tempoFrom; minimum: 0; maximum: Math.max(1, timing.info.measures); onStepped: v => { timing.tempoFrom = v; timing.tempoTo = Math.max(timing.tempoTo, v) } }
    }
    FwRow {
        visible: !timing.counts && !timing.info.configurable
        label: "To m" + timing.tempoTo
        FwStepper { title: "To measure"; value: timing.tempoTo; minimum: timing.tempoFrom; maximum: Math.max(timing.tempoFrom, timing.info.measures); onStepped: v => timing.tempoTo = v }
    }
    FwNumberField {
        visible: timing.counts || !timing.info.configurable
        label: "Tempo (BPM)"
        places: 1
        minimum: 20
        maximum: 400
        value: timing.tempoBPM
        onCommitted: v => timing.tempoBPM = v
    }
    FwButton {
        visible: timing.counts
        Layout.fillWidth: true
        iconName: "metronome"
        text: timing.info.configurable ? "Set Tempo" : "Set Tempo for This Move"
        enabled: timing.editable && (timing.info.configurable || !timing.preset)
        onClicked: {
            if (timing.info.configurable)
                timing.bridge.intent({ type: "configureTimeline", numerator: timing.numerator, denominator: timing.denominator, bpm: timing.tempoBPM, measures: timing.info.measures })
            else
                timing.bridge.intent({ type: "setMoveTempo", bpm: timing.tempoBPM })
        }
    }
    FwButton {
        visible: !timing.counts && !timing.info.configurable
        Layout.fillWidth: true
        iconName: "metronome"
        text: "Change Tempo"
        enabled: timing.editable
        onClicked: timing.bridge.intent({ type: "setTempoRange", first: timing.tempoFrom, last: timing.tempoTo, bpm: timing.tempoBPM })
    }
    FwCaption {
        visible: timing.counts
        Layout.fillWidth: true
        text: "Counts only: sets are pages of counts and meters are ignored. With music, pin each page with Align Set Here instead of changing tempo."
    }

    // Meter and tempo, before any sets or pins exist.
    FwRow {
        visible: !timing.counts && timing.info.configurable
        label: "Meter " + timing.numerator + "/" + timing.denominator
        FwStepper { title: "Beats per measure"; value: timing.numerator; minimum: 1; maximum: 15; onStepped: v => timing.numerator = v }
    }
    FwRow {
        visible: !timing.counts && timing.info.configurable
        label: "Note value"
        FwMenuButton {
            text: String(timing.denominator)
            entries: [2, 4, 8, 16].map(v => ({ text: String(v), value: v, checked: v === timing.denominator }))
            onPicked: v => timing.denominator = v
        }
    }
    FwRow {
        visible: !timing.counts && timing.info.configurable
        label: "March count"
        FwMenuButton {
            text: ["Notated beat", "Dotted quarter", "Eighth"][timing.pulse]
            entries: ["Notated beat", "Dotted quarter", "Eighth"].map((t, i) => ({ text: t, value: i, checked: i === timing.pulse }))
            onPicked: v => timing.pulse = v
        }
    }
    FwNumberField {
        visible: !timing.counts && timing.info.configurable
        label: "Tempo (BPM)"
        places: 1
        minimum: 20
        maximum: 400
        value: timing.bpm
        onCommitted: v => timing.bpm = v
    }
    FwRow {
        visible: !timing.counts && timing.info.configurable
        label: timing.measures + " measures"
        FwStepper { title: "Measures"; value: timing.measures; minimum: 1; maximum: 999; onStepped: v => timing.measures = v }
    }
    FwButton {
        visible: !timing.counts && timing.info.configurable
        Layout.fillWidth: true
        iconName: "metronome"
        text: "Set Meter and Tempo"
        enabled: timing.editable
        onClicked: timing.bridge.intent({ type: "configureTimeline", numerator: timing.numerator, denominator: timing.denominator,
                                          bpm: timing.bpm, pulse: timing.pulse, measures: timing.measures })
    }
    FwCaption { visible: !timing.counts && timing.info.configurable; text: "Meter and count pulse are set before sets or pins exist." }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6
        FwCaption { text: "When tempo changes, preserve" }
        FwCapsuleTabs {
            Layout.fillWidth: true
            title: "When tempo changes, preserve"
            tabs: ["Audio pins", "Notated tempo"]
            currentIndex: timing.bridge.fitMode === "preserveNotatedTempo" ? 1 : 0
            onActivated: index => timing.bridge.intent({ type: "fitMode", mode: index === 1 ? "preserveNotatedTempo" : "preserveAudioPins" })
        }
    }
}

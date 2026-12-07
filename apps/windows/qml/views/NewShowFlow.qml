import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Fieldwork

// The New Show flow (the Mac's NewShowFlow): Field, Ensemble, Music and First Sets. Every step
// has defaults, so "Skip for Now" at any point still creates a valid, editable show.
Rectangle {
    id: flow
    signal cancelled()
    signal created(var choices, url audio)

    readonly property var stepNames: ["Field", "Ensemble", "Music", "First Sets"]
    readonly property var catalog: App.catalog
    property int step: 0
    property string title: "Untitled Show"
    property string field: "highSchoolFootball"
    property bool ensembleSkipped: false
    property string countingMode: "measures"
    property int numerator: 4
    property int denominator: 4
    property real bpm: 120
    property int measures: 32
    property int setCount: 1
    property int countsPerSet: 16
    property url audio
    readonly property int performerTotal: {
        let total = 0
        for (let i = 0; i < sections.count; ++i) total += sections.get(i).count
        return total
    }

    function reset() {
        step = 0
        title = "Untitled Show"
        field = "highSchoolFootball"
        ensembleSkipped = false
        countingMode = "measures"
        numerator = 4; denominator = 4; bpm = 120; measures = 32
        setCount = 1; countsPerSet = 16
        audio = ""
        sections.clear()
        for (const s of catalog.defaultSections || []) sections.append({ name: s.name, prefix: s.prefix, count: s.count, custom: false })
    }
    function choices() {
        const list = []
        if (!ensembleSkipped)
            for (let i = 0; i < sections.count; ++i) {
                const s = sections.get(i)
                list.push({ name: s.name, prefix: s.prefix, count: s.count })
            }
        return { title: title.trim(), field: field, sections: list, countingMode: countingMode, numerator: numerator,
                 denominator: denominator, bpm: bpm, measures: measures, setCount: setCount, countsPerSet: countsPerSet }
    }
    function advance() {
        if (step === stepNames.length - 1) created(choices(), audio)
        else step += 1
    }
    function instrumentEntries() {
        const entries = []
        for (const family of catalog.families || []) {
            entries.push({ caption: true, text: family.name })
            for (const i of family.instruments) entries.push({ text: i.name, value: { name: i.name, prefix: i.prefix } })
        }
        entries.push({ separator: true })
        entries.push({ text: "Other…", value: { name: "", prefix: "", custom: true } })
        return entries
    }
    Component.onCompleted: reset()

    color: Theme.window
    ListModel { id: sections }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 18

        // Step indicator.
        RowLayout {
            spacing: 6
            Repeater {
                model: flow.stepNames
                delegate: RowLayout {
                    required property string modelData
                    required property int index
                    spacing: 6
                    Rectangle {
                        width: 20; height: 20; radius: 10
                        color: index <= flow.step ? Theme.control : Theme.fieldFill
                        Text {
                            anchors.centerIn: parent
                            text: index < flow.step ? "✓" : index + 1
                            font.family: Theme.family
                            font.pixelSize: Theme.label
                            font.weight: Font.DemiBold
                            color: index <= flow.step ? Theme.onControl : Theme.textSecondary
                        }
                    }
                    Text {
                        text: modelData
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        font.weight: index === flow.step ? Font.DemiBold : Font.Normal
                        color: index === flow.step ? Theme.textPrimary : Theme.textSecondary
                    }
                    Rectangle {
                        visible: index < flow.stepNames.length - 1
                        width: 28; height: 1
                        color: Theme.separator
                    }
                }
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            currentIndex: flow.step

            // 1. Field.
            ColumnLayout {
                spacing: 14
                Heading { text: "Name your show and pick a field" }
                FwTextField {
                    Layout.preferredWidth: 360
                    implicitHeight: 30
                    font.pixelSize: Theme.body
                    placeholderText: "Show title"
                    text: flow.title
                    onTextChanged: flow.title = text
                    Component.onCompleted: forceActiveFocus()
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 10
                    columnSpacing: 10
                    Repeater {
                        model: flow.catalog.fields || []
                        delegate: Rectangle {
                            id: card
                            required property var modelData
                            readonly property bool chosen: flow.field === modelData.id
                            Layout.fillWidth: true
                            implicitHeight: 118
                            radius: Theme.radiusPanel
                            color: chosen ? Theme.accentSoft : cardArea.containsMouse ? Theme.hover : Theme.groupFill
                            border.width: chosen ? 1.5 : 1
                            border.color: chosen ? Theme.control : Theme.hairline
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modelData.name
                            Accessible.checked: chosen
                            Accessible.onPressAction: flow.field = card.modelData.id
                            Accessible.onToggleAction: flow.field = card.modelData.id
                            FieldThumbnail {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 12
                                height: 66
                                field: card.modelData
                                lineColor: card.chosen ? Theme.control : Theme.textSecondary
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                anchors.margins: 12
                                text: card.modelData.name
                                font.family: Theme.family
                                font.pixelSize: Theme.controlText
                                font.weight: Font.DemiBold
                                color: Theme.textPrimary
                            }
                            MouseArea {
                                id: cardArea
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: flow.field = card.modelData.id
                                onDoubleClicked: flow.advance()
                            }
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }

            // 2. Ensemble.
            ColumnLayout {
                spacing: 10
                Heading { text: "Who is marching?" }
                Hint { text: "Each section gets its own letter, symbol and color. You can change all of this later." }
                ListView {
                    id: sectionList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 4
                    model: sections
                    delegate: Rectangle {
                        id: sectionRow
                        required property int index
                        required property string name
                        required property string prefix
                        required property int count
                        required property bool custom
                        width: sectionList.width
                        height: 36
                        radius: Theme.radiusField
                        color: Theme.groupFill
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 6
                            spacing: 10
                            Rectangle { width: 10; height: 10; radius: 5; color: Theme.sectionColor(sectionRow.index) }
                            FwMenuButton {
                                visible: !sectionRow.custom
                                minimumWidth: 190
                                text: sectionRow.name
                                tip: "Instrument"
                                entries: flow.instrumentEntries()
                                onPicked: value => {
                                    sections.setProperty(sectionRow.index, "custom", !!value.custom)
                                    sections.setProperty(sectionRow.index, "name", value.name)
                                    sections.setProperty(sectionRow.index, "prefix", value.prefix)
                                }
                            }
                            FwTextField {
                                visible: sectionRow.custom
                                Layout.preferredWidth: 190
                                placeholderText: "Section name"
                                text: sectionRow.name
                                onTextChanged: if (text !== sectionRow.name) sections.setProperty(sectionRow.index, "name", text)
                            }
                            Item { Layout.fillWidth: true }
                            Hint { text: "Letter" }
                            FwTextField {
                                Layout.preferredWidth: 44
                                horizontalAlignment: TextInput.AlignHCenter
                                maximumLength: 2
                                text: sectionRow.prefix
                                placeholderText: sectionRow.name.slice(0, 1)
                                Accessible.name: sectionRow.name + " letter"
                                onTextChanged: if (text.toUpperCase() !== sectionRow.prefix) sections.setProperty(sectionRow.index, "prefix", text.toUpperCase())
                            }
                            FwNumberField {
                                Layout.fillWidth: false
                                label: "Count"
                                accessibleName: sectionRow.name + " count"
                                places: 0
                                minimum: 0
                                maximum: 400
                                value: sectionRow.count
                                onCommitted: v => sections.setProperty(sectionRow.index, "count", Math.round(v))
                            }
                            FwIconButton {
                                size: 26
                                iconName: "trash"
                                tip: "Remove " + sectionRow.name
                                onClicked: sections.remove(sectionRow.index)
                            }
                        }
                    }
                }
                RowLayout {
                    FwMenuButton {
                        text: "Add Section"
                        iconName: "plus"
                        entries: flow.instrumentEntries()
                        onPicked: value => {
                            sections.append({ name: value.name, prefix: value.prefix, count: 4, custom: !!value.custom })
                            sectionList.positionViewAtEnd()
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Hint { text: flow.performerTotal + (flow.performerTotal === 1 ? " performer" : " performers") }
                }
            }

            // 3. Music.
            ColumnLayout {
                spacing: 12
                Heading { text: "How is the music counted?" }
                FwCapsuleTabs {
                    Layout.preferredWidth: 300
                    title: "Counting"
                    tabs: ["Follow measures", "Counts only"]
                    currentIndex: flow.countingMode === "counts" ? 1 : 0
                    onActivated: index => flow.countingMode = index === 1 ? "counts" : "measures"
                }
                Hint {
                    text: flow.countingMode === "counts"
                          ? "Sets are placed by counts at one steady tempo. Good for drill without a score."
                          : "Sets line up with measures of the music, so tempo and meter changes carry through."
                }
                ColumnLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 340
                    Layout.maximumWidth: 340
                    spacing: 8
                    FwNumberField {
                        visible: flow.countingMode === "measures"
                        label: "Beats per measure"
                        places: 0; minimum: 1; maximum: 15
                        value: flow.numerator
                        onCommitted: v => flow.numerator = v
                    }
                    FwRow {
                        visible: flow.countingMode === "measures"
                        label: "Beat unit"
                        FwCapsuleTabs {
                            width: 132
                            title: "Beat unit"
                            tabs: ["2", "4", "8"]
                            currentIndex: [2, 4, 8].indexOf(flow.denominator)
                            onActivated: index => flow.denominator = [2, 4, 8][index]
                        }
                    }
                    FwNumberField {
                        label: "Tempo (BPM)"
                        places: 0; minimum: 20; maximum: 400
                        value: flow.bpm
                        onCommitted: v => flow.bpm = v
                    }
                    FwNumberField {
                        visible: flow.countingMode === "measures"
                        label: "Measures"
                        places: 0; minimum: 1; maximum: 999
                        value: flow.measures
                        onCommitted: v => flow.measures = v
                    }
                }
                RowLayout {
                    spacing: 10
                    FwButton {
                        iconName: "waveform"
                        text: flow.audio.toString().length > 0 ? "Change Audio…" : "Add Audio…"
                        onClicked: audioDialog.open()
                    }
                    Hint {
                        text: flow.audio.toString().length > 0 ? decodeURIComponent(flow.audio.toString().split("/").pop())
                                                               : "Optional. You can import music later."
                    }
                    FwIconButton {
                        visible: flow.audio.toString().length > 0
                        size: 22; iconSize: 12; iconName: "close"; tip: "Remove audio"
                        onClicked: flow.audio = ""
                    }
                }
                Item { Layout.fillHeight: true }
            }

            // 4. First sets.
            ColumnLayout {
                spacing: 12
                Heading { text: "Start with some sets" }
                ColumnLayout {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 340
                    Layout.maximumWidth: 340
                    spacing: 8
                    FwNumberField {
                        label: "Sets"
                        places: 0; minimum: 1; maximum: 40
                        value: flow.setCount
                        onCommitted: v => flow.setCount = v
                    }
                    FwNumberField {
                        label: "Counts per move"
                        places: 0; minimum: 1; maximum: 64
                        value: flow.countsPerSet
                        onCommitted: v => flow.countsPerSet = v
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    implicitHeight: summary.implicitHeight + 24
                    radius: Theme.radiusPanel
                    color: Theme.groupFill
                    Text {
                        id: summary
                        anchors.fill: parent
                        anchors.margins: 12
                        wrapMode: Text.Wrap
                        lineHeight: 1.3
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        color: Theme.textSecondary
                        readonly property var fieldInfo: (flow.catalog.fields || []).find(f => f.id === flow.field)
                        text: "“" + (flow.title.trim() || "Untitled Show") + "” on " + (fieldInfo ? fieldInfo.name : "a field") + "\n"
                              + (flow.ensembleSkipped ? "No performers yet" : flow.performerTotal + " performers in " + sections.count + " sections") + "\n"
                              + (flow.countingMode === "counts" ? "Counts only at " + flow.bpm + " BPM"
                                                                 : flow.measures + " measures of " + flow.numerator + "/" + flow.denominator + " at " + flow.bpm + " BPM") + "\n"
                              + flow.setCount + (flow.setCount === 1 ? " set" : " sets")
                              + (flow.setCount > 1 ? ", " + flow.countsPerSet + " counts apart" : "")
                              + (flow.audio.toString().length > 0 ? "\nMusic: " + decodeURIComponent(flow.audio.toString().split("/").pop()) : "")
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }

        // Footer.
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            FwButton { text: "Cancel"; onClicked: flow.cancelled() }
            Item { Layout.fillWidth: true }
            FwButton { visible: flow.step > 0; text: "Back"; onClicked: flow.step -= 1 }
            FwButton {
                visible: flow.step < flow.stepNames.length - 1
                text: "Skip for Now"
                onClicked: {
                    if (flow.step === 1) flow.ensembleSkipped = true
                    flow.advance()
                }
            }
            FwButton {
                prominent: true
                text: flow.step === flow.stepNames.length - 1 ? "Create Show" : "Continue"
                Layout.minimumWidth: 100
                onClicked: {
                    if (flow.step === 1) flow.ensembleSkipped = false
                    flow.advance()
                }
            }
        }
    }

    FileDialog {
        id: audioDialog
        title: "Choose Music"
        nameFilters: ["WAV audio (*.wav)"]
        onAccepted: flow.audio = selectedFile
    }

    component Heading: Text {
        font.family: Theme.family
        font.pixelSize: 20
        font.weight: Font.Bold
        color: Theme.textPrimary
    }
    component Hint: Text {
        wrapMode: Text.Wrap
        font.family: Theme.family
        font.pixelSize: Theme.controlText
        color: Theme.textSecondary
    }
}

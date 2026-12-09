import QtQuick
import QtQuick.Layouts

// Context inspector on a floating panel (the Mac's InspectorView). Nothing selected: the focused
// note, the set, music and counts, and warnings. One performer: the performer, its path and form.
// Several: the group and its forms (the form first when a whole form is selected), then the path.
// Every edit is an intent to the shared editor; the facts come from its context part.
FwPanel {
    id: inspector
    required property var bridge
    readonly property var set: bridge.sets[bridge.currentSet] || ({ label: "", pulse: 0, seconds: 0, preset: true, moveCounts: 0, arrivalCount: 0, rehearsalMark: "", measureMarker: "" })
    readonly property bool preset: set.preset === true
    readonly property var context: bridge.context
    readonly property int selected: bridge.selectionCount
    readonly property bool editable: bridge.editable
    readonly property var forms: context.forms || []
    readonly property bool wholeForm: forms.some(f => f.whole)
    readonly property var symbolNames: ["circle", "cross", "square", "triangle", "diamond", "slash"]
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
    function selectionIndices() { return bridge.selection }
    function setSymbol(symbol) { bridge.intent({ type: "setSymbol", performers: selectionIndices(), symbol: symbol === "" ? null : symbol }) }

    // Symbol choice for the selection; hidden behind a hint while everyone is drawn as circles.
    component SymbolRow: ColumnLayout {
        id: symbolRow
        property var symbols: ({})
        Layout.fillWidth: true
        spacing: 4
        FwCaption { text: "Symbol"; font.weight: Font.DemiBold }
        SymbolPicker {
            selection: symbolRow.symbols.symbol === undefined ? null : symbolRow.symbols.symbol
            sectionSymbol: symbolRow.symbols.sectionSymbol || "circle"
            color: Theme.sectionColor(symbolRow.symbols.colorIndex || 0)
            enabled: inspector.editable && !inspector.bridge.toolbar.circlesOnly
            onPicked: symbol => {
                if (symbolRow.symbols.symbol !== symbol) inspector.setSymbol(symbol)
            }
        }
        FwCaption {
            visible: !!inspector.bridge.toolbar.circlesOnly
            Layout.fillWidth: true
            text: "Turn off View › Draw Everyone as Circles to change symbols."
        }
    }

    component FormSection: FwSection {
        title: "Form"
        iconName: "path"
        visible: inspector.forms.length > 0
        Repeater {
            model: inspector.forms
            delegate: ColumnLayout {
                id: formRow
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: formRow.modelData.summary
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    font.features: Theme.tabular
                    color: Theme.textPrimary
                }
                FwNumberField {
                    visible: !!formRow.modelData.circle
                    label: "Diameter (steps)"
                    places: 2
                    minimum: 0.25
                    value: formRow.modelData.circle ? formRow.modelData.circle.diameter : 0
                    enabled: inspector.editable
                    onCommitted: v => inspector.bridge.intent({ type: "resizeCircle", form: formRow.modelData.index, steps: v })
                }
                FwNumberField {
                    visible: !!formRow.modelData.circle && formRow.modelData.circle.spacing !== null
                    label: "Spacing (steps)"
                    places: 2
                    minimum: 0.25
                    value: formRow.modelData.circle && formRow.modelData.circle.spacing !== null ? formRow.modelData.circle.spacing : 0
                    enabled: inspector.editable
                    onCommitted: v => inspector.bridge.intent({ type: "spaceCircle", form: formRow.modelData.index, steps: v })
                }
                FwNumberField {
                    visible: !!formRow.modelData.circle
                    label: "Center X (m)"
                    places: 2
                    value: formRow.modelData.circle ? formRow.modelData.circle.centerX : 0
                    enabled: inspector.editable
                    onCommitted: v => inspector.bridge.intent({ type: "moveCircle", form: formRow.modelData.index, x: v, y: formRow.modelData.circle.centerY })
                }
                FwNumberField {
                    visible: !!formRow.modelData.circle
                    label: "Center Y (m)"
                    places: 2
                    value: formRow.modelData.circle ? formRow.modelData.circle.centerY : 0
                    enabled: inspector.editable
                    onCommitted: v => inspector.bridge.intent({ type: "moveCircle", form: formRow.modelData.index, x: formRow.modelData.circle.centerX, y: v })
                }
                FwCaption {
                    visible: !!formRow.modelData.circle
                    Layout.fillWidth: true
                    text: "Spacing is the straight-line distance between neighbors. Changing spacing resizes the circle; changing diameter updates spacing."
                }
                FwNumberField {
                    visible: formRow.modelData.bulge !== undefined
                    label: "Bulge (m)"
                    places: 2
                    value: formRow.modelData.bulge !== undefined ? formRow.modelData.bulge : 0
                    enabled: inspector.editable
                    onCommitted: v => inspector.bridge.intent({ type: "arcBulge", form: formRow.modelData.index, bulge: v })
                }
                Row {
                    spacing: Theme.s
                    FwButton { small: true; text: "Reverse Order"; enabled: inspector.editable; onClicked: inspector.bridge.intent({ type: "reverseForm", form: formRow.modelData.index }) }
                    FwButton { small: true; text: "Detach"; enabled: inspector.editable; tip: "Keep positions and edit dots independently"; onClicked: inspector.bridge.intent({ type: "detachForm", form: formRow.modelData.index }) }
                }
            }
        }
        FwCaption {
            Layout.fillWidth: true
            text: "Drag a square grip to reshape; spacing stays equal along the form. Drag the outline or any performer to move the whole form. Double-click a performer to work on it alone; moving it on its own takes it out of the form."
        }
    }

    component GroupSection: FwSection {
        id: groupSection
        readonly property var group: inspector.context.group || ({ count: 0, unplaced: 0, symbols: {} })
        title: group.count + " performers"
        iconName: "people"
        visible: inspector.selected > 1
        Text {
            visible: groupSection.group.bounds !== undefined
            text: groupSection.group.bounds || ""
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            font.features: Theme.tabular
            color: Theme.textPrimary
        }
        FwFact { visible: groupSection.group.unplaced > 0; iconName: "question"; text: groupSection.group.unplaced + " without a position"; color: Theme.warning }
        SymbolRow { symbols: groupSection.group.symbols }
        FwButton {
            visible: !!groupSection.group.canEditCircle
            text: "Edit Circle"
            enabled: inspector.editable
            tip: "Restore diameter, spacing and resize handles for this circle"
            onClicked: inspector.bridge.intent({ type: "editCircle" })
        }
        FwCaption { text: "Arrange"; font.weight: Font.DemiBold }
        ArrangeButtons {
            Layout.fillWidth: true
            bridge: inspector.bridge
            enabled: inspector.editable
        }
        FwCaption {
            Layout.fillWidth: true
            text: "Shapes are placed in label order where the selection is (or at midfield). To draw one yourself, choose Line, Arc or Text in the toolbar and drag on the field."
        }
    }

    component PathSection: FwSection {
        id: pathSection
        readonly property var path: inspector.context.path || null
        property int startLate: path ? path.startLate : 0
        property int arriveEarly: path ? path.arriveEarly : 0
        // Reload from the selection's holds after each change, like the Mac's loadHolds().
        onPathChanged: {
            startLate = path ? path.startLate : 0
            arriveEarly = path ? path.arriveEarly : 0
        }
        title: path ? path.title : ""
        iconName: "path"
        visible: path !== null
        FwCaption { text: pathSection.path ? pathSection.path.summary : "" }
        Repeater {
            model: pathSection.path && pathSection.path.segments ? pathSection.path.segments : []
            delegate: Text {
                required property string modelData
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: modelData
                font.family: Theme.family
                font.pixelSize: Theme.label
                font.features: Theme.tabular
                color: Theme.textPrimary
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "Start late by " + pathSection.startLate + (pathSection.startLate === 1 ? " count" : " counts")
                font.family: Theme.family; font.pixelSize: Theme.controlText; font.features: Theme.tabular; color: Theme.textPrimary
            }
            FwStepper { title: "Start late"; value: pathSection.startLate; minimum: 0; maximum: pathSection.path ? pathSection.path.maxHold : 0; onStepped: v => pathSection.startLate = v }
        }
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "Arrive early by " + pathSection.arriveEarly + (pathSection.arriveEarly === 1 ? " count" : " counts")
                font.family: Theme.family; font.pixelSize: Theme.controlText; font.features: Theme.tabular; color: Theme.textPrimary
            }
            FwStepper { title: "Arrive early"; value: pathSection.arriveEarly; minimum: 0; maximum: pathSection.path ? pathSection.path.maxHold : 0; onStepped: v => pathSection.arriveEarly = v }
        }
        FwButton {
            text: "Apply Holds"
            enabled: inspector.editable
            tip: "Mark time at the start and end of the move. The legs in between keep their shape and are paced into the remaining counts."
            onClicked: inspector.bridge.intent({ type: "setHolds", start: pathSection.startLate, end: pathSection.arriveEarly })
        }
        Row {
            spacing: Theme.s
            FwButton {
                small: true
                text: "Even Out Pace"
                enabled: inspector.editable && !!pathSection.path && pathSection.path.curved > 0
                tip: "Share the moving counts by leg length so the whole path is one step size. Holds keep their counts."
                onClicked: inspector.bridge.intent({ type: "evenPace" })
            }
            FwButton {
                small: true
                text: "Straighten"
                enabled: inspector.editable && !!pathSection.path && pathSection.path.curved > 0
                tip: "Return the selection to one straight line at an even step"
                onClicked: inspector.bridge.intent({ type: "straighten" })
            }
        }
        FwCheck {
            text: "Show every performer's path"
            checked: !!inspector.bridge.toolbar.showsAllPaths
            onToggled: inspector.bridge.intent({ type: "preference", key: "showsAllPaths", value: checked })
        }
        FwCaption {
            Layout.fillWidth: true
            text: "Edits keep each leg's counts. On the field, drag the path to add a waypoint, drag a ring to move it, double-click a ring to remove it, and drag a diamond to curve a leg. Hold Alt to skip snapping."
        }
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

            // The focused field note: typed here, dragged on the field.
            FwSection {
                id: noteSection
                readonly property var note: inspector.context.note || null
                visible: inspector.selected === 0 && note !== null
                title: "Note"
                iconName: "note"
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: Math.max(96, noteEdit.implicitHeight + 12)
                    radius: Theme.radiusField
                    color: Theme.primary(0.07)
                    border.color: noteEdit.activeFocus ? Theme.accent : "transparent"
                    TextEdit {
                        id: noteEdit
                        anchors.fill: parent
                        anchors.margins: 6
                        wrapMode: TextEdit.Wrap
                        readOnly: !inspector.editable
                        selectByMouse: true
                        font.family: Theme.family
                        font.pixelSize: Theme.body
                        color: Theme.textPrimary
                        Accessible.role: Accessible.EditableText
                        Accessible.name: "Note text"
                        property bool syncing: false
                        function load() { syncing = true; text = noteSection.note ? noteSection.note.text : ""; syncing = false }
                        Connections {
                            target: noteSection
                            function onNoteChanged() { if (!noteEdit.activeFocus) noteEdit.load() }
                        }
                        Component.onCompleted: load()
                        // Typing previews on the field; leaving the field commits one edit.
                        onTextChanged: if (!syncing && activeFocus) inspector.bridge.intent({ type: "noteDraft", text: text })
                        onActiveFocusChanged: if (!activeFocus && noteSection.note && text !== noteSection.note.text) inspector.bridge.intent({ type: "editNote", text: text })
                    }
                }
                FwFact {
                    visible: !!noteSection.note && noteEdit.length > noteSection.note.maxLength
                    iconName: "warning"
                    color: Theme.warning
                    text: "Notes are limited to " + (noteSection.note ? noteSection.note.maxLength : 0) + " characters."
                }
                FwCaption { Layout.fillWidth: true; text: "Shown on the field at this set and hidden during playback. Drag the box on the field to move it." }
                RowLayout {
                    Layout.fillWidth: true
                    FwButton {
                        text: "Done"
                        prominent: true
                        onClicked: {
                            if (noteSection.note && noteEdit.text !== noteSection.note.text) inspector.bridge.intent({ type: "editNote", text: noteEdit.text })
                            inspector.bridge.intent({ type: "closeNote" })
                        }
                    }
                    Item { Layout.fillWidth: true }
                    FwButton { text: "Delete Note"; enabled: inspector.editable; onClicked: inspector.bridge.intent({ type: "deleteNote" }) }
                }
            }

            // One performer.
            FwSection {
                id: performerSection
                readonly property var performer: inspector.context.performer || null
                visible: inspector.selected === 1 && performer !== null
                title: performer ? "Performer " + performer.label : ""
                iconName: "person"
                FwCaption { text: performerSection.performer ? performerSection.performer.section : "" }
                SymbolRow { symbols: performerSection.performer ? performerSection.performer.symbols : ({}) }
                readonly property bool placed: !!performer && performer.x !== undefined
                function move(x, y) {
                    inspector.bridge.intent({ type: "setCoordinate", performer: inspector.selectionIndices()[0], x: x, y: y })
                }
                FwNumberField {
                    visible: performerSection.placed; label: "x (m)"; places: 3; enabled: inspector.editable
                    value: performerSection.placed ? performerSection.performer.x : 0
                    onCommitted: v => performerSection.move(v, performerSection.performer.y)
                }
                FwNumberField {
                    visible: performerSection.placed; label: "y (m)"; places: 3; enabled: inspector.editable
                    value: performerSection.placed ? performerSection.performer.y : 0
                    onCommitted: v => performerSection.move(performerSection.performer.x, v)
                }
                FwNumberField {
                    visible: performerSection.placed; label: "x (steps)"; places: 2; enabled: inspector.editable
                    value: performerSection.placed ? performerSection.performer.stepX : 0
                    onCommitted: v => performerSection.move(v * (inspector.context.stepSize || 0.5715), performerSection.performer.y)
                }
                FwNumberField {
                    visible: performerSection.placed; label: "y (steps)"; places: 2; enabled: inspector.editable
                    value: performerSection.placed ? performerSection.performer.stepY : 0
                    onCommitted: v => performerSection.move(performerSection.performer.x, v * (inspector.context.stepSize || 0.5715))
                }
                Text {
                    visible: performerSection.placed
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: performerSection.placed ? performerSection.performer.sideToSide + "\n" + performerSection.performer.frontToBack : ""
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    font.features: Theme.tabular
                    color: Theme.textPrimary
                }
                FwButton {
                    visible: performerSection.placed
                    text: "Clear Position"
                    enabled: inspector.editable
                    onClicked: inspector.bridge.intent({ type: "setUnresolved", performers: inspector.selectionIndices() })
                }
                FwFact { visible: !performerSection.placed; iconName: "question"; color: Theme.warning; text: "No position at this set" }
                FwButton {
                    visible: !performerSection.placed
                    text: "Place at Field Center"
                    enabled: inspector.editable
                    onClicked: performerSection.move(0, 0)
                }
            }

            // Several performers: a whole form selected puts the form first.
            FormSection { visible: inspector.selected > 1 && inspector.wholeForm && inspector.forms.length > 0 }
            GroupSection {}
            FormSection { visible: inspector.selected > 1 && !inspector.wholeForm && inspector.forms.length > 0 }
            PathSection { visible: inspector.selected > 0 && path !== null }
            // One performer: the form comes after its path.
            FormSection { visible: inspector.selected === 1 && inspector.forms.length > 0 }

            FwSection {
                visible: inspector.selected === 0
                title: "Set"
                iconName: "flag"
                FwRow {
                    label: "Label"
                    FwTextField {
                        width: 96
                        text: inspector.set.label
                        enabled: inspector.editable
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
                        enabled: inspector.editable
                        Accessible.name: "Rehearsal mark"
                        onEditingFinished: if (text !== inspector.set.rehearsalMark) inspector.bridge.intent({ type: "setMarkers", rehearsalMark: text })
                    }
                }
                FwRow {
                    label: "Measures"
                    FwTextField {
                        width: 96
                        text: inspector.set.measureMarker
                        enabled: inspector.editable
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
                    enabled: inspector.editable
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
                        enabled: inspector.editable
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
                FwFact {
                    visible: (inspector.context.unresolved || 0) > 0
                    iconName: "question"
                    color: Theme.warning
                    text: (inspector.context.unresolved || 0) + " without a position"
                }
                FwButton {
                    visible: (inspector.context.unresolved || 0) > 0
                    Layout.fillWidth: true
                    text: "Place All on the Field"
                    iconName: "dotsGrid"
                    tip: "Put everyone without a position into blocks by section"
                    enabled: inspector.editable
                    onClicked: inspector.bridge.intent({ type: "placeUnplaced" })
                }
                FwButton {
                    Layout.fillWidth: true
                    text: "Add Note"
                    iconName: "noteAdd"
                    tip: "Add a text box on the field at this set. Click it on the field to edit it here."
                    enabled: inspector.editable
                    onClicked: inspector.bridge.intent({ type: "addNote" })
                }
            }

            TimingSection {
                visible: inspector.selected === 0
                bridge: inspector.bridge
                set: inspector.set
                preset: inspector.preset
                tempoFact: inspector.tempoFact()
                totalCounts: inspector.number(inspector.bridge.totalPulses)
            }

            // Warnings: one group with its own disclosure, remembered per user, as on the Mac.
            Rectangle {
                id: warnings
                visible: inspector.selected === 0
                property bool expanded: String(App.setting("FieldworkWarningsExpanded", false)) === "true"
                readonly property var issues: inspector.context.issues || []
                readonly property int total: inspector.context.issueCount || 0
                Layout.fillWidth: true
                implicitHeight: warningsColumn.implicitHeight + 2 * Theme.m
                radius: Theme.radiusGroup
                color: Theme.groupFill
                Accessible.role: Accessible.Grouping
                Accessible.name: "Warnings (" + total + ")"
                ColumnLayout {
                    id: warningsColumn
                    x: Theme.m
                    y: Theme.m
                    width: parent.width - 2 * Theme.m
                    spacing: Theme.s
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 20
                        function toggle() {
                            warnings.expanded = !warnings.expanded
                            App.setSetting("FieldworkWarningsExpanded", warnings.expanded)
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: (warnings.expanded ? "Collapse " : "Expand ") + "Warnings"
                        Accessible.onPressAction: toggle()
                        RowLayout {
                            anchors.fill: parent
                            spacing: 6
                            Icon { name: "chevronRight"; size: 12; color: Theme.textSecondary; rotation: warnings.expanded ? 90 : 0; Behavior on rotation { NumberAnimation { duration: Theme.motion } } }
                            Item {
                                implicitWidth: 16
                                implicitHeight: 16
                                Icon { anchors.centerIn: parent; name: "warning"; size: 13; color: warnings.total > 0 ? Theme.warning : Theme.textSecondary }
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
                                text: warnings.total.toLocaleString(Qt.locale("en_US"), "f", 0)
                                fontSize: Theme.label
                                ink: warnings.total > 0 ? Theme.warning : Theme.textSecondary
                                fill: warnings.total > 0 ? Theme.warningSoft : Theme.primary(0.14)
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: parent.toggle()
                        }
                    }
                    FwCaption { visible: warnings.expanded && warnings.total === 0; text: "No stride, bounds or missing-position warnings." }
                    Repeater {
                        model: warnings.expanded ? warnings.issues : []
                        delegate: Item {
                            id: issueRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: issueColumn.implicitHeight + 4
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.title + ". " + modelData.message
                            Accessible.onPressAction: inspector.bridge.intent({ type: "jumpToIssue", index: issueRow.modelData.index })
                            Rectangle { anchors.fill: parent; anchors.margins: -2; radius: 6; color: issueMouse.containsMouse ? Theme.hover : "transparent" }
                            ColumnLayout {
                                id: issueColumn
                                width: parent.width
                                spacing: 2
                                Text {
                                    text: issueRow.modelData.title
                                    font.family: Theme.family
                                    font.pixelSize: Theme.label
                                    font.weight: Font.DemiBold
                                    color: Theme.warning
                                }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: issueRow.modelData.message
                                    font.family: Theme.family
                                    font.pixelSize: Theme.label
                                    color: Theme.textSecondary
                                }
                            }
                            FwToolTip { visible: issueMouse.containsMouse; text: "Jump to this set and select the performers" }
                            MouseArea {
                                id: issueMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: inspector.bridge.intent({ type: "jumpToIssue", index: issueRow.modelData.index })
                            }
                        }
                    }
                    FwCaption { visible: warnings.expanded; text: "Warnings are design aids, not safety guarantees." }
                }
            }
        }
    }
}

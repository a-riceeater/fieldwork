import QtQuick
import QtQuick.Layouts
import Fieldwork

// Shown once over a newly imported drill (the Mac's ImportReportSheet): what was saved, what is
// worth checking and what changed, in plain language. The wording is DrillConvert's ImportReport;
// the converter's own text stays under Technical details. An unconfident alignment guess can be
// tried from here: `importer` rewrites the count track and the show is pinned to the new offset.
FwDialog {
    id: sheet
    property var report: ({})
    property DrillImportController importer
    readonly property var attention: report.needsAttention || []
    readonly property var information: report.forYourInformation || []
    readonly property bool hasNotes: attention.length + information.length > 0
    property bool showsTechnical: false

    heading: "Imported “" + (report.sourceName || "") + "”"
    message: {
        const original = "Your original drill wasn't changed."
        if (attention.length === 0) return original + " The converted show is ready to edit."
        if (attention.length === 1) return original + " One thing is worth a look before you start."
        return original + " " + attention.length + " things are worth a look before you start."
    }
    preferredWidth: 560
    buttons: [{ text: "Done", prominent: true, cancel: true }]
    onOpened: showsTechnical = false

    function show(importer, report) {
        sheet.importer = importer
        sheet.report = report
        open()
    }

    readonly property string realignFiles: report.realignsClickCheck ? "the count track and click check" : "the count track"
    readonly property bool pinsShow: !!report.recording

    component GroupTitle: Text {
        font.family: Theme.family
        font.pixelSize: Theme.controlText
        font.weight: Font.DemiBold
        color: Theme.textSecondary
        leftPadding: Theme.xs
        Accessible.role: Accessible.Heading
        Accessible.name: text
    }

    component Group: Rectangle {
        default property alias rows: column.data
        Layout.fillWidth: true
        implicitHeight: column.implicitHeight
        radius: Theme.radiusGroup
        color: Theme.groupFill
        border.width: Theme.highContrast ? 1 : 0
        border.color: Theme.hairline
        ColumnLayout {
            id: column
            width: parent.width
            spacing: 0
        }
    }

    component Row: RowLayout {
        id: row
        property string iconName
        property color tint: Theme.accent
        property bool divided: false
        default property alias body: text.data
        Layout.fillWidth: true
        Layout.margins: Theme.m
        Layout.topMargin: 10
        Layout.bottomMargin: 10
        spacing: Theme.m
        Rectangle {
            Layout.alignment: Qt.AlignTop
            implicitWidth: 24
            implicitHeight: 24
            radius: 7
            color: Theme.highContrast ? "transparent" : Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.16)
            border.width: Theme.highContrast ? 1 : 0
            border.color: Theme.hairline
            Icon { anchors.centerIn: parent; name: row.iconName; size: 13; color: row.tint }
        }
        ColumnLayout {
            id: text
            Layout.fillWidth: true
            spacing: 3
        }
    }

    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(440, content.implicitHeight)
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: content
            width: parent.width
            spacing: Theme.l

            // Saved alongside the show.
            ColumnLayout {
                Layout.fillWidth: true
                visible: (sheet.report.savedFiles || []).length > 0
                spacing: Theme.s
                GroupTitle { text: "Saved alongside the show" }
                Group {
                    Repeater {
                        model: sheet.report.savedFiles || []
                        delegate: ColumnLayout {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            spacing: 0
                            Rectangle { Layout.fillWidth: true; Layout.leftMargin: 48; implicitHeight: 1; color: Theme.separator; visible: index > 0 }
                            Row {
                                iconName: modelData.role === "Click check" ? "metronome" : modelData.role.startsWith("Recording") ? "waveform" : "note"
                                Accessible.role: Accessible.StaticText
                                Accessible.name: modelData.role + ", " + modelData.name
                                Text { text: modelData.role; font.family: Theme.family; font.pixelSize: Theme.body; font.weight: Font.DemiBold; color: Theme.textPrimary }
                                Text { Layout.fillWidth: true; text: modelData.name; elide: Text.ElideMiddle; font.family: Theme.family; font.pixelSize: Theme.controlText; color: Theme.textSecondary }
                            }
                        }
                    }
                }
            }

            RowLayout {
                visible: !sheet.hasNotes
                spacing: Theme.s
                Icon { name: "check"; size: 14; color: Theme.accent }
                Text { text: "Everything converted cleanly. There's nothing to check."; font.family: Theme.family; font.pixelSize: Theme.body; color: Theme.textPrimary }
            }

            Repeater {
                model: [{ title: "Worth checking", notes: sheet.attention }, { title: "Good to know", notes: sheet.information }]
                delegate: ColumnLayout {
                    id: noteGroup
                    required property var modelData
                    Layout.fillWidth: true
                    visible: modelData.notes.length > 0
                    spacing: Theme.s
                    GroupTitle { text: noteGroup.modelData.title }
                    Group {
                        Repeater {
                            model: noteGroup.modelData.notes
                            delegate: ColumnLayout {
                                id: note
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 0
                                Rectangle { Layout.fillWidth: true; Layout.leftMargin: 48; implicitHeight: 1; color: Theme.separator; visible: note.index > 0 }
                                Row {
                                    // Kind is told by icon and words as well as color.
                                    iconName: note.modelData.suggestedOffset !== undefined ? "waveform" : note.modelData.kind === "info" ? "info" : "warning"
                                    tint: note.modelData.kind === "info" ? Theme.accent : Theme.warning
                                    Accessible.role: Accessible.StaticText
                                    Accessible.name: (note.modelData.kind === "changed" ? "Changed: " : "") + note.modelData.title + ". " + note.modelData.detail
                                    RowLayout {
                                        spacing: 6
                                        Text { text: note.modelData.title; font.family: Theme.family; font.pixelSize: Theme.body; font.weight: Font.DemiBold; color: Theme.textPrimary }
                                        Rectangle {
                                            visible: note.modelData.kind === "changed"
                                            implicitWidth: changed.implicitWidth + 12
                                            implicitHeight: changed.implicitHeight + 2
                                            radius: height / 2
                                            color: Theme.warningSoft
                                            border.width: Theme.highContrast ? 1 : 0
                                            border.color: Theme.hairline
                                            Text { id: changed; anchors.centerIn: parent; text: "Changed"; font.family: Theme.family; font.pixelSize: Theme.caption; font.weight: Font.DemiBold; color: Theme.warning }
                                        }
                                    }
                                    Text { Layout.fillWidth: true; text: note.modelData.detail; wrapMode: Text.Wrap; font.family: Theme.family; font.pixelSize: Theme.controlText; lineHeight: 1.1; color: Theme.textSecondary }
                                    Loader {
                                        Layout.fillWidth: true
                                        active: note.modelData.suggestedOffset !== undefined && !!sheet.report.canRealign && !!sheet.importer
                                        visible: active
                                        sourceComponent: realignControls
                                        property real offset: note.modelData.suggestedOffset || 0
                                        property string offsetText: note.modelData.suggestedOffsetText || ""
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Technical details: the converter's own wording, for bug reports.
            ColumnLayout {
                Layout.fillWidth: true
                visible: sheet.hasNotes
                spacing: Theme.s
                FwButton {
                    text: (sheet.showsTechnical ? "Hide" : "Show") + " Technical Details"
                    small: true
                    onClicked: sheet.showsTechnical = !sheet.showsTechnical
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: sheet.showsTechnical
                    implicitHeight: technical.implicitHeight + 2 * Theme.m
                    radius: Theme.radiusPanel
                    color: Theme.groupFill
                    border.width: Theme.highContrast ? 1 : 0
                    border.color: Theme.hairline
                    TextEdit {
                        id: technical
                        x: Theme.m
                        y: Theme.m
                        width: parent.width - 2 * Theme.m
                        text: sheet.report.technicalText || ""
                        readOnly: true
                        selectByMouse: true
                        wrapMode: Text.Wrap
                        font.family: "Consolas"
                        font.pixelSize: Theme.label
                        color: Theme.textSecondary
                        Accessible.name: "Technical details"
                    }
                }
                FwButton {
                    visible: sheet.showsTechnical
                    text: "Copy Details"
                    small: true
                    onClicked: {
                        technical.selectAll()
                        technical.copy()
                        technical.deselect()
                    }
                }
            }
        }
    }

    // Try This Guess for the unconfident alignment note; the Loader supplies offset and offsetText.
    Component {
        id: realignControls
        ColumnLayout {
            id: controls
            spacing: 6
            readonly property real offset: parent ? parent.offset : 0
            readonly property string offsetText: parent ? parent.offsetText : ""
            readonly property int phase: sheet.importer ? sheet.importer.realignState : 0
            Text {
                Layout.fillWidth: true
                visible: controls.phase === 0 && !!sheet.report.matchQuality
                text: sheet.report.matchQuality || ""
                wrapMode: Text.Wrap
                font.family: Theme.family
                font.pixelSize: Theme.label
                font.weight: Font.Medium
                color: Theme.warning
            }
            FwButton {
                visible: controls.phase === 0
                text: "Try This Guess"
                iconName: "waveform"
                small: true
                onClicked: sheet.importer.realign(controls.offset)
            }
            FwCaption {
                visible: controls.phase === 0
                text: "Rewrites " + sheet.realignFiles + (sheet.pinsShow ? " and pins the show" : "") + " with count 0 at " + controls.offsetText + ". The click check's first click is on count 1, one count after that."
            }
            FwCaption {
                visible: controls.phase === 0 && sheet.pinsShow
                text: "If it sounds off, line it up by ear instead: in the timeline, put the playhead on the first downbeat, set Measure and Beat, and click Align Here."
            }
            RowLayout {
                visible: controls.phase === 1
                spacing: 6
                FwSpinner { running: parent.visible }
                FwCaption { text: "Lining up " + sheet.realignFiles + "…" }
            }
            RowLayout {
                visible: controls.phase === 2
                spacing: 6
                Icon { Layout.alignment: Qt.AlignTop; name: "check"; size: 12; color: Theme.accent }
                Text {
                    Layout.fillWidth: true
                    readonly property string files: sheet.realignFiles.charAt(0).toUpperCase() + sheet.realignFiles.slice(1)
                    readonly property bool singular: !sheet.report.realignsClickCheck && !sheet.pinsShow
                    text: "Done. " + files + (sheet.pinsShow ? " and the show" : "") + " now put" + (singular ? "s" : "") + " count 0 at " + controls.offsetText + ". Listen to the click check; if it's off, line it up by ear with Align Here."
                    wrapMode: Text.Wrap
                    font.family: Theme.family
                    font.pixelSize: Theme.label
                    font.weight: Font.Medium
                    color: Theme.accent
                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: text
                }
            }
            ColumnLayout {
                visible: controls.phase === 3
                spacing: 6
                TextEdit {
                    Layout.fillWidth: true
                    text: sheet.importer ? sheet.importer.realignError : ""
                    readOnly: true
                    selectByMouse: true
                    wrapMode: Text.Wrap
                    font.family: Theme.family
                    font.pixelSize: Theme.label
                    color: Theme.error
                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: text
                }
                FwButton { text: "Try Again"; small: true; onClicked: sheet.importer.realign(controls.offset) }
            }
        }
    }
}

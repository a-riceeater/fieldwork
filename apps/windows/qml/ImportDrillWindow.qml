import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Fieldwork

// Import Drill (the Mac's DrillImportView): where to save the converted show, the converter's
// options and an optional MusicXML count track aligned to a recording. The rules and the pipeline
// are DrillConvert's; `importer` checks the choices and runs the conversion with progress and
// Cancel. Closes itself once the show opens.
Window {
    id: root
    required property DrillImportController importer
    width: 560
    height: Math.min(760, form.implicitHeight + footer.implicitHeight + 120)
    minimumWidth: 480
    minimumHeight: 420
    flags: Qt.Dialog
    color: Theme.window
    title: "Import Drill"
    readonly property bool deleteOnClose: true
    onClosing: importer.cancel()

    // The choices, as the shared DrillImportChoices reads them.
    property string showDestination
    property bool allowApproximations: false
    property string pageMap
    property bool flipX: false
    property bool flipY: false
    property string stepsPerUnit
    property bool exportMusicXML: false
    property string musicXMLDestination
    property string audio
    property string audioOffset
    property bool followAudio: false
    property bool clickCheck: false
    property string clickCheckDestination
    readonly property var choices: ({
        showDestination: showDestination, allowApproximations: allowApproximations, pageMap: pageMap,
        flipX: flipX, flipY: flipY, stepsPerUnit: stepsPerUnit, exportMusicXML: exportMusicXML,
        musicXMLDestination: musicXMLDestination, audio: audio, audioOffset: audioOffset,
        followAudio: followAudio, clickCheck: clickCheck, clickCheckDestination: clickCheckDestination
    })
    onChoicesChanged: importer.setChoices(choices)
    Component.onCompleted: importer.setChoices(choices)

    function pathOf(url) { return decodeURIComponent(url.toString().replace(/^file:\/{3}/, "")).replace(/\//g, "\\") }
    function fileName(path) { return path.split(/[\\/]/).pop() }
    function folderUrl(path) { return "file:///" + (path ? path.replace(/[\\/][^\\/]*$/, "") : importer.folder).replace(/\\/g, "/") }
    readonly property bool converting: importer.converting

    // One file chooser for every row: `target` names the property it fills.
    FileDialog {
        id: chooser
        property string target
        onAccepted: root[target] = root.pathOf(selectedFile)
    }
    function choose(target, mode, suggested, filters, heading) {
        chooser.target = target
        chooser.fileMode = mode
        chooser.title = heading
        chooser.nameFilters = filters
        chooser.currentFolder = folderUrl(root[target] || showDestination)
        chooser.selectedFile = suggested ? folderUrl(root[target] || showDestination) + "/" + suggested : ""
        chooser.open()
    }

    component Group: ColumnLayout {
        id: group
        property string heading
        property string footer
        default property alias rows: body.data
        Layout.fillWidth: true
        spacing: 6
        Text {
            text: group.heading
            font.family: Theme.family
            font.pixelSize: Theme.label
            font.weight: Font.DemiBold
            color: Theme.textSecondary
            leftPadding: Theme.xs
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: body.implicitHeight + 2 * Theme.m
            radius: Theme.radiusGroup
            color: Theme.groupFill
            ColumnLayout {
                id: body
                x: Theme.m
                y: Theme.m
                width: parent.width - 2 * Theme.m
                spacing: 10
            }
        }
        FwCaption {
            text: group.footer
            visible: text.length > 0
            leftPadding: Theme.xs
        }
    }

    component FileRow: RowLayout {
        id: row
        property string title
        property string path
        property string placeholder
        property bool clearable: false
        signal choose()
        signal clear()
        Layout.fillWidth: true
        spacing: Theme.s
        Accessible.role: Accessible.Grouping
        Accessible.name: title + ": " + (path ? root.fileName(path) : placeholder)
        Text {
            text: row.title
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            color: Theme.textPrimary
        }
        Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: row.path ? root.fileName(row.path) : row.placeholder
            elide: Text.ElideMiddle
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            color: row.path ? Theme.textPrimary : Theme.textTertiary
            FwToolTip { text: row.path; visible: hover.hovered && row.path.length > 0 }
            HoverHandler { id: hover }
        }
        FwButton { visible: row.clearable && row.path.length > 0; text: "Clear"; small: true; onClicked: row.clear() }
        FwButton { text: "Choose…"; small: true; onClicked: row.choose(); Accessible.name: "Choose " + row.title }
    }

    component FieldRow: RowLayout {
        id: fieldRow
        property string title
        property alias text: input.text
        property alias placeholder: input.placeholderText
        Layout.fillWidth: true
        Text {
            Layout.fillWidth: true
            text: fieldRow.title
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            color: Theme.textPrimary
        }
        FwTextField {
            id: input
            implicitWidth: 120
            horizontalAlignment: TextInput.AlignRight
            Accessible.name: fieldRow.title
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.xl
            Layout.bottomMargin: Theme.m
            spacing: 4
            Text {
                text: "Import Drill"
                font.family: Theme.family
                font.pixelSize: 20
                font.weight: Font.Bold
                color: Theme.textPrimary
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            Text {
                Layout.fillWidth: true
                text: importer.sourceName
                elide: Text.ElideMiddle
                font.family: Theme.family
                font.pixelSize: Theme.body
                color: Theme.textSecondary
            }
        }

        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentHeight: form.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: form
                x: Theme.xl
                width: parent.width - 2 * Theme.xl
                spacing: Theme.l
                enabled: !root.converting

                Group {
                    heading: "Fieldwork show"
                    footer: "Without approximations, the import stops and lists anything it could not convert exactly, such as sets inferred from motion."
                    FileRow {
                        title: "Save as"
                        path: root.showDestination
                        placeholder: "Not chosen"
                        onChoose: root.choose("showDestination", FileDialog.SaveFile, importer.name + ".fieldwork", ["Fieldwork shows (*.fieldwork)"], "Save the Converted Show")
                    }
                    FwCheck { text: "Accept approximations"; checked: root.allowApproximations; onToggled: root.allowApproximations = checked }
                }

                Group {
                    heading: "Sets and orientation"
                    footer: "Change these only when the drill imports wrong. A page map is a JSON list of {\"name\", \"start_count\", \"is_subset\"} that replaces the drill’s sets. Steps per unit is 1.6 for yards at 8 to 5."
                    FileRow {
                        title: "Page map"
                        path: root.pageMap
                        placeholder: "Sets from the drill"
                        clearable: true
                        onChoose: root.choose("pageMap", FileDialog.OpenFile, "", ["Page maps (*.json)"], "Choose a Page Map")
                        onClear: root.pageMap = ""
                    }
                    FwCheck { text: "Mirror side to side"; checked: root.flipX; onToggled: root.flipX = checked }
                    FwCheck { text: "Mirror front to back"; checked: root.flipY; onToggled: root.flipY = checked }
                    FieldRow { title: "Steps per unit"; placeholder: "From the drill"; onTextChanged: root.stepsPerUnit = text }
                }

                Group {
                    heading: "MusicXML"
                    footer: root.exportMusicXML ? "A click track with the drill’s measures, tempos, rehearsal marks and sets, for notation software or a DAW. With a recording (.wav), count 0 is aligned to it; follow it beat by beat for live performances. The click check is the recording with a click on every aligned beat, to check the alignment by ear." : ""
                    FwCheck { text: "Also export a MusicXML count track"; checked: root.exportMusicXML; onToggled: root.exportMusicXML = checked }
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.exportMusicXML
                        spacing: 10
                        FileRow {
                            title: "Save as"
                            path: root.musicXMLDestination
                            placeholder: "Not chosen"
                            onChoose: root.choose("musicXMLDestination", FileDialog.SaveFile, importer.name + ".musicxml", ["MusicXML (*.musicxml)"], "Save the Count Track")
                        }
                        FileRow {
                            title: "Recording"
                            path: root.audio
                            placeholder: "None"
                            clearable: true
                            onChoose: root.choose("audio", FileDialog.OpenFile, "", ["WAV audio (*.wav)"], "Choose the Show’s Recording")
                            onClear: {
                                root.audio = ""
                                root.followAudio = false
                                root.clickCheck = false
                            }
                        }
                        FieldRow { title: "Audio offset (seconds)"; placeholder: root.audio ? "Automatic" : "0"; onTextChanged: root.audioOffset = text }
                        FwCheck {
                            text: "Follow the recording beat by beat"
                            enabled: root.audio.length > 0
                            checked: root.followAudio
                            onToggled: root.followAudio = checked
                        }
                        FwCheck {
                            text: "Save a click check"
                            enabled: root.audio.length > 0
                            checked: root.clickCheck
                            onToggled: root.clickCheck = checked
                        }
                        FileRow {
                            visible: root.clickCheck
                            title: "Click check"
                            path: root.clickCheckDestination
                            placeholder: "Not chosen"
                            onChoose: root.choose("clickCheckDestination", FileDialog.SaveFile, importer.name + " click check.wav", ["WAV audio (*.wav)"], "Save the Click Check")
                        }
                    }
                }
                Item { implicitHeight: Theme.s }
            }
        }

        // The converter's explanation when it failed, selectable for bug reports.
        Flickable {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.xl
            Layout.rightMargin: Theme.xl
            Layout.topMargin: Theme.s
            visible: importer.error.length > 0
            implicitHeight: Math.min(110, errorText.implicitHeight)
            contentHeight: errorText.implicitHeight
            clip: true
            RowLayout {
                width: parent.width
                spacing: Theme.s
                Icon { Layout.alignment: Qt.AlignTop; name: "warning"; size: 14; color: Theme.warning }
                TextEdit {
                    id: errorText
                    Layout.fillWidth: true
                    text: importer.error
                    readOnly: true
                    selectByMouse: true
                    wrapMode: Text.Wrap
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    color: Theme.warning
                    Accessible.role: Accessible.AlertMessage
                    Accessible.name: text
                }
            }
        }

        RowLayout {
            id: footer
            Layout.fillWidth: true
            Layout.margins: Theme.xl
            Layout.topMargin: Theme.m
            spacing: Theme.s
            FwSpinner { visible: root.converting; running: root.converting }
            Text {
                Layout.fillWidth: true
                text: root.converting ? importer.progress : importer.missing
                elide: Text.ElideRight
                font.family: Theme.family
                font.pixelSize: root.converting ? Theme.controlText : Theme.caption
                color: Theme.textSecondary
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
            FwButton {
                text: "Cancel"
                onClicked: root.converting ? importer.cancel() : root.close()
            }
            FwButton {
                text: "Convert"
                prominent: true
                enabled: importer.missing.length === 0 && !root.converting
                onClicked: importer.convert()
            }
        }
    }

    // The window's keys wait while its file dialog is open, which uses Return and Escape itself.
    Shortcut { sequence: "Esc"; enabled: !chooser.visible; onActivated: root.converting ? importer.cancel() : root.close() }
    Shortcut { sequences: ["Return", "Enter"]; enabled: !chooser.visible; onActivated: if (importer.missing.length === 0 && !root.converting) importer.convert() }
}

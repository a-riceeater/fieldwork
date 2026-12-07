import QtQuick
import QtQuick.Layouts

// The roster's section editors (the Mac's SectionSymbolButton and SectionLetterButton popovers)
// and the Add Section sheet. Each section edit is one undoable intent to the shared editor.
Item {
    id: dialogs
    required property var bridge
    property int section: -1
    readonly property var sectionInfo: bridge.sections[section] || ({ name: "", prefix: "", count: 0, colorIndex: 0 })
    readonly property var sectionFacts: (bridge.context.sections || [])[section] || ({ symbol: "circle", custom: [] })
    readonly property var symbolNames: ["circle", "cross", "square", "triangle", "diamond", "slash"]

    function editSymbol(index) { section = index; symbolDialog.open() }
    function editLetter(index) { section = index; letterDialog.open() }
    function addSection() { addDialog.open() }

    FwDialog {
        id: symbolDialog
        heading: dialogs.sectionInfo.name + " symbol"
        preferredWidth: 320
        buttons: [{ text: "Done", prominent: true }]
        SymbolPicker {
            id: sectionPicker
            selection: dialogs.sectionFacts.symbol
            sectionSymbol: dialogs.sectionFacts.symbol
            color: Theme.sectionColor(dialogs.sectionInfo.colorIndex)
            enabled: dialogs.bridge.editable && !dialogs.bridge.toolbar.circlesOnly
            // The section cell has no meaning for the section itself; its symbol is the choice.
            onPicked: symbol => {
                if (symbol !== "" && symbol !== dialogs.sectionFacts.symbol)
                    dialogs.bridge.intent({ type: "setSectionSymbol", section: dialogs.section, symbol: symbol })
                symbolDialog.close()
            }
        }
        FwCaption {
            Layout.fillWidth: true
            readonly property int custom: dialogs.sectionFacts.custom.length
            text: custom === 0 ? "Every " + dialogs.sectionInfo.name + " performer uses this symbol."
                : custom + (custom === 1 ? " performer has their own symbol and keeps it." : " performers have their own symbol and keep it.")
        }
        FwButton {
            visible: dialogs.sectionFacts.custom.length > 0
            text: "Use the Section Symbol for All"
            enabled: dialogs.bridge.editable
            tip: "Return the performers with their own symbol to the " + dialogs.sectionInfo.name + " symbol"
            onClicked: dialogs.bridge.intent({ type: "setSymbol", performers: dialogs.sectionFacts.custom, symbol: null })
        }
        FwCaption {
            visible: !!dialogs.bridge.toolbar.circlesOnly
            Layout.fillWidth: true
            text: "Turn off View › Draw Everyone as Circles to change symbols."
        }
    }

    FwDialog {
        id: letterDialog
        heading: dialogs.sectionInfo.name + " label letter"
        message: "Performers labeled " + dialogs.sectionInfo.prefix + "1, " + dialogs.sectionInfo.prefix + "2… are relabeled. Labels you changed by hand stay as they are."
        preferredWidth: 320
        buttons: [{ text: "Cancel", cancel: true }, { text: "Change", prominent: true }]
        onOpened: {
            letterField.text = dialogs.sectionInfo.prefix
            letterField.forceActiveFocus()
            letterField.selectAll()
        }
        onChosen: index => {
            const letter = letterField.text.trim()
            if (index === 1 && letter.length > 0 && letter !== dialogs.sectionInfo.prefix)
                dialogs.bridge.intent({ type: "setSectionPrefix", section: dialogs.section, prefix: letter })
        }
        FwTextField {
            id: letterField
            Layout.preferredWidth: 120
            placeholderText: "Letter"
            Accessible.name: "Label letter"
            onAccepted: letterDialog.choose(1)
        }
    }

    // Add Section: an instrument (or another name), its letter, how many and their symbol.
    FwDialog {
        id: addDialog
        property string name: "Trumpet"
        property string prefix: "T"
        property int count: 8
        property int symbol: 0
        property bool custom: false
        readonly property var existing: dialogs.bridge.sections.find(s => s.name.toLowerCase() === name.trim().toLowerCase()) || null
        readonly property var clash: existing ? null : dialogs.bridge.sections.find(s => s.prefix === prefix) || null
        heading: "Add Section"
        preferredWidth: 440
        buttons: [{ text: "Cancel", cancel: true }, { text: "Add", prominent: true }]
        onOpened: { name = "Trumpet"; prefix = "T"; count = 8; symbol = 0; custom = false }
        onChosen: index => {
            if (index !== 1 || name.trim().length === 0 || prefix.length === 0) return
            dialogs.bridge.intent({ type: "addSection", name: name.trim(), prefix: prefix, count: count, symbol: dialogs.symbolNames[symbol] })
        }
        function instrumentEntries() {
            const entries = []
            for (const family of App.catalog.families || []) {
                entries.push({ caption: true, text: family.name })
                for (const i of family.instruments) entries.push({ text: i.name + " (" + i.prefix + ")", value: { name: i.name, prefix: i.prefix }, checked: !custom && i.name === name })
            }
            entries.push({ separator: true })
            entries.push({ text: "Other…", value: null, checked: custom })
            return entries
        }
        FwRow {
            label: "Section"
            FwMenuButton {
                text: addDialog.custom ? "Other…" : addDialog.name
                minimumWidth: 160
                entries: addDialog.instrumentEntries()
                onPicked: value => {
                    if (value) { addDialog.custom = false; addDialog.name = value.name; addDialog.prefix = value.prefix }
                    else { addDialog.custom = true; addDialog.name = ""; addDialog.prefix = "" }
                }
            }
        }
        FwRow {
            visible: addDialog.custom
            label: "Name"
            FwTextField {
                width: 160
                text: addDialog.name
                placeholderText: "Section name"
                Accessible.name: "Custom section name"
                // Suggest the first letter, but never overwrite a letter typed by hand.
                onTextChanged: {
                    const old = addDialog.name
                    addDialog.name = text
                    const initial = s => s.length > 0 ? s[0].toUpperCase() : ""
                    if (addDialog.prefix.length === 0 || addDialog.prefix === initial(old)) addDialog.prefix = initial(text)
                }
            }
        }
        FwRow {
            label: "Label letter"
            FwTextField {
                width: 160
                text: addDialog.prefix
                Accessible.name: "Label letter"
                onTextChanged: addDialog.prefix = text
            }
        }
        FwRow {
            label: addDialog.count + " performers"
            FwStepper { title: "Performers"; value: addDialog.count; minimum: 1; maximum: 400; onStepped: v => addDialog.count = v }
        }
        FwRow {
            label: "Symbol"
            FwMenuButton {
                text: ["Circle", "Cross", "Square", "Triangle", "Diamond", "Slash"][addDialog.symbol]
                minimumWidth: 160
                entries: ["Circle", "Cross", "Square", "Triangle", "Diamond", "Slash"].map((t, i) => ({ text: t, value: i, checked: i === addDialog.symbol }))
                onPicked: value => addDialog.symbol = value
            }
        }
        FwCaption {
            visible: addDialog.existing !== null
            Layout.fillWidth: true
            text: addDialog.existing ? "Adds performers to the existing " + addDialog.existing.name + " section, continuing its " + addDialog.existing.prefix + " labels." : ""
        }
        FwFact {
            visible: addDialog.clash !== null
            iconName: "warning"
            color: Theme.warning
            text: addDialog.clash ? addDialog.clash.name + " already uses " + addDialog.prefix + ". Labels stay unique but will be hard to tell apart." : ""
        }
        FwCaption { Layout.fillWidth: true; text: "New performers start without positions at every set, so nothing is placed by accident." }
    }
}

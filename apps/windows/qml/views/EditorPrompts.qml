import QtQuick
import QtQuick.Layouts

// The editor's own prompts, opened and closed by its state (the Mac's EditorView sheets): a timing
// conflict with its choices, leaving Draw Next Set with unrouted shapes, and plain alerts.
Item {
    id: prompts
    required property var bridge
    readonly property var conflict: bridge.alerts.conflict || null
    readonly property bool draftExit: bridge.alerts.draftExit === true
    readonly property var alert: bridge.alerts.alert || null

    function sync(dialog, wanted) {
        if (wanted && !dialog.opened) dialog.open()
        else if (!wanted && dialog.opened) dialog.close()
    }
    onConflictChanged: sync(conflictDialog, conflict !== null)
    onDraftExitChanged: sync(draftDialog, draftExit)
    onAlertChanged: sync(alertDialog, alert !== null)

    FwDialog {
        id: conflictDialog
        heading: "Timing conflict"
        message: prompts.conflict ? prompts.conflict.message + "\n\nNothing has changed yet. Choose how to proceed:" : ""
        preferredWidth: 440
        // The options in the editor's order; Cancel takes Escape.
        buttons: prompts.conflict ? prompts.conflict.options.map(o => ({ text: o, cancel: o === "Cancel", prominent: false })) : []
        onChosen: index => prompts.bridge.intent({ type: "resolveConflict", option: index })
    }

    FwDialog {
        id: draftDialog
        heading: "Leave Draw Next Set?"
        message: "Your drawing has changes that haven't been applied with Auto Route. Leaving discards those changes. Performers already placed by Auto Route will stay where they are."
        buttons: [{ text: "Keep Drawing", cancel: true }, { text: "Discard Drawing and Leave", destructive: true, prominent: true }]
        onChosen: index => prompts.bridge.intent({ type: index === 1 ? "confirmDraftExit" : "cancelDraftExit" })
    }

    FwDialog {
        id: alertDialog
        heading: prompts.alert ? prompts.alert.title : ""
        message: prompts.alert ? prompts.alert.message : ""
        buttons: [{ text: "OK", prominent: true, cancel: true }]
        onChosen: prompts.bridge.intent({ type: "dismissAlert" })
    }
}

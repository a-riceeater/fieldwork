import QtQuick
import QtQuick.Layouts

// One line under the panels (the Mac's StatusBar): set, position, selection, the editor's message,
// audio, warnings and save state.
Item {
    id: status
    required property var bridge
    property string saveState
    property string diagnostics
    implicitHeight: Theme.statusHeight + 2
    Accessible.role: Accessible.StatusBar
    Accessible.name: setText.text + ", " + bridge.selectionCount + " selected"

    component StatusText: Text {
        font.family: Theme.family
        font.pixelSize: Theme.label
        font.features: Theme.tabular
        color: Theme.textPrimary
    }

    RowLayout {
        x: Theme.m + Theme.panelInset
        width: parent.width - 2 * x
        height: Theme.statusHeight
        spacing: Theme.l
        StatusText {
            id: setText
            text: "Set " + (status.bridge.sets[status.bridge.currentSet] || { label: "" }).label
            font.weight: Font.DemiBold
        }
        StatusText { text: status.bridge.moveCountLabel(status.bridge.pulse, 2) }
        StatusText { text: status.bridge.clockLabel(status.bridge.seconds) }
        StatusText { text: status.bridge.selectionCount + " selected" }
        // The editor's last message ("Moved 4 performers", a refusal), cut short to fit.
        StatusText {
            visible: text.length > 0
            Layout.fillWidth: true
            Layout.maximumWidth: implicitWidth
            text: status.bridge.statusMessage
            elide: Text.ElideRight
            color: Theme.textSecondary
            Accessible.role: Accessible.StaticText
            Accessible.name: text
        }
        Item { Layout.fillWidth: true }
        StatusText {
            visible: status.diagnostics.length > 0
            text: status.diagnostics
            font.pixelSize: Theme.caption
            color: Theme.textTertiary
        }
        Row {
            visible: status.bridge.hasAudio
            spacing: 5
            Layout.maximumWidth: 420
            Icon { name: "waveform"; size: 12; color: Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
            StatusText {
                width: Math.min(implicitWidth, 400)
                text: status.bridge.audioStatus
                elide: Text.ElideMiddle
                color: Theme.textSecondary
            }
        }
        Row {
            visible: status.bridge.warningCount > 0
            spacing: 5
            Icon { name: "warning"; size: 12; color: Theme.warning; anchors.verticalCenter: parent.verticalCenter }
            StatusText {
                text: status.bridge.warningCount.toLocaleString(Qt.locale("en_US"), "f", 0) + " warning" + (status.bridge.warningCount === 1 ? "" : "s")
                color: Theme.warning
            }
        }
        StatusText { text: status.saveState.length > 0 ? status.saveState : status.bridge.dirty ? "Edited" : "Saved"; color: Theme.textSecondary }
    }
}

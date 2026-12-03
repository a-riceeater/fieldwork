import QtQuick
import QtQuick.Layouts

// Inspector for the current set, its move, the selection and tempo. W0 shows layout and controls;
// edits are wired through ABI v2 in W4.
Rectangle {
    id: inspector
    required property var bridge
    readonly property var set: bridge.sets[bridge.currentSet] || ({ label: "", pulse: 0, seconds: 0 })
    readonly property var nextSet: bridge.sets[bridge.currentSet + 1]
    color: Theme.panel
    Accessible.role: Accessible.Pane
    Accessible.name: "Inspector"

    Flickable {
        anchors.fill: parent
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            width: parent.width

            FwSection {
                title: "Set"
                iconName: "flag"
                FwRow { label: "Label"; FwTextField { width: 96; text: inspector.set.label; Accessible.name: "Set label" } }
                FwRow { label: "Rehearsal mark"; FwTextField { width: 96; placeholderText: "None"; Accessible.name: "Rehearsal mark" } }
                FwRow { label: "Measures"; FwTextField { width: 96; placeholderText: "m. " + (Math.floor(inspector.set.pulse / 4) + 1); Accessible.name: "Measures" } }
                FwFact { iconName: "flag"; text: "Arrives on count " + Math.round(inspector.set.pulse) + " at " + inspector.bridge.secondsLabel(inspector.set.seconds) }
            }

            FwSection {
                title: inspector.nextSet ? "Move into Set " + inspector.nextSet.label : "Move"
                iconName: "path"
                FwFact {
                    iconName: "metronome"
                    text: inspector.nextSet ? Math.round(inspector.nextSet.pulse - inspector.set.pulse) + " counts · straight" : "Last set"
                }
                FwNumericField { Layout.fillWidth: true; label: "Start late"; unit: "counts"; decimals: 0; minimum: 0; maximum: 8 }
                FwNumericField { Layout.fillWidth: true; label: "Arrive early"; unit: "counts"; decimals: 0; minimum: 0; maximum: 8 }
            }

            FwSection {
                title: inspector.bridge.selectionCount === 0 ? "Selection" : inspector.bridge.selectionCount + " selected"
                iconName: "people"
                FwFact { iconName: "person"; text: inspector.bridge.selectionCount === 0 ? "Click a performer or drag to select." : "Drag on the field to move; Alt bypasses snapping." }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.space3
                    FwNumericField { Layout.fillWidth: true; label: "X"; unit: "steps"; step: 0.5; value: 0 }
                    FwNumericField { Layout.fillWidth: true; label: "Y"; unit: "steps"; step: 0.5; value: 0 }
                }
            }

            FwSection {
                title: "Tempo"
                iconName: "metronome"
                FwFact { iconName: "metronome"; text: Math.round(inspector.bridge.totalPulses) + " counts · 0 audio pins" }
                FwNumericField { Layout.fillWidth: true; label: "Tempo"; unit: "BPM"; value: 120; decimals: 1; minimum: 20; maximum: 300 }
                FwButton { Layout.fillWidth: true; text: "Set Tempo"; iconName: "metronome" }
            }

            FwSection {
                title: "Warnings"
                iconName: "warning"
                expanded: false
                FwFact { iconName: "warning"; text: "No stride, bounds or missing-position warnings." }
            }
        }
    }
}

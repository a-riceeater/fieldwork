import QtQuick
import QtQuick.Layouts

// Floating bars over the canvas, as the Mac's EditorWorkspace overlays them: the unplaced
// banner at the top, the curve tool's controls above the field, the arrange bar at the bottom
// trailing edge and the Draw Next Set bar at the bottom. Pointer events outside the bars reach
// the canvas underneath.
Item {
    id: bars
    required property var bridge
    required property var canvas
    readonly property var draft: bridge.inspector.draft || null
    readonly property bool editable: bridge.editable
    readonly property var drawTools: [
        { value: "line", title: "Line", icon: "line" }, { value: "arc", title: "Arc", icon: "arc" },
        { value: "block", title: "Block", icon: "dotsGrid" }, { value: "circle", title: "Circle", icon: "circles" },
        { value: "text", title: "Text", icon: "text" }, { value: "curve", title: "Curve", icon: "curve" }
    ]

    // Performers without a position on this set.
    FwGlass {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.m
        visible: bars.editable && (bars.bridge.inspector.unplaced || 0) > 0 && !bars.draft
        padding: 4
        spacing: Theme.m
        Accessible.role: Accessible.AlertMessage
        Accessible.name: unplacedText.text
        Item { width: 4; height: 1 }
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "question"; size: 14; color: Theme.warning }
        Text {
            id: unplacedText
            anchors.verticalCenter: parent.verticalCenter
            readonly property int count: bars.bridge.inspector.unplaced || 0
            text: count + (count === 1 ? " performer isn't" : " performers aren't") + " on the field yet"
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            font.weight: Font.Medium
            color: Theme.textPrimary
        }
        FwButton {
            small: true
            prominent: true
            text: "Place All"
            tip: "Put everyone without a position into blocks by section. Undo removes them again."
            onClicked: bars.bridge.intent({ type: "placeUnplaced" })
        }
    }

    // The curve tool: instructions, Cancel Curve and Finish Curve above the field.
    Rectangle {
        id: curve
        visible: bars.bridge.curveControls
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Theme.m + 44
        width: Math.min(parent.width - 2 * Theme.m, 460)
        implicitHeight: curveColumn.implicitHeight + 2 * Theme.m
        radius: Theme.radiusFloating
        color: Theme.glass
        border.color: Theme.glassBorder
        Accessible.role: Accessible.Grouping
        Accessible.name: "Curve controls"
        readonly property int points: bars.bridge.curvePoints
        ColumnLayout {
            id: curveColumn
            x: Theme.m
            y: Theme.m
            width: parent.width - 2 * Theme.m
            spacing: Theme.s
            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: curve.points === 0 ? "Click to place the start of the curve."
                    : curve.points === 1 ? "Click to place the end of the curve."
                    : "Click between points to shape the curve. Drag points to adjust, then choose Finish Curve."
                font.family: Theme.family
                font.pixelSize: Theme.body
                color: Theme.textPrimary
            }
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: Theme.m
                FwButton { text: "Cancel Curve"; enabled: curve.points > 0; tip: "Discard this curve (Escape)"; onClicked: bars.canvas.command("cancelCurve") }
                FwButton { text: "Finish Curve"; prominent: true; enabled: curve.points >= 2; tip: "Keep this curve and stop adding points (Return)"; onClicked: bars.canvas.command("finishCurve") }
            }
            FwCaption {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: "Enter to finish · Delete to undo a point · Escape to cancel"
            }
        }
    }

    // Arrange the selection: shapes, Spell and spacing.
    FwGlass {
        objectName: "tour.canvas.arrange"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.m
        visible: bars.editable && bars.bridge.selectionCount > 0 && !bars.draft
        padding: 6
        spacing: Theme.s
        Accessible.role: Accessible.ToolBar
        Accessible.name: "Arrange selection"
        Item { width: 4; height: 1 }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: bars.bridge.selectionCount + " selected"
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            font.weight: Font.DemiBold
            font.features: Theme.tabular
            color: Theme.textPrimary
        }
        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 18; color: Theme.hairline }
        ArrangeButtons {
            anchors.verticalCenter: parent.verticalCenter
            bridge: bars.bridge
            showsTitles: bars.width > 900
        }
    }

    // Draw Next Set: shape tools, who fills them, Auto Route and Done.
    Rectangle {
        id: drawBar
        visible: bars.draft !== null
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.m
        width: Math.min(parent.width - 2 * Theme.m, drawColumn.implicitWidth + 2 * Theme.m)
        height: drawColumn.implicitHeight + 2 * Theme.s
        radius: Theme.radiusFloating
        color: Theme.glass
        border.color: Theme.glassBorder
        Accessible.role: Accessible.ToolBar
        Accessible.name: "Draw next set"
        readonly property var set: bars.bridge.sets[bars.bridge.currentSet] || ({ label: "" })
        ColumnLayout {
            id: drawColumn
            x: Theme.m
            y: Theme.s
            width: parent.width - 2 * Theme.m
            spacing: 4
            RowLayout {
                spacing: Theme.s
                Row {
                    spacing: 2
                    Repeater {
                        model: bars.drawTools
                        delegate: FwIconButton {
                            required property var modelData
                            size: 26
                            iconName: modelData.icon
                            checked: !!bars.draft && bars.draft.tool === modelData.value
                            tip: modelData.title
                            onClicked: bars.bridge.intent({ type: "drawTool", tool: modelData.value })
                        }
                    }
                }
                FwTextField {
                    visible: !!bars.draft && bars.draft.tool === "text"
                    implicitWidth: 120
                    placeholderText: "Text to spell"
                    text: bars.bridge.toolbar.shapeText || ""
                    Accessible.name: "Text to spell"
                    onEditingFinished: bars.bridge.intent({ type: "shapeText", text: text })
                }
                Rectangle { width: 1; height: 18; color: Theme.hairline }
                FwButton {
                    small: true
                    text: "Previous Set"
                    iconName: "dotsGrid"
                    prominent: !!bars.draft && bars.draft.showsPreviousSet
                    tip: "Show where everyone stood at the previous set, faintly, behind the shapes"
                    onClicked: bars.bridge.intent({ type: "draftPreviousSet", on: !(bars.draft && bars.draft.showsPreviousSet) })
                }
                FwMenuButton {
                    text: (bars.draft ? bars.draft.members : 0) + " performers"
                    iconName: "people"
                    tip: "Choose which sections fill the shapes. Everyone else stays where they were at the previous set."
                    entries: [{ text: "Everyone", value: -1 }, { separator: true }].concat(bars.bridge.sections.map((s, i) => ({
                        text: s.name + " (" + s.count + ")", value: i, checked: !!bars.draft && bars.draft.sections.indexOf(i) >= 0
                    })))
                    onPicked: value => {
                        if (value < 0) bars.bridge.intent({ type: "draftEveryone" })
                        else bars.bridge.intent({ type: "toggleDraftSection", section: value })
                    }
                }
                FwIconButton {
                    size: 26
                    iconName: "undo"
                    tip: "Remove the last shape (Delete)"
                    enabled: !!bars.draft && bars.draft.shapes > 0
                    onClicked: bars.bridge.intent({ type: "removeLastDraftShape" })
                }
                FwIconButton {
                    size: 26
                    iconName: "trash"
                    tip: "Remove every shape"
                    enabled: !!bars.draft && bars.draft.shapes > 0
                    onClicked: bars.bridge.intent({ type: "clearDraftShapes" })
                }
                Rectangle { width: 1; height: 18; color: Theme.hairline }
                FwButton {
                    small: true
                    prominent: true
                    text: bars.draft && bars.draft.routed ? "Route Again" : "Auto Route"
                    enabled: !!bars.draft && bars.draft.canRoute
                    tip: "Fill the shapes with the chosen performers, each taking the nearest spot so nobody crosses the field. Undo removes the route."
                    onClicked: bars.bridge.intent({ type: "autoRouteDraft" })
                }
                FwButton {
                    small: true
                    text: "Done"
                    tip: "Stop drawing and edit this set as usual"
                    onClicked: bars.bridge.intent({ type: "finishDraft" })
                }
            }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                font.family: Theme.family
                font.pixelSize: Theme.label
                readonly property bool problem: !!bars.draft && !!bars.draft.problem && bars.draft.shapes > 0
                color: problem ? Theme.warning : Theme.textSecondary
                text: {
                    const d = bars.draft
                    if (!d) return ""
                    if (problem) return d.problem
                    if (d.shapes === 0)
                        return d.tool === "curve" ? "Click the start and end, then add shaping points between them. Choose Finish Curve above the field (or press Enter)."
                                                  : "Drag on the field to draw the shapes for Set " + drawBar.set.label + ". " + d.members + " performers will fill them."
                    return d.members + " performers across " + (d.shapes === 1 ? "1 shape" : d.shapes + " shapes") + (d.others > 0 ? " · " + d.others + " stay where they were" : "")
                }
            }
        }
    }
}

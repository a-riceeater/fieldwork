import QtQuick
import QtQuick.Layouts

// Project Settings (the Mac's ProjectSettingsSheet): counting mode, field preset cards and a custom
// length and width with the resulting step size. Choices are staged here; Apply sends them as one
// intent and the shared editor commits whatever changed as one undoable step.
FwDialog {
    id: settings
    required property var bridge
    readonly property var current: bridge.fieldInfo
    property string preset: "highSchoolFootball"
    property real fieldLength: 40
    property real fieldWidth: 30
    property string countingMode: "measures"
    readonly property var presets: (App.catalog.fields || []).concat([{ id: "custom", name: "Custom", length: settings.fieldLength, width: settings.fieldWidth, checkpoints: [] }])
    // The step size Apply would give: Custom keeps the current one, a preset brings its own.
    readonly property real stepSize: preset === "custom" || preset === current.preset
                                     ? current.stepSize : ((App.catalog.fields || []).find(f => f.id === preset) || current).stepSize

    heading: "Project Settings"
    message: bridge.title
    preferredWidth: 640
    buttons: [{ text: "Cancel", cancel: true }, { text: "Apply", prominent: true }]
    onOpened: {
        preset = current.preset || "custom"
        fieldLength = current.length
        fieldWidth = current.width
        countingMode = bridge.countsMode ? "counts" : "measures"
    }
    onChosen: index => {
        if (index !== 1 || !bridge.editable) return
        bridge.intent({ type: "projectSettings", preset: preset, length: fieldLength, width: fieldWidth, countingMode: countingMode })
    }

    component Choice: Rectangle {
        id: choice
        property bool chosen: false
        property string title
        property string detail
        property string iconName
        signal picked()
        Layout.fillWidth: true
        implicitHeight: choiceRow.implicitHeight + 20
        radius: Theme.radiusPanel
        color: chosen ? Theme.accentSoft : choiceArea.containsMouse ? Theme.hover : Theme.groupFill
        border.width: chosen ? 1.5 : 1
        border.color: chosen ? Theme.control : Theme.hairline
        Accessible.role: Accessible.RadioButton
        Accessible.name: title
        Accessible.description: detail
        Accessible.checked: chosen
        Accessible.onPressAction: picked()
        Accessible.onToggleAction: picked()
        activeFocusOnTab: true
        Keys.onSpacePressed: picked()
        RowLayout {
            id: choiceRow
            x: 10
            y: 10
            width: parent.width - 20
            spacing: 8
            Icon { Layout.alignment: Qt.AlignTop; name: choice.iconName; size: 16; color: Theme.accent }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Text { text: choice.title; font.family: Theme.family; font.pixelSize: Theme.controlText; font.weight: Font.DemiBold; color: Theme.textPrimary }
                Text { Layout.fillWidth: true; text: choice.detail; wrapMode: Text.WordWrap; font.family: Theme.family; font.pixelSize: Theme.label; color: Theme.textSecondary }
            }
            Rectangle {
                Layout.alignment: Qt.AlignTop
                width: 16; height: 16; radius: 8
                color: choice.chosen ? Theme.accent : "transparent"
                border.width: choice.chosen ? 0 : 1.5
                border.color: Theme.primary(0.25)
                Icon { anchors.centerIn: parent; visible: choice.chosen; name: "check"; size: 10; color: Theme.onControl }
            }
        }
        MouseArea { id: choiceArea; anchors.fill: parent; hoverEnabled: true; onClicked: choice.picked() }
    }

    Text { text: "Counting"; font.family: Theme.family; font.pixelSize: Theme.controlText; font.weight: Font.DemiBold; color: Theme.textPrimary }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.m
        Choice {
            title: "Follow measures"
            iconName: "metronome"
            detail: "Sets show the measure and beat from the timeline. Best when you write to the score."
            chosen: settings.countingMode === "measures"
            onPicked: settings.countingMode = "measures"
        }
        Choice {
            title: "Counts only"
            iconName: "tag"
            detail: "Sets are pages of counts. Meter changes don't matter; type measure numbers yourself, like 222-223."
            chosen: settings.countingMode === "counts"
            onPicked: settings.countingMode = "counts"
        }
    }

    Text { text: "Field"; font.family: Theme.family; font.pixelSize: Theme.controlText; font.weight: Font.DemiBold; color: Theme.textPrimary }
    GridLayout {
        Layout.fillWidth: true
        columns: 3
        rowSpacing: 8
        columnSpacing: 8
        Accessible.role: Accessible.Grouping
        Accessible.name: "Field"
        Repeater {
            model: settings.presets
            delegate: Rectangle {
                id: card
                required property var modelData
                readonly property bool chosen: settings.preset === modelData.id
                Layout.fillWidth: true
                implicitHeight: 96
                radius: Theme.radiusPanel
                color: chosen ? Theme.accentSoft : cardArea.containsMouse ? Theme.hover : Theme.groupFill
                border.width: chosen ? 1.5 : 1
                border.color: chosen ? Theme.control : Theme.hairline
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.name
                Accessible.checked: chosen
                Accessible.onPressAction: settings.preset = modelData.id
                Accessible.onToggleAction: settings.preset = modelData.id
                activeFocusOnTab: true
                Keys.onSpacePressed: settings.preset = modelData.id
                FieldThumbnail {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 10
                    height: 50
                    field: card.modelData
                    lineColor: card.chosen ? Theme.control : Theme.textSecondary
                }
                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    elide: Text.ElideRight
                    text: card.modelData.name
                    font.family: Theme.family
                    font.pixelSize: Theme.label
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                }
                MouseArea { id: cardArea; anchors.fill: parent; hoverEnabled: true; onClicked: settings.preset = card.modelData.id }
            }
        }
    }
    RowLayout {
        visible: settings.preset === "custom"
        Layout.fillWidth: true
        spacing: Theme.xl
        FwNumberField { label: "Length (m)"; places: 2; minimum: 1; maximum: 1000; value: settings.fieldLength; onCommitted: v => settings.fieldLength = Math.max(1, v) }
        FwNumberField { label: "Width (m)"; places: 2; minimum: 1; maximum: 1000; value: settings.fieldWidth; onCommitted: v => settings.fieldWidth = Math.max(1, v) }
    }
    FwFact { iconName: "info"; text: "Coordinates are kept in meters; changing the field does not move performers." }
    FwFact { visible: !!settings.bridge.readOnlyReason; iconName: "lock"; color: Theme.warning; text: settings.bridge.readOnlyReason }
    FwCaption {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignRight
        text: "Step size " + settings.stepSize.toFixed(4) + " m · " + (5 * 0.9144 / settings.stepSize).toFixed(1) + " to 5"
    }
}

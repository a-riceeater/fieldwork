import QtQuick
import QtQuick.Layouts

// Shape buttons, Spell and the spacing menu (the Mac's ArrangeButtons), shared by the canvas's
// arrange bar and the group inspector. With a whole circle selected, spacing resizes the circle.
Flow {
    id: buttons
    required property var bridge
    property bool showsTitles: true
    spacing: 4

    readonly property var shapes: [
        { value: "line", title: "Line", icon: "line", help: "Put the selection in a straight line you can reshape with handles" },
        { value: "arc", title: "Arc", icon: "arc", help: "Put the selection in an arc you can reshape with handles" },
        { value: "block", title: "Block", icon: "dotsGrid", help: "Put the selection in a block, rows front to back" },
        { value: "circle", title: "Circle", icon: "circles", help: "Put the selection in a circle you can resize with handles" }
    ]
    // A whole circle form selected: spacing applies to it.
    readonly property var circle: (bridge.context.forms || []).find(f => f.whole && f.circle && f.circle.spacing !== null) || null
    readonly property real spacingSteps: circle ? circle.circle.spacing : (bridge.toolbar.shapeSpacingSteps || 2)

    function stepsLabel(steps) {
        const rounded = Math.abs(steps - Math.round(steps)) < 1e-6
        return (rounded ? String(Math.round(steps)) : steps.toFixed(2)) + "-step"
    }

    Repeater {
        model: buttons.shapes
        delegate: FwButton {
            required property var modelData
            small: true
            text: buttons.showsTitles ? modelData.title : ""
            iconName: modelData.icon
            tip: modelData.help
            Accessible.name: "Arrange in " + modelData.title
            onClicked: buttons.bridge.intent({ type: "placeSelection", shape: modelData.value })
        }
    }
    FwButton {
        small: true
        text: buttons.showsTitles ? "Text" : ""
        iconName: "text"
        tip: "Spell letters or numbers with the selection"
        Accessible.name: "Arrange as text"
        onClicked: spellDialog.open()
    }
    FwMenuButton {
        text: buttons.stepsLabel(buttons.spacingSteps)
        tip: buttons.circle ? "Resize the selected circle to set the distance between neighboring performers" : "Spacing between neighbors in new shapes"
        entries: [1, 1.5, 2, 3, 4].map(s => ({ text: buttons.stepsLabel(s), value: s, checked: Math.abs(buttons.spacingSteps - s) < 1e-6 }))
        onPicked: steps => {
            if (buttons.circle) buttons.bridge.intent({ type: "spaceCircle", form: buttons.circle.index, steps: steps })
            else buttons.bridge.intent({ type: "shapeSpacing", steps: steps })
        }
    }

    FwDialog {
        id: spellDialog
        heading: "Spell with " + buttons.bridge.selectionCount + " performers"
        message: "Letters, numbers and . , ' ! ? - + / & #. To size and tilt it yourself, choose the Text tool and drag along the bottom of the letters."
        preferredWidth: 340
        buttons: [{ text: "Cancel", cancel: true }, { text: "Spell", prominent: true }]
        onOpened: {
            spellField.text = buttons.bridge.toolbar.shapeText || ""
            spellField.forceActiveFocus()
            spellField.selectAll()
        }
        onChosen: index => {
            if (index !== 1) return
            buttons.bridge.intent({ type: "shapeText", text: spellField.text })
            buttons.bridge.intent({ type: "placeSelectionInText" })
        }
        FwTextField {
            id: spellField
            Layout.fillWidth: true
            placeholderText: "Text to spell"
            Accessible.name: "Text to spell"
            onAccepted: spellDialog.choose(1)
        }
    }
}

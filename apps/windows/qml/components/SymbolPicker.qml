import QtQuick

// Symbol choice for one or more performers (the Mac's SymbolPicker): follow the section, or one
// of the six symbols. `selection` is "" for the section's symbol and null when the choices differ.
Row {
    id: picker
    property var selection: null
    property string sectionSymbol: ""
    property int colorIndex: 0
    property color color: "white"
    signal picked(string symbol)

    readonly property var names: ["circle", "cross", "square", "triangle", "diamond", "slash"]
    readonly property var titles: ["Circle", "Cross", "Square", "Triangle", "Diamond", "Slash"]
    spacing: 2
    Accessible.role: Accessible.RadioButton
    Accessible.name: "Symbol"

    Repeater {
        model: [""].concat(picker.names)
        delegate: Rectangle {
            id: cell
            required property string modelData
            required property int index
            readonly property bool chosen: picker.selection !== null && picker.selection === modelData
            width: 26
            height: 24
            radius: 6
            color: chosen ? (Theme.highContrast ? Theme.control : Theme.primary(0.16)) : hover.containsMouse ? Theme.primary(0.07) : "transparent"
            border.color: chosen ? Theme.accent : "transparent"
            opacity: picker.enabled ? 1 : 0.4
            Accessible.role: Accessible.RadioButton
            Accessible.name: modelData === "" ? "Section symbol" : picker.titles[index - 1]
            Accessible.checked: chosen
            Accessible.onPressAction: picker.picked(cell.modelData)
            Accessible.onToggleAction: picker.picked(cell.modelData)
            SymbolGlyph {
                anchors.centerIn: parent
                size: 10
                symbol: Math.max(0, picker.names.indexOf(cell.modelData === "" ? picker.sectionSymbol : cell.modelData))
                color: picker.color
                opacity: cell.modelData === "" ? 0.55 : 1
            }
            Text {
                visible: cell.modelData === ""
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 1
                text: "S"
                font.family: Theme.family
                font.pixelSize: 8
                font.weight: Font.DemiBold
                color: Theme.textSecondary
            }
            FwToolTip { visible: hover.containsMouse; text: cell.modelData === "" ? "Use the section's symbol" : picker.titles[cell.index - 1] }
            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                enabled: picker.enabled
                cursorShape: Qt.PointingHandCursor
                onClicked: picker.picked(cell.modelData)
            }
        }
    }
}

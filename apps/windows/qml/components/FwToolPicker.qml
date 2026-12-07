import QtQuick

// The toolbar's tool picker: icon segments in one capsule, the chosen one on a lighter thumb.
FwGlass {
    id: picker
    property var tools: []      // {icon, text, tip}
    property int currentIndex: 0
    signal activated(int index)
    padding: 3
    spacing: 0
    Accessible.role: Accessible.PageTabList
    Accessible.name: "Drawing tool"

    Repeater {
        model: picker.tools
        delegate: Rectangle {
            id: segment
            required property var modelData
            required property int index
            readonly property bool selected: index === picker.currentIndex
            width: 36
            height: 30
            radius: height / 2
            color: selected ? (Theme.highContrast ? Theme.control : Theme.primary(Theme.dark ? 0.14 : 0.08)) : area.containsMouse ? Theme.hover : "transparent"
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.tip
            Accessible.selected: selected
            function choose() {
                picker.currentIndex = segment.index
                picker.activated(segment.index)
            }
            Accessible.onPressAction: choose()
            Accessible.onToggleAction: choose()
            Icon {
                anchors.centerIn: parent
                visible: !segment.modelData.text
                name: segment.modelData.icon || ""
                size: 17
                color: segment.selected && Theme.highContrast ? Theme.onControl : Theme.textPrimary
            }
            Text {
                anchors.centerIn: parent
                visible: !!segment.modelData.text
                text: segment.modelData.text || ""
                font.family: Theme.family
                font.pixelSize: 15
                font.weight: Font.Medium
                color: segment.selected && Theme.highContrast ? Theme.onControl : Theme.textPrimary
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                onClicked: segment.choose()
            }
            FwToolTip {
                text: segment.modelData.tip
                visible: area.containsMouse
            }
        }
    }
}

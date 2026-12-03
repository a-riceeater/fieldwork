import QtQuick
import QtQuick.Layouts

// Sets and roster on a floating sidebar panel (the Mac's NavigatorView).
FwPanel {
    id: navigator
    required property var bridge
    property int tab: 0
    property string search
    Accessible.role: Accessible.Pane
    Accessible.name: "Sets and roster"

    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        FwCapsuleTabs {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s
            Layout.rightMargin: Theme.s
            Layout.topMargin: Theme.s
            Layout.bottomMargin: Theme.xs
            title: "Sidebar"
            tabs: ["Sets", "Roster"]
            currentIndex: navigator.tab
            onActivated: index => navigator.tab = index
        }

        // Sets
        ListView {
            id: sets
            visible: navigator.tab === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: navigator.bridge.sets
            currentIndex: navigator.bridge.currentSet
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            Accessible.role: Accessible.List
            Accessible.name: "Sets"
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            header: Item {
                width: ListView.view.width
                height: 28
                Text {
                    x: 15
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: navigator.bridge.movementName
                    font.family: Theme.family
                    font.pixelSize: Theme.label
                    font.weight: Font.DemiBold
                    color: Theme.textSecondary
                    opacity: 0.85
                }
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool selected: index === navigator.bridge.currentSet
                width: ListView.view.width
                height: 49
                Accessible.role: Accessible.ListItem
                Accessible.name: "Set " + modelData.label + (modelData.rehearsalMark ? ", rehearsal mark " + modelData.rehearsalMark : "") + ", " + modelData.detail
                Accessible.selected: selected
                Rectangle {
                    x: 10
                    y: 1
                    width: parent.width - 20
                    height: parent.height - 2
                    radius: 8
                    color: row.selected ? Theme.selectionFill : rowArea.containsMouse ? Theme.hover : "transparent"
                }
                Column {
                    x: 17
                    y: 9
                    width: parent.width - 34
                    spacing: 2
                    Item {
                        width: parent.width
                        height: 16
                        Row {
                            spacing: 6
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Set " + row.modelData.label
                                font.family: Theme.family
                                font.pixelSize: Theme.body
                                font.weight: Font.DemiBold
                                font.features: Theme.tabular
                                color: row.selected ? "#FFFFFF" : Theme.textPrimary
                            }
                            FwChip {
                                visible: row.modelData.rehearsalMark.length > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.rehearsalMark
                            }
                            Icon {
                                visible: row.modelData.hasNotes
                                anchors.verticalCenter: parent.verticalCenter
                                name: "note"
                                size: 11
                                color: row.selected ? "#FFFFFF" : Theme.textSecondary
                            }
                        }
                        Text {
                            visible: navigator.bridge.hasAudio
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.clock
                            font.family: Theme.family
                            font.pixelSize: Theme.caption
                            font.weight: Font.Medium
                            font.features: Theme.tabular
                            color: row.selected ? Qt.rgba(1, 1, 1, 0.8) : Theme.textSecondary
                        }
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.detail
                        elide: Text.ElideRight
                        font.family: Theme.family
                        font.pixelSize: Theme.label
                        font.features: Theme.tabular
                        color: row.selected ? Qt.rgba(1, 1, 1, 0.8) : Theme.textSecondary
                    }
                }
                MouseArea {
                    id: rowArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: navigator.bridge.currentSet = row.index
                }
            }
        }
        RowLayout {
            visible: navigator.tab === 0
            Layout.fillWidth: true
            Layout.margins: Theme.s
            spacing: Theme.xs
            FwMenuButtonSmall {
                text: "Add Set"
                iconName: "plus"
                tip: "Add a set after the current one, copying its formation"
                entries: [4, 8, 12, 16, 24, 32].map(c => ({ text: c + " counts", value: c }))
                onPicked: value => navigator.bridge.intent({ type: "addSet", counts: value })
            }
            FwMenuButtonSmall {
                iconName: "pencil"
                onPicked: value => navigator.bridge.intent({ type: "drawNextSet", counts: value })
                tip: "Draw Next Set: add a set after the current one, draw its shapes over the previous set, then let Auto Route choose who goes where"
                entries: [4, 8, 12, 16, 24, 32].map(c => ({ text: c + " counts", value: c }))
            }
            Item { Layout.fillWidth: true }
            FwButton {
                small: true
                iconName: "trash"
                tip: "Delete the current set"
                Accessible.name: "Delete set"
                enabled: navigator.bridge.currentSet > 0 && navigator.bridge.editable
                onClicked: navigator.bridge.intent({ type: "deleteSet" })
            }
        }

        // Roster
        FwTextField {
            id: searchField
            visible: navigator.tab === 1
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s
            Layout.rightMargin: Theme.s
            Layout.topMargin: Theme.xs
            capsule: true
            leftPadding: 28
            placeholderText: "Search performers"
            onTextChanged: navigator.search = text
            Icon { x: 9; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 13; color: Theme.textSecondary }
        }
        ListView {
            visible: navigator.tab === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Theme.xs
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Accessible.role: Accessible.List
            Accessible.name: "Roster"
            model: {
                const rows = []
                const query = navigator.search.toLowerCase()
                const sections = navigator.bridge.sections
                const performers = navigator.bridge.performers
                for (let s = 0; s < sections.length; ++s) {
                    rows.push({ header: true, section: sections[s] })
                    for (const p of performers)
                        if (p.section === s && (query.length === 0 || p.label.toLowerCase().indexOf(query) >= 0))
                            rows.push({ header: false, performer: p, colorIndex: sections[s].colorIndex })
                }
                return rows
            }
            delegate: Item {
                id: rosterRow
                required property var modelData
                width: ListView.view.width
                height: modelData.header ? 30 : 24
                Accessible.role: modelData.header ? Accessible.Heading : Accessible.ListItem
                Accessible.name: modelData.header ? modelData.section.name + ", " + modelData.section.count + " performers" : modelData.performer.label
                // Section header
                RowLayout {
                    visible: rosterRow.modelData.header
                    x: 15
                    width: parent.width - 30
                    height: parent.height
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: rosterRow.modelData.header ? rosterRow.modelData.section.name + " (" + rosterRow.modelData.section.count + ")" : ""
                        elide: Text.ElideRight
                        font.family: Theme.family
                        font.pixelSize: Theme.label
                        font.weight: Font.DemiBold
                        color: Theme.textSecondary
                    }
                    SymbolGlyph {
                        visible: rosterRow.modelData.header
                        symbol: 0
                        color: rosterRow.modelData.header ? Theme.sectionColor(rosterRow.modelData.section.colorIndex) : "white"
                    }
                    Text {
                        text: rosterRow.modelData.header ? rosterRow.modelData.section.prefix : ""
                        font.family: Theme.family
                        font.pixelSize: Theme.caption
                        font.features: Theme.tabular
                        color: Theme.accent
                    }
                    Text {
                        text: "Select"
                        font.family: Theme.family
                        font.pixelSize: Theme.caption
                        color: Theme.accent
                    }
                }
                // Performer
                Rectangle {
                    visible: !rosterRow.modelData.header
                    x: 10
                    width: parent.width - 20
                    height: parent.height
                    radius: 6
                    color: !rosterRow.modelData.header && navigator.bridge.selection.indexOf(rosterRow.modelData.performer.index) >= 0
                           ? Qt.rgba(Theme.selectionFill.r, Theme.selectionFill.g, Theme.selectionFill.b, 0.35) : performerArea.containsMouse ? Theme.hover : "transparent"
                    Row {
                        x: 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        SymbolGlyph {
                            anchors.verticalCenter: parent.verticalCenter
                            symbol: rosterRow.modelData.header ? 0 : rosterRow.modelData.performer.symbol
                            color: Theme.sectionColor(rosterRow.modelData.colorIndex || 0)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: rosterRow.modelData.header ? "" : rosterRow.modelData.performer.label
                            font.family: Theme.family
                            font.pixelSize: Theme.body
                            font.features: Theme.tabular
                            color: Theme.textPrimary
                        }
                    }
                    MouseArea {
                        id: performerArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: mouse => navigator.bridge.intent({ type: "select", performers: [rosterRow.modelData.performer.index],
                                                                      additive: (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0 })
                    }
                }
            }
        }
        RowLayout {
            visible: navigator.tab === 1
            Layout.fillWidth: true
            Layout.margins: Theme.s
            FwButton { small: true; text: "Add Section"; iconName: "people" }
            Item { Layout.fillWidth: true }
            Text {
                text: navigator.bridge.performerCount + " performers"
                font.family: Theme.family
                font.pixelSize: Theme.caption
                font.features: Theme.tabular
                color: Theme.textSecondary
            }
        }
    }
}

import QtQuick
import QtQuick.Layouts

// Sets and roster on a floating sidebar panel (the Mac's NavigatorView).
FwPanel {
    id: navigator
    required property var bridge
    property int tab: 0
    property string search
    readonly property var symbolNames: ["circle", "cross", "square", "triangle", "diamond", "slash"]
    RosterDialogs { id: rosterDialogs; bridge: navigator.bridge }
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
            // Tab reaches the list; Up and Down change the current set, Home and End jump.
            activeFocusOnTab: true
            keyNavigationEnabled: false
            // Home is also the window's go to start; in the list it chooses the first set.
            Keys.onShortcutOverride: event => event.accepted = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && (event.key === Qt.Key_Home || event.key === Qt.Key_End)
            Keys.onUpPressed: navigator.bridge.currentSet = Math.max(0, navigator.bridge.currentSet - 1)
            Keys.onDownPressed: navigator.bridge.currentSet = Math.min(count - 1, navigator.bridge.currentSet + 1)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home) { navigator.bridge.currentSet = 0; event.accepted = true }
                else if (event.key === Qt.Key_End) { navigator.bridge.currentSet = count - 1; event.accepted = true }
            }
            Rectangle {
                parent: sets // on the view itself, not its scrolling content
                anchors.fill: parent
                z: 10
                visible: sets.activeFocus
                color: "transparent"
                radius: Theme.radiusSmall
                border.width: 1.5
                border.color: Theme.focusRing
            }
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
                Accessible.onPressAction: navigator.bridge.currentSet = row.index
                Accessible.onToggleAction: navigator.bridge.currentSet = row.index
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
                                color: row.selected ? Theme.onControl : Theme.textPrimary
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
                                color: row.selected ? Theme.onControl : Theme.textSecondary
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
                            color: row.selected ? (Theme.highContrast ? Theme.onControl : Qt.rgba(1, 1, 1, 0.8)) : Theme.textSecondary
                        }
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.detail
                        elide: Text.ElideRight
                        font.family: Theme.family
                        font.pixelSize: Theme.label
                        font.features: Theme.tabular
                        color: row.selected ? (Theme.highContrast ? Theme.onControl : Qt.rgba(1, 1, 1, 0.8)) : Theme.textSecondary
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
                objectName: "tour.navigator.addSet"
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
                    rows.push({ header: true, section: sections[s], sectionIndex: s })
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
                Accessible.selected: !modelData.header && navigator.bridge.selection.indexOf(modelData.performer.index) >= 0
                // A performer row selects that performer; toggling adds or removes it, as Ctrl-click does.
                Accessible.onPressAction: if (!modelData.header) navigator.bridge.intent({ type: "select", performers: [modelData.performer.index] })
                Accessible.onToggleAction: if (!modelData.header) navigator.bridge.intent({ type: "select", performers: [modelData.performer.index], additive: true })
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
                    // The section's symbol: every member uses it unless given their own.
                    Item {
                        implicitWidth: 18
                        implicitHeight: 18
                        visible: rosterRow.modelData.header
                        Accessible.role: Accessible.Button
                        Accessible.name: "Change the symbol for " + (rosterRow.modelData.header ? rosterRow.modelData.section.name : "")
                        Accessible.onPressAction: if (navigator.bridge.editable) rosterDialogs.editSymbol(rosterRow.modelData.sectionIndex)
                        SymbolGlyph {
                            anchors.centerIn: parent
                            symbol: rosterRow.modelData.header ? Math.max(0, navigator.symbolNames.indexOf(((navigator.bridge.context.sections || [])[rosterRow.modelData.sectionIndex] || {}).symbol)) : 0
                            color: rosterRow.modelData.header ? Theme.sectionColor(rosterRow.modelData.section.colorIndex) : "white"
                        }
                        FwToolTip { visible: symbolMouse.containsMouse; text: "Change the symbol for " + (rosterRow.modelData.header ? rosterRow.modelData.section.name : "") }
                        MouseArea {
                            id: symbolMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: navigator.bridge.editable
                            cursorShape: Qt.PointingHandCursor
                            onClicked: rosterDialogs.editSymbol(rosterRow.modelData.sectionIndex)
                        }
                    }
                    // The section's label letter: changing it relabels the section (T3 → TS3).
                    Text {
                        text: rosterRow.modelData.header ? rosterRow.modelData.section.prefix : ""
                        font.family: "Consolas"
                        font.pixelSize: Theme.caption
                        color: Theme.accent
                        Accessible.role: Accessible.Button
                        Accessible.name: "Change the label letter for " + (rosterRow.modelData.header ? rosterRow.modelData.section.name : "")
                        Accessible.onPressAction: if (navigator.bridge.editable) rosterDialogs.editLetter(rosterRow.modelData.sectionIndex)
                        FwToolTip { visible: letterMouse.containsMouse; text: "Change the label letter for " + (rosterRow.modelData.header ? rosterRow.modelData.section.name : "") }
                        MouseArea {
                            id: letterMouse
                            anchors.fill: parent
                            anchors.margins: -3
                            hoverEnabled: true
                            enabled: navigator.bridge.editable
                            cursorShape: Qt.PointingHandCursor
                            onClicked: rosterDialogs.editLetter(rosterRow.modelData.sectionIndex)
                        }
                    }
                    Text {
                        text: "Select"
                        font.family: Theme.family
                        font.pixelSize: Theme.caption
                        color: Theme.accent
                        Accessible.role: Accessible.Button
                        Accessible.name: "Select " + (rosterRow.modelData.header ? rosterRow.modelData.section.name : "")
                        Accessible.onPressAction: navigator.bridge.intent({ type: "selectSection", section: rosterRow.modelData.sectionIndex })
                        FwToolTip { visible: selectMouse.containsMouse; text: "Select this section. Ctrl-click to add it to the selection." }
                        MouseArea {
                            id: selectMouse
                            anchors.fill: parent
                            anchors.margins: -3
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                const s = rosterRow.modelData.sectionIndex
                                if (mouse.modifiers & Qt.ControlModifier)
                                    navigator.bridge.intent({ type: "select", additive: true, performers: navigator.bridge.performers.filter(p => p.section === s && navigator.bridge.selection.indexOf(p.index) < 0).map(p => p.index) })
                                else
                                    navigator.bridge.intent({ type: "selectSection", section: s })
                            }
                        }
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
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !rosterRow.modelData.header && (navigator.bridge.context.unplacedPerformers || []).indexOf(rosterRow.modelData.performer.index) >= 0
                        name: "question"
                        size: 12
                        color: Theme.warning
                        Accessible.name: "No position"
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
            FwButton { objectName: "tour.roster.add"; small: true; text: "Add Section"; iconName: "people"; enabled: navigator.bridge.editable; onClicked: rosterDialogs.addSection() }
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

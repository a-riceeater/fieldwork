import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Fieldwork

// The Welcome window (the Mac's WelcomeView): the hero and three ways in on the left, recent
// shows on the right; the New Show flow replaces both while creating. Journals left by a crash
// are offered first, one at a time.
Window {
    id: root
    property bool creating: false
    width: 900
    height: 620
    minimumWidth: 760
    minimumHeight: 540
    color: Theme.window
    title: "Welcome to Fieldwork"
    onClosing: App.windowClosed(root)

    Connections {
        target: App
        function onNewShowRequested(step) { root.startNewShow(step) }
    }
    function startNewShow(step) {
        newShow.reset()
        newShow.step = step || 0
        creating = true
    }

    Item {
        anchors.fill: parent
        visible: !root.creating

        // Hero and actions.
        ColumnLayout {
            anchors.left: parent.left
            anchors.right: recents.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0
            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                width: 84; height: 84; radius: 22
                gradient: Gradient {
                    GradientStop { position: 0; color: "#2E8C8E" }
                    GradientStop { position: 1; color: "#173F55" }
                }
                Icon { anchors.centerIn: parent; name: "flag"; size: 40; color: Theme.onAccent }
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 18
                text: "Fieldwork"
                font.family: Theme.family
                font.pixelSize: 34
                font.weight: Font.Bold
                color: Theme.textPrimary
            }
            Text {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 4
                text: "Precise drill, aligned to your music."
                font.family: Theme.family
                font.pixelSize: Theme.title
                color: Theme.textSecondary
            }
            ColumnLayout {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 34
                Layout.fillWidth: false
                Layout.preferredWidth: 340
                Layout.maximumWidth: 340
                spacing: 8
                Tile { iconName: "plus"; heading: "Create Show"; detail: "Pick a field, your ensemble and music"; shortcut: "Ctrl+N"; onClicked: root.startNewShow() }
                Tile { iconName: "folder"; heading: "Open Show…"; detail: "Continue a .fieldwork show or import a .3du drill"; shortcut: "Ctrl+O"; onClicked: openDialog.open() }
                Tile { iconName: "sparkle"; heading: "Try the Sample"; detail: "Explore a finished show with a short tour"; onClicked: App.openSample() }
            }
        }

        // Recent shows.
        Rectangle {
            id: recents
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 300
            color: Theme.sidebar
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 6
                RowLayout {
                    Layout.leftMargin: 6
                    Text {
                        Layout.fillWidth: true
                        text: "Recent Shows"
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        font.weight: Font.DemiBold
                        color: Theme.textSecondary
                    }
                    FwButton {
                        visible: App.recentFiles.length > 0
                        small: true
                        text: "Clear"
                        onClicked: App.clearRecentFiles()
                    }
                }
                ListView {
                    id: recentList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: App.recentFiles
                    keyNavigationEnabled: true
                    Accessible.role: Accessible.List
                    Accessible.name: "Recent shows"
                    delegate: Rectangle {
                        id: recent
                        required property string modelData
                        required property int index
                        width: recentList.width
                        height: 46
                        radius: Theme.radiusField
                        color: recentArea.containsMouse || ListView.isCurrentItem && recentList.activeFocus ? Theme.hover : "transparent"
                        Accessible.role: Accessible.ListItem
                        Accessible.name: App.baseNameOf(modelData)
                        Accessible.description: App.folderOf(modelData)
                        Accessible.onPressAction: App.openPath(modelData)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 10
                            Icon { name: "document"; size: 20; color: Theme.accent }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: App.baseNameOf(recent.modelData)
                                    elide: Text.ElideRight
                                    font.family: Theme.family
                                    font.pixelSize: Theme.body
                                    font.weight: Font.Medium
                                    color: Theme.textPrimary
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: App.folderOf(recent.modelData)
                                    elide: Text.ElideMiddle
                                    font.family: Theme.family
                                    font.pixelSize: Theme.label
                                    color: Theme.textSecondary
                                }
                            }
                        }
                        MouseArea {
                            id: recentArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: App.openPath(recent.modelData)
                        }
                        Keys.onReturnPressed: App.openPath(modelData)
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: recentList.count === 0
                        width: parent.width - 40
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        text: "Shows you open or save appear here."
                        font.family: Theme.family
                        font.pixelSize: Theme.controlText
                        color: Theme.textTertiary
                    }
                }
            }
        }
    }

    NewShowFlow {
        id: newShow
        anchors.fill: parent
        visible: root.creating
        onCancelled: root.creating = false
        onCreated: (choices, audio) => {
            root.creating = false
            App.createShow(choices, audio)
        }
    }

    FileDialog {
        id: openDialog
        title: "Open Show"
        nameFilters: ["Shows and drills (*.fieldwork *.3du)", "Fieldwork shows (*.fieldwork)", "Drills to import (*.3du)"]
        onAccepted: App.open(selectedFile)
    }

    // Crash recovery: the first unresolved journal, as the Mac's launch prompt.
    readonly property var recovery: App.recoveries.length > 0 ? App.recoveries[0] : null
    function offerRecovery() {
        if (recovery !== null && !creating && !recoveryDialog.visible) recoveryDialog.open()
    }
    onRecoveryChanged: Qt.callLater(offerRecovery)
    onCreatingChanged: Qt.callLater(offerRecovery)
    Component.onCompleted: Qt.callLater(offerRecovery)
    FwDialog {
        id: recoveryDialog
        onClosed: Qt.callLater(root.offerRecovery)
        heading: !root.recovery ? "" : root.recovery.unreadable ? "A recovery copy could not be read."
                 : "Recover unsaved changes to “" + root.recovery.title + "”?"
        message: {
            const r = root.recovery
            if (!r) return ""
            if (r.unreadable) return "Fieldwork found a recovery copy it can't read. You can discard it or decide later."
            let text = "Fieldwork closed unexpectedly with " + r.changes + " unsaved change" + (r.changes === 1 ? "" : "s") + "."
            if (r.file && r.file.length > 0) text += " The original file, “" + App.baseNameOf(r.file) + "”, is unchanged until you save."
            if (r.partial) text += " The last change was cut off and is left out."
            return text
        }
        buttons: root.recovery && root.recovery.unreadable
                 ? [{ text: "Decide Later", cancel: true }, { text: "Discard" }]
                 : [{ text: "Decide Later", cancel: true }, { text: "Discard" }, { text: "Recover", prominent: true }]
        onChosen: index => {
            const directory = root.recovery.directory
            if (index === 0) App.postponeRecovery(directory)
            else if (index === 1) App.discardRecovery(directory)
            else App.recover(directory)
        }
    }

    Shortcut { sequences: [StandardKey.New]; enabled: !root.creating; onActivated: root.startNewShow() }
    Shortcut { sequences: [StandardKey.Open]; onActivated: openDialog.open() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: App.quit() }
    Shortcut { sequence: "Escape"; enabled: root.creating; onActivated: root.creating = false }

    component Tile: Rectangle {
        id: tile
        property string iconName
        property string heading
        property string detail
        property string shortcut
        signal clicked()
        Layout.fillWidth: true
        implicitHeight: 58
        radius: Theme.radiusPanel
        color: tileArea.pressed ? Theme.pressed : tileArea.containsMouse || activeFocus ? Theme.hover : Theme.groupFill
        border.width: activeFocus ? 1.5 : 1
        border.color: activeFocus ? Theme.focusRing : Theme.hairline
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: heading
        Accessible.description: detail
        Accessible.onPressAction: clicked()
        Keys.onReturnPressed: clicked()
        Keys.onSpacePressed: clicked()
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 12
            Rectangle {
                width: 32; height: 32; radius: 9
                color: Theme.accentSoft
                Icon { anchors.centerIn: parent; name: tile.iconName; size: 16; color: Theme.accent }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    text: tile.heading
                    font.family: Theme.family
                    font.pixelSize: Theme.body
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                }
                Text {
                    Layout.fillWidth: true
                    text: tile.detail
                    elide: Text.ElideRight
                    font.family: Theme.family
                    font.pixelSize: Theme.label
                    color: Theme.textSecondary
                }
            }
            Text {
                text: tile.shortcut
                font.family: Theme.family
                font.pixelSize: Theme.label
                color: Theme.textTertiary
            }
        }
        MouseArea {
            id: tileArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: tile.clicked()
        }
    }
}

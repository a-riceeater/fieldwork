import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs

// Coordinate sheets (the Mac's ExportSheet): rounding, set charts and private names, a preview of
// the PDF the shared core writes, and Export PDF… to save it. The selection limits who is exported.
FwDialog {
    id: sheet
    required property var bridge
    property real rounding: 0.25
    property bool includeCharts: true
    property bool includeNames: false
    property string key: ""
    /// Where Export PDF… first offers to write, as a file URL.
    property string suggestedFile: ""
    property int pages: 0
    property string error: ""
    property bool rendering: false
    readonly property var roundings: [{ value: 0.25, title: "¼ step" }, { value: 0.5, title: "½ step" }, { value: 1, title: "1 step" }]

    heading: "Coordinate sheets"
    preferredWidth: 720
    buttons: [{ text: "Close", cancel: true }, { text: "Export PDF…", prominent: true }]
    onOpened: render()
    onChosen: index => { if (index === 1 && sheet.pages > 0) saveDialog.open() }
    onRoundingChanged: if (opened) render()
    onIncludeChartsChanged: if (opened) render()
    onIncludeNamesChanged: if (opened) render()

    function render() {
        rendering = true
        bridge.makeCoordinatePdf({ rounding: rounding, includeNames: includeNames, includeSetCharts: includeCharts })
    }
    Connections {
        target: sheet.bridge
        function onCoordinatePdfReady(key, pages, error) {
            sheet.key = key
            sheet.pages = pages
            sheet.error = error
            sheet.rendering = false
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.l
        FwMenuButton {
            text: "Rounding: " + (sheet.roundings.find(r => r.value === sheet.rounding) || sheet.roundings[0]).title
            tip: "Coordinates round to this fraction of a step"
            entries: sheet.roundings.map(r => ({ text: r.title, value: r.value, checked: r.value === sheet.rounding }))
            onPicked: value => sheet.rounding = value
        }
        FwCheck { text: "Set charts"; checked: sheet.includeCharts; onToggled: sheet.includeCharts = checked }
        FwCheck {
            text: "Private names"
            checked: sheet.includeNames
            onToggled: sheet.includeNames = checked
        }
        Item { Layout.fillWidth: true }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 420
        radius: Theme.radiusPanel
        color: Theme.groupFill
        border.color: Theme.hairline
        clip: true
        Accessible.role: Accessible.Pane
        Accessible.name: "Coordinate sheet preview, " + sheet.pages + (sheet.pages === 1 ? " page" : " pages")
        ListView {
            id: preview
            anchors.fill: parent
            anchors.margins: Theme.m
            visible: sheet.error.length === 0 && sheet.pages > 0
            spacing: Theme.m
            model: sheet.pages
            delegate: Image {
                required property int index
                width: preview.width
                // US Letter until the page arrives.
                height: status === Image.Ready ? implicitHeight * width / Math.max(1, implicitWidth) : width * 11 / 8.5
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                source: sheet.key.length > 0 ? "image://pdf/" + sheet.key + "/" + index : ""
                Accessible.role: Accessible.Graphic
                Accessible.name: "Page " + (index + 1)
            }
        }
        FwFact {
            anchors.centerIn: parent
            width: parent.width - 2 * Theme.xl
            visible: sheet.error.length > 0
            iconName: "warning"
            color: Theme.warning
            text: sheet.error
        }
        Text {
            anchors.centerIn: parent
            visible: sheet.rendering && sheet.error.length === 0
            text: "Making the coordinate sheets…"
            font.family: Theme.family
            font.pixelSize: Theme.controlText
            color: Theme.textSecondary
        }
    }
    FwCaption {
        Layout.fillWidth: true
        text: (sheet.bridge.selectionCount === 0 ? "All " + sheet.bridge.performerCount + " performers" : sheet.bridge.selectionCount + " selected performers")
              + (sheet.pages > 0 ? " · " + sheet.pages + (sheet.pages === 1 ? " page" : " pages") : "")
    }

    FileDialog {
        id: saveDialog
        title: "Export Coordinates"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "pdf"
        nameFilters: ["PDF (*.pdf)"]
        selectedFile: sheet.suggestedFile
        onAccepted: sheet.bridge.writePdf(selectedFile, sheet.key)
    }
}

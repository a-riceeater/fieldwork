import QtQuick

// Floating cluster over the canvas: hide panels, fit selection, zoom out, zoom in (the Mac's CanvasToolCluster).
FwGlass {
    id: cluster
    required property var canvas
    property bool focusMode: false
    signal focusToggled()
    padding: 4
    spacing: 2
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Canvas view controls"
    FwIconButton { size: 26; round: true; iconName: cluster.focusMode ? "collapse" : "expand"; tip: cluster.focusMode ? "Show Panels (Ctrl+Shift+F)" : "Hide Panels (Ctrl+Shift+F)"; onClicked: cluster.focusToggled() }
    FwIconButton { size: 26; round: true; iconName: "scope"; tip: "Fit Selection (Ctrl+Alt+0)"; onClicked: cluster.canvas.command("fitSelection") }
    FwIconButton { size: 26; round: true; iconName: "zoomOut"; tip: "Zoom Out (Ctrl+-)"; onClicked: cluster.canvas.command("zoomOut") }
    FwIconButton { size: 26; round: true; iconName: "zoomIn"; tip: "Zoom In (Ctrl+=)"; onClicked: cluster.canvas.command("zoomIn") }
}

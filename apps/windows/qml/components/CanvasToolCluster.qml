import QtQuick

// Floating zoom cluster in the canvas corner, on a raised surface with a one-pixel border.
Rectangle {
    id: cluster
    required property var canvas
    signal focusToggled()
    implicitWidth: row.implicitWidth + 2 * Theme.space1
    implicitHeight: row.implicitHeight + 2 * Theme.space1
    radius: Theme.radiusCluster
    color: Theme.panelRaised
    border.color: Theme.divider
    Accessible.role: Accessible.ToolBar
    Accessible.name: "Canvas view controls"
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.space1
        FwIconButton { iconName: "focus"; tip: "Hide Panels (Ctrl+Shift+F)"; onClicked: cluster.focusToggled() }
        FwIconButton { iconName: "fit"; tip: "Fit Field (Ctrl+0)"; onClicked: cluster.canvas.fit() }
        FwIconButton { iconName: "zoomOut"; tip: "Zoom Out (Ctrl+-)"; onClicked: cluster.canvas.zoomBy(1 / 1.25) }
        FwIconButton { iconName: "zoomIn"; tip: "Zoom In (Ctrl+=)"; onClicked: cluster.canvas.zoomBy(1.25) }
    }
}

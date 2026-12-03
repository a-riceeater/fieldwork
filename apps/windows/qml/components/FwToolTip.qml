import QtQuick
import QtQuick.Templates as T

// Compact tooltip on a raised surface; appears after a short delay, never animates.
T.ToolTip {
    id: tip
    delay: 600
    timeout: 8000
    margins: Theme.space2
    padding: Theme.space3
    topPadding: Theme.space2
    bottomPadding: Theme.space2
    implicitWidth: Math.min(320, contentItem.implicitWidth + leftPadding + rightPadding)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    contentItem: Text {
        text: tip.text
        color: Theme.textPrimary
        font.family: Theme.family
        font.pixelSize: Theme.label
        wrapMode: Text.Wrap
    }
    background: Rectangle {
        color: Theme.panelRaised
        border.color: Theme.divider
        radius: Theme.radiusControl
    }
}

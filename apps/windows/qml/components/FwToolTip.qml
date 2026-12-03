import QtQuick
import QtQuick.Templates as T

// Compact help tag on a raised surface, shown after a short hover like the Mac's .help().
T.ToolTip {
    id: tip
    delay: 700
    timeout: 10000
    margins: Theme.s
    padding: Theme.s
    topPadding: 5
    bottomPadding: 5
    implicitWidth: Math.min(300, contentItem.implicitWidth + leftPadding + rightPadding)
    implicitHeight: contentItem.implicitHeight + topPadding + bottomPadding
    contentItem: Text {
        text: tip.text
        color: Theme.textPrimary
        font.family: Theme.family
        font.pixelSize: Theme.label
        wrapMode: Text.Wrap
    }
    background: Rectangle {
        color: Theme.menu
        border.color: Theme.hairline
        radius: 6
    }
}

import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

// The getting-started tour's bubble (the Mac's CoachMarkOverlay): beside its target, an item whose
// objectName is "tour." plus the step's target id, when one is showing; otherwise at the bottom
// trailing corner with the step's fallback hint. Steps advance as the editor sees each action.
Item {
    id: overlay
    required property var bridge
    /// The window content searched for targets.
    required property Item root
    readonly property var tour: bridge.tour || ({})
    readonly property var step: tour.active ? tour.step : null
    property rect targetRect: Qt.rect(0, 0, 0, 0)
    property bool anchored: false
    readonly property bool below: targetRect.y + targetRect.height + 170 < height

    function find(item, name) {
        if (!item || !item.visible) return null
        if (item.objectName === name) return item
        for (let i = 0; i < item.children.length; ++i) {
            const found = find(item.children[i], name)
            if (found) return found
        }
        return null
    }
    function place() {
        const target = step ? find(root, "tour." + step.target) : null
        anchored = target !== null && target.width > 0
        if (anchored) targetRect = target.mapToItem(overlay, 0, 0, target.width, target.height)
    }
    onStepChanged: place()
    onWidthChanged: place()
    onHeightChanged: place()

    Rectangle {
        id: bubble
        visible: overlay.step !== null
        width: 320
        height: column.implicitHeight + 2 * Theme.m
        x: overlay.anchored ? Math.min(Math.max(overlay.targetRect.x + overlay.targetRect.width / 2, 170), overlay.width - 170) - width / 2
                            : overlay.width - 180 - width / 2
        y: overlay.anchored ? (overlay.below ? overlay.targetRect.y + overlay.targetRect.height + 10 : overlay.targetRect.y - height - 10)
                            : overlay.height - 140 - height / 2
        radius: Theme.radiusPanel
        color: Theme.surface
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.6)
        Behavior on x { NumberAnimation { duration: Theme.motion * 2; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: Theme.motion * 2; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.Dialog
        Accessible.name: overlay.step ? "Getting started, step " + (overlay.tour.index + 1) + " of " + overlay.tour.count + ": " + overlay.step.title : ""
        RectangularShadow {
            z: -1
            anchors.fill: parent
            offset.y: 4
            blur: 20
            radius: parent.radius
            color: Qt.rgba(0, 0, 0, 0.18)
        }
        // Arrow toward the target.
        Rectangle {
            visible: overlay.anchored
            width: 12
            height: 12
            rotation: 45
            color: Theme.surface
            x: Math.min(Math.max(overlay.targetRect.x + overlay.targetRect.width / 2 - bubble.x - 6, 14), bubble.width - 26)
            y: overlay.below ? -6 : bubble.height - 6
        }
        ColumnLayout {
            id: column
            x: Theme.m
            y: Theme.m
            width: parent.width - 2 * Theme.m
            spacing: Theme.s
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: overlay.step ? overlay.step.title : ""
                    font.family: Theme.family
                    font.pixelSize: Theme.body
                    font.weight: Font.DemiBold
                    color: Theme.textPrimary
                }
                FwCaption { text: overlay.step ? (overlay.tour.index + 1) + " of " + overlay.tour.count : "" }
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: overlay.step ? (overlay.anchored ? overlay.step.body : overlay.step.body + " " + overlay.step.fallback) : ""
                font.family: Theme.family
                font.pixelSize: Theme.controlText
                color: Theme.textPrimary
            }
            RowLayout {
                Layout.fillWidth: true
                FwButton { small: true; text: "Back"; enabled: !!overlay.tour.canGoBack; onClicked: overlay.bridge.intent({ type: "tourBack" }) }
                Item { Layout.fillWidth: true }
                FwButton { small: true; text: "Skip"; onClicked: overlay.bridge.intent({ type: "tourSkip" }) }
                FwButton { small: true; text: "Close"; onClicked: overlay.bridge.intent({ type: "tourDismiss" }) }
            }
        }
    }
}

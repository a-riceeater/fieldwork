import QtQuick
import QtQuick.Effects

// A capsule switcher whose raised thumb slides to the chosen option (the Mac's CapsuleTabs).
Rectangle {
    id: control
    property var tabs: []
    property int currentIndex: 0
    property string title
    signal activated(int index)
    function choose(index) {
        if (index < 0 || index >= tabs.length) return
        currentIndex = index
        activated(index)
    }

    implicitHeight: 29
    implicitWidth: 200
    radius: height / 2
    color: Theme.primary(0.07)
    Accessible.role: Accessible.PageTabList
    Accessible.name: title
    // Tab reaches the switcher; Left and Right choose the neighboring option.
    activeFocusOnTab: true
    // Left and Right are also the window's previous and next set; here they choose a tab.
    Keys.onShortcutOverride: event => event.accepted = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)
    Keys.onLeftPressed: choose(currentIndex - 1)
    Keys.onRightPressed: choose(currentIndex + 1)
    border.width: activeFocus ? 1.5 : 0
    border.color: Theme.focusRing

    readonly property real tabWidth: (width - 4 - 2 * (tabs.length - 1)) / Math.max(1, tabs.length)

    RectangularShadow {
        anchors.fill: thumb
        offset.y: 1
        blur: 4
        radius: thumb.radius
        color: Qt.rgba(0, 0, 0, 0.18)
    }
    Rectangle {
        id: thumb
        x: 2 + control.currentIndex * (control.tabWidth + 2)
        y: 2
        width: control.tabWidth
        height: control.height - 4
        radius: height / 2
        color: Theme.thumb
        Behavior on x { NumberAnimation { duration: Theme.animate(250); easing.type: Easing.OutCubic } }
    }
    Row {
        x: 2
        y: 2
        spacing: 2
        Repeater {
            model: control.tabs
            delegate: Item {
                required property string modelData
                required property int index
                width: control.tabWidth
                height: control.height - 4
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData
                Accessible.selected: index === control.currentIndex
                // Narrator and UI Automation choose a tab through these, as a click does.
                function choose() { control.choose(index) }
                Accessible.onPressAction: choose()
                Accessible.onToggleAction: choose()
                Text {
                    anchors.centerIn: parent
                    text: parent.modelData
                    font.family: Theme.family
                    font.pixelSize: Theme.controlText
                    font.weight: parent.index === control.currentIndex ? Font.DemiBold : Font.Medium
                    color: parent.index === control.currentIndex ? (Theme.highContrast ? Theme.onControl : Theme.textPrimary) : Theme.textSecondary
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: parent.choose()
                }
            }
        }
    }
}

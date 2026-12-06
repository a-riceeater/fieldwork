import QtQuick

// A small indeterminate progress ring (the Mac's small ProgressView). Holds still when the
// system asks for reduced motion; the text beside it says what is running.
Item {
    id: spinner
    property bool running: true
    property int size: 14
    implicitWidth: size
    implicitHeight: size
    Accessible.role: Accessible.Animation
    Accessible.name: "In progress"

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Theme.primary(0.18)
    }
    Item {
        id: arc
        anchors.fill: parent
        Rectangle {
            width: 4
            height: 4
            radius: 2
            x: (spinner.size - width) / 2
            y: 0
            color: Theme.control
        }
        RotationAnimator on rotation {
            from: 0
            to: 360
            duration: 900
            loops: Animation.Infinite
            running: spinner.running && spinner.visible && !Theme.reduceMotion
        }
    }
}

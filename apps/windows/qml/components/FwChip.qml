import QtQuick

// A small rounded tag such as a rehearsal mark or a warning count.
Rectangle {
    property alias text: label.text
    property color ink: Theme.accent
    property color fill: Theme.accentSoft
    property int fontSize: Theme.caption
    implicitWidth: label.implicitWidth + 12
    implicitHeight: label.implicitHeight + 2
    radius: height / 2
    color: fill
    Text {
        id: label
        anchors.centerIn: parent
        font.family: Theme.family
        font.pixelSize: parent.fontSize
        font.weight: Font.Bold
        font.features: Theme.tabular
        color: parent.ink
    }
}

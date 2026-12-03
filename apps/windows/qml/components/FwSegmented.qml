import QtQuick

// Segmented control for mutually exclusive choices (tools, field style, rate). Each segment is
// {icon, text, tip}; icon-only segments are square.
Rectangle {
    id: control
    property var segments: []
    property int currentIndex: 0
    property int size: Theme.controlStandard
    property string title
    signal activated(int index)

    implicitHeight: size
    implicitWidth: row.implicitWidth + 2
    radius: Theme.radiusControl
    color: Theme.control
    Accessible.role: Accessible.PageTabList
    Accessible.name: title

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 0
        Repeater {
            model: control.segments
            delegate: FwSegment {
                required property var modelData
                required property int index
                height: control.size - 2
                iconName: modelData.icon || ""
                text: modelData.text || ""
                tip: modelData.tip || modelData.text || ""
                checked: index === control.currentIndex
                onClicked: {
                    control.currentIndex = index
                    control.activated(index)
                }
            }
        }
    }
}

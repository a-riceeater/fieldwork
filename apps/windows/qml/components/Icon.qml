import QtQuick
import QtQuick.Shapes

// Original 16 px icons: 1.5 px strokes on a pixel grid, colored by the theme. Paths are in a
// 16 × 16 box; `filled` icons fill instead of stroke.
Item {
    id: icon
    property string name
    property color color: Theme.textPrimary
    property real size: 16

    implicitWidth: size
    implicitHeight: size

    readonly property var paths: ({
        "info": "M13.5 8 A5.5 5.5 0 1 1 2.5 8 A5.5 5.5 0 1 1 13.5 8 Z M8 7.2 V11.5 M8 4.6 V5.4",
        "lock": "M4 7.5 H12 V13.5 H4 Z M5.5 7.5 V5.5 C5.5 2.5 10.5 2.5 10.5 5.5 V7.5",
        "undo": "M5.5 3.5 L2.5 6.5 L5.5 9.5 M2.5 6.5 H10 C12.2 6.5 13.5 8 13.5 10 C13.5 12 12.2 13.5 10 13.5 H7",
        "redo": "M10.5 3.5 L13.5 6.5 L10.5 9.5 M13.5 6.5 H6 C3.8 6.5 2.5 8 2.5 10 C2.5 12 3.8 13.5 6 13.5 H9",
        "select": "M4.5 2.5 L4.5 12.5 L7 10.2 L8.8 13.8 L10.6 13 L8.8 9.4 L12 9.2 Z",
        "line": "M3.5 12.5 L12.5 3.5 M2.5 11.5 H4.5 V13.5 H2.5 Z M11.5 2.5 H13.5 V4.5 H11.5 Z",
        "arc": "M2.5 12.5 C3.5 5.5 12.5 5.5 13.5 12.5",
        "text": "M3 3.5 H13 M8 3.5 V13 M6 13 H10",
        "curve": "M2.5 11.5 C5 2.5 8.5 13.5 13.5 4.5",
        "snap": "M2.5 2.5 H13.5 V13.5 H2.5 Z M6.2 2.5 V13.5 M9.8 2.5 V13.5 M2.5 6.2 H13.5 M2.5 9.8 H13.5",
        "circles": "M7 5 A2 2 0 1 1 3 5 A2 2 0 1 1 7 5 Z M13 5 A2 2 0 1 1 9 5 A2 2 0 1 1 13 5 Z M7 11 A2 2 0 1 1 3 11 A2 2 0 1 1 7 11 Z M13 11 A2 2 0 1 1 9 11 A2 2 0 1 1 13 11 Z",
        "tag": "M2.5 2.5 H8 L13.5 8 L8 13.5 L2.5 8 Z M6.3 5.5 A0.8 0.8 0 1 1 4.7 5.5 A0.8 0.8 0 1 1 6.3 5.5 Z",
        "export": "M8 2.5 V10 M5 5.5 L8 2.5 L11 5.5 M3.5 8.5 V13.5 H12.5 V8.5",
        "play": "M4.5 2.8 L13 8 L4.5 13.2 Z",
        "pause": "M4.5 3 H7 V13 H4.5 Z M9 3 H11.5 V13 H9 Z",
        "plus": "M8 3 V13 M3 8 H13",
        "minus": "M3 8 H13",
        "search": "M11.5 7 A4.5 4.5 0 1 1 2.5 7 A4.5 4.5 0 1 1 11.5 7 Z M10.3 10.3 L13.5 13.5",
        "zoomIn": "M11.5 7 A4.5 4.5 0 1 1 2.5 7 A4.5 4.5 0 1 1 11.5 7 Z M10.3 10.3 L13.5 13.5 M5 7 H9 M7 5 V9",
        "zoomOut": "M11.5 7 A4.5 4.5 0 1 1 2.5 7 A4.5 4.5 0 1 1 11.5 7 Z M10.3 10.3 L13.5 13.5 M5 7 H9",
        "fit": "M2.5 5.5 V2.5 H5.5 M10.5 2.5 H13.5 V5.5 M13.5 10.5 V13.5 H10.5 M5.5 13.5 H2.5 V10.5 M10 8 A2 2 0 1 1 6 8 A2 2 0 1 1 10 8 Z",
        "focus": "M2.5 6 V2.5 H6 M10 2.5 H13.5 V6 M13.5 10 V13.5 H10 M6 13.5 H2.5 V10",
        "flag": "M3.5 14 V2.5 M3.5 3 H12.5 L10.5 6 L12.5 9 H3.5",
        "person": "M10.5 5 A2.5 2.5 0 1 1 5.5 5 A2.5 2.5 0 1 1 10.5 5 Z M3 14 C3 11 5.2 9.5 8 9.5 C10.8 9.5 13 11 13 14",
        "people": "M8 5 A2 2 0 1 1 4 5 A2 2 0 1 1 8 5 Z M1.5 13 C1.5 10.5 3.5 9.2 6 9.2 C8.5 9.2 10.5 10.5 10.5 13 M12.5 5.5 A1.8 1.8 0 1 1 8.9 5.5 M11.5 9.3 C13.3 9.6 14.5 10.8 14.5 13",
        "metronome": "M5 13.5 L7 2.5 H9 L11 13.5 Z M8 10.5 L12 4",
        "path": "M2.5 13.5 C2.5 8 6 8 8 8 C10 8 13.5 8 13.5 2.5 M11.5 4 L13.5 2.5 L14.5 4.7",
        "warning": "M8 2.5 L14 13.5 H2 Z M8 6.5 V9.5 M8 11.3 V11.6",
        "chevronDown": "M4.5 6.5 L8 10 L11.5 6.5",
        "chevronRight": "M6.5 4.5 L10 8 L6.5 11.5",
        "moon": "M13 9.5 A5.5 5.5 0 1 1 6.5 3 A4.5 4.5 0 0 0 13 9.5 Z",
        "waveform": "M2 8 H3 M4.5 5.5 V10.5 M7 3 V13 M9.5 5 V11 M12 6.5 V9.5 M14 8 H14.5",
        "note": "M3.5 2.5 H10 L12.5 5 V13.5 H3.5 Z M5.5 7 H10.5 M5.5 9.5 H10.5 M5.5 12 H8.5",
        "close": "M4 4 L12 12 M12 4 L4 12",
        "expand": "M9.5 2.5 H13.5 V6.5 M13.5 2.5 L9 7 M6.5 13.5 H2.5 V9.5 M2.5 13.5 L7 9",
        "collapse": "M9 3 V7 H13 M9 7 L13.5 2.5 M7 13 V9 H3 M7 9 L2.5 13.5",
        "scope": "M12.5 8 A4.5 4.5 0 1 1 3.5 8 A4.5 4.5 0 1 1 12.5 8 Z M8 1.5 V4 M8 12 V14.5 M1.5 8 H4 M12 8 H14.5",
        "scissors": "M6 4.5 A1.8 1.8 0 1 1 2.4 4.5 A1.8 1.8 0 1 1 6 4.5 Z M6 11.5 A1.8 1.8 0 1 1 2.4 11.5 A1.8 1.8 0 1 1 6 11.5 Z M5.6 5.4 L13.5 11.5 M5.6 10.6 L13.5 4.5",
        "trash": "M3 4.5 H13 M6.5 4.5 V3 H9.5 V4.5 M4.5 4.5 L5.2 13.5 H10.8 L11.5 4.5 M6.8 7 V11 M9.2 7 V11",
        "pencil": "M10.5 2.5 L13.5 5.5 L6 13 H3 V10 Z M9 4 L12 7",
        "dotsGrid": "M2.5 3.5 A1 1 0 1 1 4.5 3.5 A1 1 0 1 1 2.5 3.5 Z M7 3.5 A1 1 0 1 1 9 3.5 A1 1 0 1 1 7 3.5 Z M11.5 3.5 A1 1 0 1 1 13.5 3.5 A1 1 0 1 1 11.5 3.5 Z M2.5 8 A1 1 0 1 1 4.5 8 A1 1 0 1 1 2.5 8 Z M7 8 A1 1 0 1 1 9 8 A1 1 0 1 1 7 8 Z M11.5 8 A1 1 0 1 1 13.5 8 A1 1 0 1 1 11.5 8 Z M2.5 12.5 A1 1 0 1 1 4.5 12.5 A1 1 0 1 1 2.5 12.5 Z M7 12.5 A1 1 0 1 1 9 12.5 A1 1 0 1 1 7 12.5 Z M11.5 12.5 A1 1 0 1 1 13.5 12.5 A1 1 0 1 1 11.5 12.5 Z",
        "backwardEnd": "M3.5 3 V13 M13 3.2 L5.5 8 L13 12.8 Z",
        "forwardEnd": "M12.5 3 V13 M3 3.2 L10.5 8 L3 12.8 Z",
        "pin": "M5.5 2.5 H10.5 M6.5 2.5 V6.5 L4.5 9.5 H11.5 L9.5 6.5 V2.5 M8 9.5 V14",
        "flagFill": "M3.5 14 V2.5 M3.5 3 H12.5 L10.5 6 L12.5 9 H3.5 Z",
        "flagCheckered": "M3.5 14 V2.5 M3.5 3 H12.5 V9 H3.5 M6.5 3 V9 M9.5 3 V9 M3.5 6 H12.5",
        "figure": "M9.5 3 A1.5 1.5 0 1 1 6.5 3 A1.5 1.5 0 1 1 9.5 3 Z M8 6 V10 M5.5 7.5 H10.5 M8 10 L6 14 M8 10 L10 14",
        "noteAdd": "M3.5 2.5 H9.5 L12 5 V8 M3.5 2.5 V13.5 H8 M5.5 6.5 H9.5 M5.5 9 H8 M12 10 V14.5 M9.8 12.2 H14.2",
        "folder": "M2 4.5 V12.5 H14 V5.5 H7.5 L6 3.5 H2 Z",
        "document": "M4 2 H9.5 L12.5 5 V14 H4 Z M9.5 2 V5 H12.5",
        "sparkle": "M8 2 L9.3 6.7 L14 8 L9.3 9.3 L8 14 L6.7 9.3 L2 8 L6.7 6.7 Z",
        "check": "M3.5 8.5 L6.5 11.5 L12.5 4.5",
        "upDown": "M5 6 L8 3 L11 6 M5 10 L8 13 L11 10",
        "chevronUp": "M4.5 9.5 L8 6 L11.5 9.5",
        "share": "M8 2 V9.5 M5 5 L8 2 L11 5 M5.5 7 H3.5 V14 H12.5 V7 H10.5",
        "xmarkCircle": "M14 8 A6 6 0 1 1 2 8 A6 6 0 1 1 14 8 Z M5.8 5.8 L10.2 10.2 M10.2 5.8 L5.8 10.2",
        "question": "M14 8 A6 6 0 1 1 2 8 A6 6 0 1 1 14 8 Z M6.2 6.3 C6.2 4.2 9.8 4.2 9.8 6.3 C9.8 7.8 8 7.9 8 9.5 M8 11.4 V11.6"
    })
    // Icons drawn filled rather than stroked; `fillParts` icons stroke their outline and fill a part.
    readonly property bool filled: ["play", "pause", "dotsGrid", "flagFill", "pin"].indexOf(name) >= 0
    readonly property var fillParts: ({
        "backwardEnd": "M13 3.2 L5.5 8 L13 12.8 Z",
        "forwardEnd": "M3 3.2 L10.5 8 L3 12.8 Z",
        "warningFill": ""
    })

    Shape {
        anchors.centerIn: parent
        width: 16
        height: 16
        scale: icon.size / 16
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.name === "pin" || icon.name === "flagFill" ? icon.color : icon.filled ? "transparent" : icon.color
            fillColor: icon.filled ? icon.color : "transparent"
            strokeWidth: 1.5
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.paths[icon.name] || "" }
        }
        ShapePath {
            strokeColor: "transparent"
            fillColor: icon.color
            PathSvg { path: icon.fillParts[icon.name] || "" }
        }
    }
}

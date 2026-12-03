import QtQuick
import QtQuick.Shapes

// A performer symbol in a section color, drawn like the field canvas draws it
// (circle, cross, square, triangle, diamond, slash).
Shape {
    id: glyph
    property int symbol: 0
    property color color: "white"
    property real size: 9
    width: size
    height: size
    preferredRendererType: Shape.CurveRenderer
    readonly property real r: size / 2
    readonly property bool stroked: symbol === 1 || symbol === 5
    readonly property var paths: [
        `M ${r} 0 A ${r} ${r} 0 1 1 ${r} ${size} A ${r} ${r} 0 1 1 ${r} 0 Z`,
        `M 0 0 L ${size} ${size} M 0 ${size} L ${size} 0`,
        `M ${r * 0.1} ${r * 0.1} H ${size - r * 0.1} V ${size - r * 0.1} H ${r * 0.1} Z`,
        `M ${r} 0 L ${size} ${r * 1.8} L 0 ${r * 1.8} Z`,
        `M ${r} 0 L ${size} ${r} L ${r} ${size} L 0 ${r} Z`,
        `M 0 ${size} L ${size} 0`
    ]
    ShapePath {
        strokeColor: glyph.stroked ? glyph.color : "transparent"
        strokeWidth: Math.max(1.5, glyph.r * 0.35)
        capStyle: ShapePath.RoundCap
        fillColor: glyph.stroked ? "transparent" : glyph.color
        PathSvg { path: glyph.paths[glyph.symbol] || glyph.paths[0] }
    }
}

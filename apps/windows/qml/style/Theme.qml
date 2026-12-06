pragma Singleton
import QtQuick

// Fieldwork design tokens, mirrored from design/tokens.json and the Mac's Tokens.swift so the
// Windows window matches the Mac one: same colors, radii, spacing and type scale. Generated
// from the JSON in W3; hand-written for the prototype.
QtObject {
    // The app-wide appearance (System, Light or Dark), shared by every window.
    readonly property bool dark: highContrast ? isDarkColor(hc.window) : App.dark
    // Windows accessibility settings. A contrast theme replaces every token with the theme's own
    // system colors: solid ink instead of translucent fills, and hairlines drawn in full text color.
    readonly property bool reduceMotion: App.reduceMotion
    readonly property bool highContrast: App.highContrast
    readonly property var hc: App.contrastColors
    function isDarkColor(c) { const k = Qt.color(c); return 0.299 * k.r + 0.587 * k.g + 0.114 * k.b < 0.5 }

    // Surfaces.
    readonly property color window: highContrast ? hc.window : dark ? "#13151B" : "#F5F6FA"
    readonly property color surface: highContrast ? hc.window : dark ? "#20232D" : "#FFFFFF"
    // The Mac sidebar material over the window, made opaque: navigator and inspector panels.
    readonly property color sidebar: highContrast ? hc.window : dark ? "#25272F" : "#ECEEF2"
    readonly property color menu: highContrast ? hc.window : dark ? "#2B2E38" : "#FFFFFF"
    // "Color.primary.opacity(x)": translucent primary ink for fills and hairlines.
    function primary(alpha) {
        // Faint fills drop out; stronger ink (borders, rings) is drawn solid in the text color.
        if (highContrast) { const t = Qt.color(hc.text); return Qt.rgba(t.r, t.g, t.b, alpha < 0.2 ? 0 : 1) }
        return dark ? Qt.rgba(1, 1, 1, alpha) : Qt.rgba(0, 0, 0, alpha)
    }
    readonly property color fieldFill: highContrast ? hc.window : primary(0.07)
    readonly property color groupFill: primary(0.05)
    readonly property color hairline: highContrast ? hc.text : primary(0.08)
    readonly property color separator: highContrast ? hc.text : primary(0.1)
    readonly property color hover: highContrast ? "transparent" : primary(0.06)
    readonly property color pressed: highContrast ? "transparent" : primary(0.12)
    // The raised thumb of a capsule switcher.
    readonly property color thumb: highContrast ? hc.highlight : dark ? "#3B404E" : "#FFFFFF"
    // Toolbar and floating clusters (the Mac's glass), made opaque.
    readonly property color glass: highContrast ? hc.window : dark ? "#262930" : "#FFFFFF"
    readonly property color glassBorder: highContrast ? hc.text : dark ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(0, 0, 0, 0.08)
    readonly property color secondaryButton: highContrast ? hc.buttonFace : dark ? Qt.rgba(0, 0, 0, 0.3) : "#FFFFFF"

    // Text.
    readonly property color textPrimary: highContrast ? hc.text : dark ? "#F1F3F8" : "#161820"
    readonly property color textSecondary: highContrast ? hc.text : dark ? "#ABB3C5" : "#626775"
    readonly property color textTertiary: highContrast ? hc.disabledText : dark ? Qt.rgba(1, 1, 1, 0.3) : Qt.rgba(0, 0, 0, 0.3)

    // Fieldwork accent, and the control accent macOS draws selected rows, toggles and
    // prominent buttons in.
    readonly property color accent: highContrast ? hc.hotlight : "#5DD2D4"
    readonly property color accentSoft: highContrast ? hc.window : Qt.rgba(0.365, 0.824, 0.831, 0.18)
    readonly property color control: highContrast ? hc.highlight : dark ? "#0A84FF" : "#007AFF"
    readonly property color selectionFill: highContrast ? hc.highlight : dark ? "#1A6CE3" : "#0A68E0"
    readonly property color warning: highContrast ? hc.text : dark ? "#FFC46A" : "#A95F00"
    readonly property color warningSoft: highContrast ? hc.window : dark ? Qt.rgba(1, 0.77, 0.42, 0.14) : Qt.rgba(0.66, 0.37, 0, 0.14)
    readonly property color error: highContrast ? hc.text : dark ? "#FF8E9A" : "#B92D41"
    readonly property color focusRing: highContrast ? hc.text : accent
    // Ink on control-colored fills (prominent buttons, checked boxes, selected rows).
    readonly property color onControl: highContrast ? hc.highlightText : "#FFFFFF"
    readonly property color onAccent: highContrast ? hc.window : "#FFFFFF"

    readonly property var sectionPalette: ["#82A7FF", "#FFC46A", "#7FD6B4", "#F29CC6", "#B8A6FF",
                                           "#FF9F7A", "#9FD4FF", "#E4E07C", "#C3C8D4", "#8EE08E"]
    function sectionColor(index) { return sectionPalette[((index % 10) + 10) % 10] }

    // Geometry (Tokens.Space, Tokens.Radius, Tokens.Layout).
    readonly property int xs: 4
    readonly property int s: 8
    readonly property int m: 12
    readonly property int l: 16
    readonly property int xl: 24
    readonly property int radiusField: 7
    readonly property int radiusSmall: 10
    readonly property int radiusPanel: 12
    readonly property int radiusGroup: 14
    readonly property int radiusFloating: 18
    readonly property int radiusCluster: 20
    readonly property int panelInset: 6
    readonly property int divider: 4
    readonly property int navigatorWidth: 220
    readonly property int inspectorWidth: 260
    readonly property int timelineHeight: 180
    readonly property int statusHeight: 22
    readonly property int toolbarHeight: 52

    // Type: Inter in place of SF Pro, tabular digits wherever numbers change.
    readonly property string family: "Inter"
    readonly property int title: 15
    readonly property int body: 13
    readonly property int controlText: 12
    readonly property int label: 11
    readonly property int caption: 10
    readonly property var tabular: ({ "tnum": 1 })

    // Animations drop out when Windows animation effects are off.
    readonly property int motion: reduceMotion ? 0 : 150
    function animate(ms) { return reduceMotion ? 0 : ms }
}

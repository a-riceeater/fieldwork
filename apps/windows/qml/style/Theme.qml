pragma Singleton
import QtQuick

// Fieldwork design tokens, mirrored from design/tokens.json and the Mac's Tokens.swift so the
// Windows window matches the Mac one: same colors, radii, spacing and type scale. Generated
// from the JSON in W3; hand-written for the prototype.
QtObject {
    // The app-wide appearance (System, Light or Dark), shared by every window.
    readonly property bool dark: App.dark

    // Surfaces.
    readonly property color window: dark ? "#13151B" : "#F5F6FA"
    readonly property color surface: dark ? "#20232D" : "#FFFFFF"
    // The Mac sidebar material over the window, made opaque: navigator and inspector panels.
    readonly property color sidebar: dark ? "#25272F" : "#ECEEF2"
    readonly property color menu: dark ? "#2B2E38" : "#FFFFFF"
    // "Color.primary.opacity(x)": translucent primary ink for fills and hairlines.
    function primary(alpha) { return dark ? Qt.rgba(1, 1, 1, alpha) : Qt.rgba(0, 0, 0, alpha) }
    readonly property color fieldFill: primary(0.07)
    readonly property color groupFill: primary(0.05)
    readonly property color hairline: primary(0.08)
    readonly property color separator: primary(0.1)
    readonly property color hover: primary(0.06)
    readonly property color pressed: primary(0.12)
    // The raised thumb of a capsule switcher.
    readonly property color thumb: dark ? "#3B404E" : "#FFFFFF"
    // Toolbar and floating clusters (the Mac's glass), made opaque.
    readonly property color glass: dark ? "#262930" : "#FFFFFF"
    readonly property color glassBorder: dark ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(0, 0, 0, 0.08)
    readonly property color secondaryButton: dark ? Qt.rgba(0, 0, 0, 0.3) : "#FFFFFF"

    // Text.
    readonly property color textPrimary: dark ? "#F1F3F8" : "#161820"
    readonly property color textSecondary: dark ? "#ABB3C5" : "#626775"
    readonly property color textTertiary: dark ? Qt.rgba(1, 1, 1, 0.3) : Qt.rgba(0, 0, 0, 0.3)

    // Fieldwork accent, and the control accent macOS draws selected rows, toggles and
    // prominent buttons in.
    readonly property color accent: "#5DD2D4"
    readonly property color accentSoft: Qt.rgba(0.365, 0.824, 0.831, 0.18)
    readonly property color control: dark ? "#0A84FF" : "#007AFF"
    readonly property color selectionFill: dark ? "#1A6CE3" : "#0A68E0"
    readonly property color warning: dark ? "#FFC46A" : "#A95F00"
    readonly property color warningSoft: dark ? Qt.rgba(1, 0.77, 0.42, 0.14) : Qt.rgba(0.66, 0.37, 0, 0.14)
    readonly property color error: dark ? "#FF8E9A" : "#B92D41"
    readonly property color focusRing: accent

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

    readonly property int motion: 150
}

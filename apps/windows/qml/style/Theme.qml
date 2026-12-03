pragma Singleton
import QtQuick

// Fieldwork for Windows design tokens (docs/WINDOWS_PLAN.md §12). Generated from
// design/tokens.json in W3; hand-written for the W0 visual prototype.
QtObject {
    property bool dark: true

    // Surfaces: value hierarchy instead of shadows.
    readonly property color base: dark ? "#111318" : "#E8EBF0"
    readonly property color panel: dark ? "#181B22" : "#F3F4F7"
    readonly property color panelRaised: dark ? "#1F232C" : "#FFFFFF"
    readonly property color control: dark ? "#262B35" : "#E4E7ED"
    readonly property color controlHover: dark ? "#2E3440" : "#D9DDE5"
    readonly property color controlPressed: dark ? "#353C4A" : "#CDD2DC"
    readonly property color divider: dark ? "#2A2F3A" : "#D0D5DE"
    readonly property color field: dark ? "#141820" : "#FFFFFF"
    readonly property color textPrimary: dark ? "#E8EBF2" : "#161820"
    readonly property color textSecondary: dark ? "#9AA3B5" : "#5A6070"
    readonly property color textDisabled: dark ? "#5B6372" : "#A0A6B2"
    readonly property color accent: "#5DD2D4"
    // The shared accent is too light for text and outlines on light surfaces.
    readonly property color accentInk: dark ? "#5DD2D4" : "#14898B"
    readonly property color accentFill: dark ? Qt.rgba(0.365, 0.824, 0.831, 0.16) : Qt.rgba(0.08, 0.54, 0.55, 0.12)
    readonly property color selection: dark ? Qt.rgba(0.365, 0.824, 0.831, 0.22) : Qt.rgba(0.08, 0.54, 0.55, 0.16)
    readonly property color warning: dark ? "#FFC46A" : "#A95F00"
    readonly property color focusRing: accentInk

    readonly property var sectionPalette: ["#82A7FF", "#FFC46A", "#7FD6B4", "#F29CC6", "#B8A6FF",
                                           "#FF9F7A", "#9FD4FF", "#E4E07C", "#C3C8D4", "#8EE08E"]

    // Geometry.
    readonly property int controlDense: 22
    readonly property int controlStandard: 26
    readonly property int controlProminent: 30
    readonly property int radiusControl: 3
    readonly property int radiusPanel: 4
    readonly property int radiusCluster: 6
    readonly property int space1: 2
    readonly property int space2: 4
    readonly property int space3: 6
    readonly property int space4: 8
    readonly property int space5: 12
    readonly property int space6: 16

    // Type: Inter with tabular numbers wherever digits can change.
    readonly property string family: "Inter"
    readonly property int body: 12
    readonly property int label: 11
    readonly property int caption: 10
    readonly property var tabular: ({ "tnum": 1 })

    readonly property int motion: 100
}

import Foundation
#if canImport(CoreGraphics)
// Apple's CGPoint, CGRect and CGFloat members (zero, width, contains, ...) come from the CoreGraphics
// overlay, which the macOS 26 SDK no longer brings in through Foundation alone.
import CoreGraphics
#endif
import DrillTiming
import DrillCore

/// World (meters, +y toward the back sideline) ↔ view (points, non-flipped,
/// +y up) transform. The audience is at the bottom of the canvas.
public struct CanvasTransform: Equatable, Sendable {
    /// Points per meter.
    public var scale: CGFloat = 8
    /// World point shown at the view's center.
    public var center = Point2.zero

    public init(scale: CGFloat = 8, center: Point2 = .zero) {
        self.scale = scale
        self.center = center
    }

    public func toView(_ p: Point2, in bounds: CGRect) -> CGPoint {
        CGPoint(x: bounds.midX + CGFloat(p.x - center.x) * scale, y: bounds.midY + CGFloat(p.y - center.y) * scale)
    }

    public func toWorld(_ v: CGPoint, in bounds: CGRect) -> Point2 {
        Point2(center.x + Double((v.x - bounds.midX) / scale), center.y + Double((v.y - bounds.midY) / scale))
    }

    /// Zooms by `factor`, keeping the world point under `anchor` fixed.
    public mutating func zoom(by factor: CGFloat, at anchor: CGPoint, in bounds: CGRect) {
        let before = toWorld(anchor, in: bounds)
        scale = min(max(scale * factor, 1), 200)
        let after = toWorld(anchor, in: bounds)
        center = center + (before - after)
    }

    public static func fit(_ rect: Rect2, in bounds: CGRect, margin: CGFloat = 32) -> CanvasTransform {
        guard rect.width > 0, rect.height > 0, bounds.width > 2 * margin, bounds.height > 2 * margin else { return CanvasTransform() }
        let s = min((bounds.width - 2 * margin) / CGFloat(rect.width), (bounds.height - 2 * margin) / CGFloat(rect.height))
        return CanvasTransform(scale: max(s, 1), center: rect.center)
    }
}

extension CGPoint {
    public func distance(to p: CGPoint) -> CGFloat { hypot(x - p.x, y - p.y) }

    /// Distance to the segment from `a` to `b`.
    public func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(to: a) }
        let t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / lengthSquared))
        return distance(to: CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }
}

/// One-shot requests from the editor to the canvas view.
public enum CanvasViewCommand: String, Equatable, Sendable {
    case fitField, fitSelection, zoomIn, zoomOut
}

public struct CanvasDot: Equatable, Sendable {
    public var id: PerformerID
    public var label: String
    public var point: Point2
    public var colorIndex: Int
    public var symbol: PerformerSymbol
    public var selected: Bool

    public init(id: PerformerID, label: String, point: Point2, colorIndex: Int, symbol: PerformerSymbol, selected: Bool) {
        self.id = id
        self.label = label
        self.point = point
        self.colorIndex = colorIndex
        self.symbol = symbol
        self.selected = selected
    }
}

/// A text box on the field. `position` is its top-left corner in meters.
public struct CanvasNote: Equatable, Sendable {
    public var id: NoteID
    public var text: String
    public var position: Point2
    public var focused: Bool

    public init(id: NoteID, text: String, position: Point2, focused: Bool) {
        self.id = id
        self.text = text
        self.position = position
        self.focused = focused
    }
}

public struct CanvasForm: Equatable, Sendable {
    public var id: FormID
    public var geometry: FormGeometry
    public var members: Set<PerformerID>
    public var memberCount: Int { members.count }

    public init(id: FormID, geometry: FormGeometry, members: Set<PerformerID>) {
        self.id = id
        self.geometry = geometry
        self.members = members
    }
}

/// A performer's route through the move into the shown set: their stored path,
/// or one straight line. The canvas resolves it for drawing and edit previews.
public struct CanvasPath: Equatable, Sendable {
    public var id: PerformerID
    public var start: Point2
    public var segments: [PathSegment]
    /// Shows waypoint and curve handles (one performer selected on an editable set).
    public var editable: Bool
    /// Flagged by analysis: drawn dashed, in the warning color.
    public var flagged: Bool

    public init(id: PerformerID, start: Point2, segments: [PathSegment], editable: Bool, flagged: Bool) {
        self.id = id
        self.start = start
        self.segments = segments
        self.editable = editable
        self.flagged = flagged
    }

    public var path: PerformerPath { PerformerPath(segments) }
    public var counts: Rational { path.totalCounts }
}

/// Draw Next Set on the canvas: the drawn shapes, the shape the next drag makes,
/// and where the chosen performers would stand until they are routed.
public struct CanvasDraft: Equatable, Sendable {
    public var shapes: [DrawnShape]
    public var tool: DrawTool
    public var preview: [Point2]
    public var routed: Bool
    public var memberCount: Int = 0

    public init(shapes: [DrawnShape], tool: DrawTool, preview: [Point2], routed: Bool, memberCount: Int = 0) {
        self.shapes = shapes
        self.tool = tool
        self.preview = preview
        self.routed = routed
        self.memberCount = memberCount
    }
}

/// How the canvas draws the field. A per-user view preference, not show data.
public enum FieldStyle: String, CaseIterable, Identifiable, Sendable {
    /// The plain editing surface with checkpoint lines, navy in dark appearance and pale
    /// in light. The raw value predates light appearance and stays for saved preferences.
    case standard = "dark"
    /// Mowed grass with white lines and yard numbers, drawn like the field picker's pictures.
    case grass
    /// Mowed grass with a grain of blades and darker sidelines.
    case texturedGrass
    /// Near-white graph paper with a step grid, like a printed drill chart.
    case paper

    public var id: Self { self }

    public var title: String {
        switch self {
        case .standard: "Default"
        case .grass: "Grass"
        case .texturedGrass: "Textured Grass"
        case .paper: "Paper"
        }
    }

    /// Both grass styles share the dark-edged dots and haloed labels.
    public var isGrass: Bool { self == .grass || self == .texturedGrass }
}

/// Screen-space label placement; the audience/front is below the field in this canvas.
public enum PerformerLabelPlacement: String, CaseIterable, Identifiable, Sendable {
    case front
    case offset

    public var id: Self { self }
    public var title: String {
        switch self {
        case .front: "In Front"
        case .offset: "Offset (Original)"
        }
    }

    public func origin(at point: CGPoint, radius: CGFloat, size: CGSize) -> CGPoint {
        switch self {
        case .front:
            CGPoint(x: point.x - size.width / 2, y: point.y - radius - 1 - size.height)
        case .offset:
            CGPoint(x: point.x + radius + 1, y: point.y)
        }
    }
}

/// Immutable snapshot the canvas draws, built by `EditorController.canvasState(at:)`.
public struct CanvasState: Equatable, Sendable {
    public var field: Field
    public var dots: [CanvasDot]
    /// Notes on the current set; empty during playback and between sets.
    public var notes: [CanvasNote]
    /// Forms on the current set whose members are selected (handles shown when editable).
    public var forms: [CanvasForm]
    /// Every member of a form on the current set, mapped to all of that form's
    /// members. A click on a member selects the whole form, like a group.
    public var groups: [PerformerID: Set<PerformerID>]
    /// Incoming routes (previous arrival → this arrival) for the selection, or everyone with Show All Paths.
    public var paths: [CanvasPath]
    public var editable: Bool
    public var tool: EditorTool
    public var snapEnabled: Bool
    public var snapSteps: Double
    public var axisLock: AxisLock
    public var caption: String
    public var fieldStyle: FieldStyle
    public var alwaysShowLabels: Bool
    public var labelPlacement: PerformerLabelPlacement
    /// The previous set's performers, drawn faintly behind everything while drawing the next set.
    public var ghosts: [CanvasDot] = []
    public var draft: CanvasDraft?
    /// What the Text tool spells.
    public var text = ""

    public init(field: Field, dots: [CanvasDot], notes: [CanvasNote], forms: [CanvasForm], groups: [PerformerID: Set<PerformerID>],
                paths: [CanvasPath], editable: Bool, tool: EditorTool, snapEnabled: Bool, snapSteps: Double, axisLock: AxisLock,
                caption: String, fieldStyle: FieldStyle, alwaysShowLabels: Bool, labelPlacement: PerformerLabelPlacement,
                ghosts: [CanvasDot] = [], draft: CanvasDraft? = nil, text: String = "") {
        self.field = field
        self.dots = dots
        self.notes = notes
        self.forms = forms
        self.groups = groups
        self.paths = paths
        self.editable = editable
        self.tool = tool
        self.snapEnabled = snapEnabled
        self.snapSteps = snapSteps
        self.axisLock = axisLock
        self.caption = caption
        self.fieldStyle = fieldStyle
        self.alwaysShowLabels = alwaysShowLabels
        self.labelPlacement = labelPlacement
        self.ghosts = ghosts
        self.draft = draft
        self.text = text
    }
}

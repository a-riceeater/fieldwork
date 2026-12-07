import Foundation
#if canImport(CoreGraphics)
// Apple's CGPoint, CGRect and CGFloat members (zero, width, contains, ...) come from the CoreGraphics
// overlay, which the macOS 26 SDK no longer brings in through Foundation alone.
import CoreGraphics
#endif
import DrillTiming
import DrillCore

// The field canvas's input state machine (docs/WINDOWS_PLAN.md §4, `CanvasInteraction`), ported from
// the Mac `FieldCanvasView`. Platforms translate their events into the calls below, in view points
// with +y up (the Mac's non-flipped view); everything the gesture does — hit testing, previews,
// snapping, the transform, curve point editing and the commits — happens here, so both canvases
// behave the same. `overlay()` describes what to draw for the gesture state.

/// Modifier keys, by meaning rather than key name.
public struct CanvasModifiers: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    /// Shift: extends the selection; coarse nudges.
    public static let shift = CanvasModifiers(rawValue: 1)
    /// Command (Mac) or Ctrl (Windows): extends the selection.
    public static let command = CanvasModifiers(rawValue: 2)
    /// Option (Mac) or Alt (Windows): bypasses snapping; fine nudges.
    public static let option = CanvasModifiers(rawValue: 4)
    /// The press pans: Control-drag on the Mac, the middle button on Windows.
    public static let pan = CanvasModifiers(rawValue: 8)

    var extendsSelection: Bool { contains(.shift) || contains(.command) }
}

public enum CanvasCursor: Int, Sendable {
    case arrow, crosshair, pointingHand, openHand, closedHand
}

public enum CanvasKey: Int, Sendable {
    case left, right, up, down, escape, delete, returnKey, space
    /// Single-key tool shortcuts while the canvas has focus (V, L, A, T, C), so tools stay reachable
    /// where Command-Option / Ctrl+Alt chords collide with AltGr characters.
    case toolSelect, toolLine, toolArc, toolText, toolCurve

    /// The tool a single-key shortcut chooses.
    public var tool: EditorTool? {
        switch self {
        case .toolSelect: return .select
        case .toolLine: return .line
        case .toolArc: return .arc
        case .toolText: return .text
        case .toolCurve: return .curve
        default: return nil
        }
    }
}

/// What the canvas asks of the editor. `EditorController` conforms.
public protocol CanvasInteractionHost: AnyObject {
    func canvasSelect(_ ids: Set<PerformerID>, additive: Bool)
    func canvasCommitMove(_ ids: [PerformerID], delta: Point2)
    func canvasCommitForm(_ geometry: FormGeometry)
    func canvasCommitHandle(_ form: FormID, geometry: FormGeometry)
    func canvasNudge(dx: Double, dy: Double)
    func canvasClearSelection()
    func canvasMessage(_ text: String)
    func canvasTogglePlay()
    func canvasFocusNote(_ id: NoteID)
    func canvasCommitNoteMove(_ id: NoteID, to position: Point2)
    func canvasDeleteNote(_ id: NoteID)
    func canvasCommitWaypoint(_ id: PerformerID, segment: Int, to point: Point2)
    func canvasInsertWaypoint(_ id: PerformerID, atCount count: Rational, at point: Point2)
    func canvasDeleteWaypoint(_ id: PerformerID, segment: Int)
    func canvasCommitCurve(_ id: PerformerID, segment: Int, sagitta: Double, snaps: Bool)
    func canvasCommitText(from start: Point2, to end: Point2)
    func canvasCommitDraftShape(_ shape: DrawnShape)
    func canvasRemoveLastDraftShape()
    func canvasSetTool(_ tool: EditorTool)
}

public final class CanvasInteraction {
    public weak var host: CanvasInteractionHost?

    public init() {}

    /// The snapshot being edited. Changing the tool or leaving an editable set drops curve points.
    public var state: CanvasState? {
        didSet {
            guard state != oldValue else { return }
            if oldValue?.tool != state?.tool || oldValue?.draft?.tool != state?.draft?.tool
                || oldValue?.caption != state?.caption || state?.editable != true {
                resetCurve()
            }
            if followsFieldFit, oldValue?.field != state?.field { fit(.fitField) }
        }
    }

    public private(set) var transform = CanvasTransform()
    public private(set) var bounds = CGRect.zero
    /// True until the user pans or zooms: resizing refits the field.
    public private(set) var followsFieldFit = true
    public private(set) var cursor = CanvasCursor.arrow

    enum Drag {
        case none
        case pan(start: CGPoint, center: Point2)
        /// `narrowTo` is set when the press landed on a dot inside a larger
        /// selection: releasing without dragging selects just that dot.
        case moveDots(ids: [PerformerID], anchor: Point2, start: Point2, delta: Point2, narrowTo: PerformerID?)
        case box(start: CGPoint, current: CGPoint, additive: Bool)
        case form(start: Point2, end: Point2, startView: CGPoint)
        case handle(form: CanvasForm, index: Int, start: Point2, geometry: FormGeometry)
        case moveNote(id: NoteID, start: Point2, delta: Point2)
        /// Dragging the waypoint at the end of segment `segment`.
        case waypoint(path: CanvasPath, segment: Int, point: Point2)
        /// Pulling a new waypoint out of a leg at a whole count; `moved` once the pointer leaves the press.
        case insertWaypoint(path: CanvasPath, count: Rational, point: Point2, moved: Bool)
        /// Bending leg `segment` by its midpoint handle; `sagitta` is the signed bulge in meters.
        case curve(path: CanvasPath, segment: Int, sagitta: Double)
        /// Drawing a Draw Next Set shape from the press to the pointer.
        case drawShape(start: Point2, end: Point2)
    }

    private(set) var drag: Drag = .none
    public private(set) var curvePoints: [Point2] = []
    private var curveHistory: [[Point2]] = []
    private(set) var curveHover: Point2?
    private var curveDragIndex: Int?
    private var spaceDown = false
    /// Space toggles playback when tapped; Space-drag pans.
    private var spaceUsedForPan = false
    /// Within this bulge a curved leg snaps back to straight (a quarter step), unless Option is held.
    private var curveSnaps = true

    public var curveToolActive: Bool { state?.draft.map { $0.tool == .curve } ?? (state?.tool == .curve) }
    /// Whether the Finish / Cancel curve controls show.
    public var showsCurveControls: Bool { curveToolActive && state?.editable == true }
    public var isDragging: Bool { if case .none = drag { return false } else { return true } }

    /// Dot drag preview: the offset and who moves with it.
    public var dragPreview: (delta: Point2, ids: Set<PerformerID>)? {
        guard case .moveDots(let ids, _, _, let delta, _) = drag, delta.length > 0 else { return nil }
        return (delta, Set(ids))
    }

    private func resetCurve() {
        curvePoints = []
        curveHistory = []
        curveHover = nil
        curveDragIndex = nil
    }

    // MARK: View

    public func resize(to size: CGSize) {
        let resized = size != bounds.size
        bounds = CGRect(origin: .zero, size: size)
        if resized, let state, followsFieldFit || transform.scale < CanvasTransform.fit(state.field.bounds, in: bounds).scale {
            fit(.fitField)
        }
    }

    public func fit(_ command: CanvasViewCommand) {
        guard let state, bounds.width > 64, bounds.height > 64 else { return }
        switch command {
        case .fitField:
            transform = CanvasTransform.fit(state.field.bounds, in: bounds)
            followsFieldFit = true
        case .fitSelection:
            let points = state.dots.filter(\.selected).map(\.point)
            guard !points.isEmpty else { return fit(.fitField) }
            var rect = Rect2(points: points).insetBy(-4)
            if rect.width < 8 { rect = Rect2(minX: rect.center.x - 4, minY: rect.minY, maxX: rect.center.x + 4, maxY: rect.maxY) }
            if rect.height < 8 { rect = Rect2(minX: rect.minX, minY: rect.center.y - 4, maxX: rect.maxX, maxY: rect.center.y + 4) }
            followsFieldFit = false
            transform = CanvasTransform.fit(rect, in: bounds)
        case .zoomIn:
            zoom(by: 1.25, at: CGPoint(x: bounds.midX, y: bounds.midY))
        case .zoomOut:
            zoom(by: 0.8, at: CGPoint(x: bounds.midX, y: bounds.midY))
        }
    }

    /// The full-field overview is the furthest useful zoom-out. All zoom inputs
    /// share this limit, and reaching it restores the centered, resize-following fit.
    public func zoom(by factor: CGFloat, at anchor: CGPoint) {
        guard let state else { return }
        let fitted = CanvasTransform.fit(state.field.bounds, in: bounds)
        if factor < 1, transform.scale * factor <= fitted.scale {
            fit(.fitField)
            return
        }
        followsFieldFit = false
        transform.zoom(by: factor, at: anchor, in: bounds)
    }

    // MARK: Geometry

    /// A 0.25-meter radius is just under half a step, so one-step intervals keep a sliver of
    /// daylight and forms keep the same proportions at every zoom.
    public var dotRadius: CGFloat { max(1.5, 0.25 * transform.scale) }

    public func view(_ p: Point2) -> CGPoint { transform.toView(p, in: bounds) }
    public func world(_ v: CGPoint) -> Point2 { transform.toWorld(v, in: bounds) }

    func hitDot(at v: CGPoint) -> CanvasDot? {
        guard let state else { return nil }
        let limit = max(7.5, dotRadius + 4)
        var best: (CanvasDot, CGFloat)?
        for dot in state.dots {
            let p = view(dot.point)
            let d = hypot(p.x - v.x, p.y - v.y)
            if d <= limit, d < (best?.1 ?? .infinity) { best = (dot, d) }
        }
        return best?.0
    }

    let handleRadius: CGFloat = 6

    /// Separate reshape grips from performer move targets at every zoom level.
    /// A leader joins each grip to the geometry point that it controls.
    func formHandlePositions(_ geometry: FormGeometry) -> [CGPoint] {
        geometry.handles.enumerated().map { index, anchor in
            let direction: Point2
            switch geometry {
            case .circle(let center, _):
                direction = index == 0 ? Point2(0, 1) : (anchor - center).normalized
            case .curve:
                let points = geometry.handles
                let before = points[max(0, index - 1)], after = points[min(points.count - 1, index + 1)]
                let normal = (after - before).perpendicular.normalized
                direction = normal.length > 0 ? normal : Point2(0, 1)
            case .line(let start, let end):
                let normal = (end - start).perpendicular.normalized
                direction = normal.length > 0 ? normal : Point2(0, 1)
            case .arc(_, _, let bulge):
                let t = index == 0 ? 0.0 : (index == 1 ? 1.0 : 0.5)
                let tangent = geometry.point(at: min(1, t + 0.001)) - geometry.point(at: max(0, t - 0.001))
                let normal = tangent.perpendicular.normalized * (bulge < 0 ? -1 : 1)
                direction = normal.length > 0 ? normal : Point2(0, 1)
            }
            let p = view(anchor)
            return CGPoint(x: p.x + CGFloat(direction.x) * 30, y: p.y + CGFloat(direction.y) * 30)
        }
    }

    private func hitHandle(at v: CGPoint) -> (CanvasForm, Int)? {
        // Performers always move. Only the separate square grips reshape.
        guard let state, state.editable, hitDot(at: v) == nil else { return nil }
        var best: (CanvasForm, Int, CGFloat)?
        for form in state.forms {
            for (index, p) in formHandlePositions(form.geometry).enumerated() {
                let distance = p.distance(to: v)
                if distance <= handleRadius + 3, distance < (best?.2 ?? .infinity) {
                    best = (form, index, distance)
                }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// A shown form whose outline passes under the pointer. Dragging the outline moves the whole form.
    private func hitFormOutline(at v: CGPoint) -> CanvasForm? {
        guard let state, state.editable else { return nil }
        return state.forms.first { form in
            let points = form.geometry.polyline().map(view)
            return zip(points, points.dropFirst()).contains { v.distance(toSegment: $0, $1) <= 5 }
        }
    }

    // MARK: Paths

    enum PathHandle {
        case waypoint(Int)
        case curve(Int)
    }

    /// The one path whose handles are shown: a single selected performer on an editable set.
    var editablePath: CanvasPath? {
        guard let state, state.editable, state.tool == .select else { return nil }
        return state.paths.first(where: \.editable)
    }

    let pathHandleRadius: CGFloat = 6

    func waypointPoints(_ path: CanvasPath) -> [(Int, Point2)] {
        let pieces = path.path.pieces(from: path.start)
        return Show.waypointSegments(path.segments).map { ($0, pieces[$0].end) }
    }

    /// Midpoints of the moving legs, where dragging bends the leg into an arc.
    func legMidpoints(_ path: CanvasPath) -> [(Int, Point2)] {
        path.path.pieces(from: path.start).filter { !$0.segment.isHold && $0.start.distance(to: $0.end) > 1e-6 }.map { ($0.index, $0.point(0.5)) }
    }

    private func hitPathHandle(at v: CGPoint) -> (CanvasPath, PathHandle)? {
        guard let path = editablePath else { return nil }
        let limit = pathHandleRadius + 3
        if let hit = waypointPoints(path).first(where: { view($0.1).distance(to: v) <= limit }) { return (path, .waypoint(hit.0)) }
        if let hit = legMidpoints(path).first(where: { view($0.1).distance(to: v) <= limit }) { return (path, .curve(hit.0)) }
        return nil
    }

    /// A press on the editable path's line, with the nearest whole count inside the move.
    private func hitPathLine(at v: CGPoint) -> (CanvasPath, Rational)? {
        guard let path = editablePath, path.counts > Rational.one else { return nil }
        let points = polyline(path.path.pieces(from: path.start)).map(view)
        guard zip(points, points.dropFirst()).contains(where: { v.distance(toSegment: $0, $1) <= 5 }) else { return nil }
        let resolved = ResolvedPath(path.path, from: path.start)
        let last = Int(path.counts.doubleValue.rounded(.up)) - 1
        guard last >= 1 else { return nil }
        let nearest = (1...last).filter { Rational($0) < path.counts }.min {
            view(resolved.point(at: Double($0)).point).distance(to: v) < view(resolved.point(at: Double($1)).point).distance(to: v)
        }
        return nearest.map { (path, Rational($0)) }
    }

    /// Points along resolved pieces: line ends, and arcs sampled every few degrees.
    func polyline(_ pieces: [PathPiece]) -> [Point2] {
        var points: [Point2] = pieces.first.map { [$0.start] } ?? []
        for piece in pieces {
            switch piece.segment {
            case .hold: continue
            case .line: points.append(piece.end)
            case .arc(_, _, let sweep):
                let n = max(8, Int(abs(sweep) / 4))
                for k in 1...n { points.append(piece.point(Double(k) / Double(n))) }
            }
        }
        return points
    }

    /// Segments as they look during a path drag, before anything commits.
    func shownSegments(_ path: CanvasPath) -> [PathSegment] {
        switch drag {
        case .waypoint(let dragged, let i, let point) where dragged.id == path.id:
            var segments = path.segments
            segments[i] = segments[i].withEnd(point)
            return segments
        case .insertWaypoint(let dragged, let count, let point, true) where dragged.id == path.id:
            var (left, right, _) = path.path.split(at: count, from: path.start)
            guard let last = left.last, !last.isHold else { return path.segments }
            left[left.count - 1] = last.withEnd(point)
            return left + right
        case .curve(let dragged, let i, let sagitta) where dragged.id == path.id:
            let piece = path.path.pieces(from: path.start)[i]
            let chord = piece.start.distance(to: piece.end)
            var segments = path.segments
            segments[i] = abs(sagitta) <= curveSnap || chord <= 1e-6
                ? .line(counts: piece.counts, to: piece.end)
                : .arc(counts: piece.counts, to: piece.end, sweep: PerformerPath.sweep(chord: chord, sagitta: sagitta))
            return segments
        default:
            return path.segments
        }
    }

    private var curveSnap: Double { curveSnaps ? (state?.field.stepSize ?? 0.5715) / 4 : 0 }

    /// Signed bulge of `p` to the left of a leg's chord.
    private func sagitta(of p: Point2, path: CanvasPath, segment: Int) -> Double {
        let piece = path.path.pieces(from: path.start)[segment]
        let chord = piece.end - piece.start
        guard chord.length > 0 else { return 0 }
        return (p - piece.start.lerp(to: piece.end, 0.5)).dot(chord.perpendicular.normalized)
    }

    /// The shape a Draw Next Set drag makes: lines, arcs and text run from the press
    /// to the pointer, a block spans them as corners, and a circle is centered on the press.
    public static func drawnShape(_ tool: DrawTool, from start: Point2, to end: Point2, text: String) -> DrawnShape {
        switch tool {
        case .curve: return .curve(points: [start, end])
        case .line: return .line(start: start, end: end)
        case .arc: return .arc(start: start, end: end, bulge: start.distance(to: end) * 0.25)
        case .block: return .block(start, end)
        case .circle: return .circle(center: start, radius: start.distance(to: end))
        case .text: return .text(TextShape(text.trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: end))
        }
    }

    /// Insert into the nearest span, keeping the first and last points as endpoints.
    public static func curveInsertionIndex(_ point: Point2, in points: [Point2]) -> Int {
        guard points.count >= 2 else { return points.count }
        return (0..<(points.count - 1)).min { a, b in
            func distance(_ i: Int) -> Double {
                let start = points[i], delta = points[i + 1] - start
                let t = delta.dot(delta) > 0 ? min(1, max(0, (point - start).dot(delta) / delta.dot(delta))) : 0
                return point.distance(to: start + delta * t)
            }
            return distance(a) < distance(b)
        }! + 1
    }

    /// Starts dragging every member of a form, snapping on its first handle (a member position).
    private func beginFormMove(_ form: CanvasForm, at v: CGPoint) {
        host?.canvasSelect(form.members, additive: false)
        drag = .moveDots(ids: Array(form.members), anchor: form.geometry.handles[0], start: world(v), delta: .zero, narrowTo: nil)
    }

    // MARK: Notes

    /// Note text scales with zoom like the field, within readable limits.
    var noteFontSize: CGFloat { max(8, min(15, transform.scale * 1.3)) }

    struct NoteLayout {
        var box: CGRect
        var lines: [String]
        var empty: Bool
        var fontSize: CGFloat
        var lineHeight: CGFloat
    }

    /// The note's box in view coordinates and its wrapped lines, laid out top-down from the anchor.
    /// Text is measured with an average glyph width, so both platforms wrap and hit-test alike.
    func layout(_ note: CanvasNote, offset: Point2 = .zero) -> NoteLayout {
        let size = noteFontSize
        let empty = note.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let lines = Self.wrap(empty ? "Empty note" : note.text, width: size * 16, glyph: size * 0.52)
        let lineHeight = (size * 1.25).rounded(.up)
        let widest = lines.map { CGFloat($0.count) * size * 0.52 }.max() ?? 0
        let pad = size * 0.5
        let width = ceil(widest) + 2 * pad, height = CGFloat(lines.count) * lineHeight + 2 * pad
        let topLeft = view(note.position + offset)
        return NoteLayout(box: CGRect(x: topLeft.x, y: topLeft.y - height, width: width, height: height), lines: lines,
                          empty: empty, fontSize: size, lineHeight: lineHeight)
    }

    /// Greedy word wrap with an estimated glyph width; long words break.
    static func wrap(_ text: String, width: CGFloat, glyph: CGFloat) -> [String] {
        let perLine = max(1, Int(width / glyph))
        var lines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                var word = String(word)
                while word.count > perLine {
                    if !line.isEmpty { lines.append(line); line = "" }
                    lines.append(String(word.prefix(perLine)))
                    word = String(word.dropFirst(perLine))
                }
                if line.isEmpty { line = word } else if line.count + 1 + word.count <= perLine { line += " " + word } else {
                    lines.append(line)
                    line = word
                }
            }
            lines.append(line)
        }
        return lines
    }

    private func hitNote(at v: CGPoint) -> CanvasNote? {
        state?.notes.last { layout($0).box.contains(v) }
    }

    private func snapped(_ p: Point2, _ modifiers: CanvasModifiers) -> Point2 {
        guard let state, state.snapEnabled, !modifiers.contains(.option) else { return p }
        return state.field.snap(p, steps: state.snapSteps)
    }

    private func constrain(_ delta: Point2) -> Point2 {
        switch state?.axisLock ?? .none {
        case .none: return delta
        case .horizontal: return Point2(delta.x, 0)
        case .vertical: return Point2(0, delta.y)
        }
    }

    // MARK: Curve tool

    public func cancelCurve() {
        resetCurve()
    }

    public func finishCurve() {
        guard curvePoints.count >= 2 else {
            host?.canvasMessage("Place the start and end of the curve first.")
            return
        }
        let shape = DrawnShape.curve(points: curvePoints)
        do { try shape.validate() } catch {
            host?.canvasMessage(String(describing: error))
            return
        }
        let drafting = state?.draft != nil
        if drafting { host?.canvasCommitDraftShape(shape) } else { host?.canvasCommitForm(.curve(points: curvePoints)) }
        resetCurve()
        if drafting { host?.canvasMessage("Curve added. Choose Auto Route to fill the drawing, or start another shape.") }
    }

    // MARK: Pointer

    /// Hover: the cursor for what a press would do, and the curve tool's insertion preview.
    public func pointerMoved(at v: CGPoint, modifiers: CanvasModifiers) {
        guard case .none = drag else { return }
        if spaceDown { cursor = .openHand; return }
        guard let state, state.editable else { cursor = .arrow; return }
        if curveToolActive {
            curveHover = curvePoints.isEmpty ? nil : snapped(world(v), modifiers)
            cursor = .crosshair
            return
        }
        if state.draft != nil { cursor = .crosshair; return }
        guard state.tool == .select else { cursor = .crosshair; return }
        if hitHandle(at: v) != nil || hitPathHandle(at: v) != nil {
            cursor = .crosshair
        } else if hitDot(at: v) == nil, hitPathLine(at: v) != nil {
            cursor = .pointingHand
        } else if let dot = hitDot(at: v) {
            let wholeForm = state.groups[dot.id].map { members in state.dots.filter(\.selected).count == members.count && dot.selected } ?? false
            cursor = wholeForm ? .openHand : .arrow
        } else if hitFormOutline(at: v) != nil {
            cursor = .openHand
        } else {
            cursor = .arrow
        }
    }

    public func pointerExited() {
        curveHover = nil
    }

    public func pointerDown(at v: CGPoint, clickCount: Int, modifiers: CanvasModifiers) {
        guard let state else { return }
        if spaceDown || modifiers.contains(.pan) {
            spaceUsedForPan = spaceDown
            drag = .pan(start: v, center: transform.center)
            cursor = .closedHand
            return
        }
        if curveToolActive {
            guard state.editable else { return }
            if state.draft == nil, !state.dots.contains(where: \.selected) {
                host?.canvasMessage("Select performers before drawing a curve.")
                return
            }
            let point = snapped(world(v), modifiers)
            if let index = curvePoints.indices.min(by: { view(curvePoints[$0]).distance(to: v) < view(curvePoints[$1]).distance(to: v) }),
               view(curvePoints[index]).distance(to: v) <= 9 {
                curveHistory.append(curvePoints)
                curveDragIndex = index
            } else if clickCount < 2 {
                let index = Self.curveInsertionIndex(point, in: curvePoints)
                curveHistory.append(curvePoints)
                curvePoints.insert(point, at: index)
                curveDragIndex = index
            }
            curveHover = nil
            if clickCount > 1 { finishCurve() }
            return
        }
        if state.draft != nil {
            guard state.editable else { return }
            let p = snapped(world(v), modifiers)
            drag = .drawShape(start: p, end: p)
            return
        }
        if let (form, index) = hitHandle(at: v) {
            drag = .handle(form: form, index: index, start: world(v), geometry: form.geometry)
            return
        }
        // Path handles: drag a waypoint, double-click to delete it, or drag a leg's midpoint to curve it.
        if let (path, handle) = hitPathHandle(at: v) {
            switch handle {
            case .waypoint(let i):
                if clickCount > 1 {
                    host?.canvasDeleteWaypoint(path.id, segment: i)
                } else {
                    drag = .waypoint(path: path, segment: i, point: path.path.pieces(from: path.start)[i].end)
                }
            case .curve(let i):
                curveSnaps = !modifiers.contains(.option)
                drag = .curve(path: path, segment: i, sagitta: path.path.pieces(from: path.start)[i].sagitta)
            }
            return
        }
        // Dragging the selected performer's path line pulls a new waypoint out at the nearest count.
        if state.tool == .select, hitDot(at: v) == nil, let (path, count) = hitPathLine(at: v) {
            drag = .insertWaypoint(path: path, count: count, point: ResolvedPath(path.path, from: path.start).point(at: count.doubleValue).point, moved: false)
            return
        }
        // Dragging a shown form's outline moves the whole form.
        if state.tool == .select, hitDot(at: v) == nil, let form = hitFormOutline(at: v) {
            beginFormMove(form, at: v)
            cursor = .closedHand
            return
        }
        // Clicking a note focuses it for editing in the inspector; dragging moves it.
        if hitDot(at: v) == nil, let note = hitNote(at: v) {
            host?.canvasFocusNote(note.id)
            if state.editable { drag = .moveNote(id: note.id, start: world(v), delta: .zero) }
            return
        }
        switch state.tool {
        case .line, .arc, .text, .curve:
            guard state.editable else {
                host?.canvasMessage("Select a set to edit it. The canvas is showing a moment between sets.")
                return
            }
            let p = snapped(world(v), modifiers)
            drag = .form(start: p, end: p, startView: v)
        case .select:
            let additive = modifiers.extendsSelection
            if let dot = hitDot(at: v) {
                if additive {
                    host?.canvasSelect([dot.id], additive: true)
                    drag = .none
                    return
                }
                var ids = state.dots.filter(\.selected).map(\.id)
                let selected = Set(ids)
                let group = state.groups[dot.id]
                if !dot.selected {
                    // A form acts like a group: the first click selects all of it. Once you
                    // are working inside a form, clicks pick its members one at a time.
                    let inside = group.map { !selected.isEmpty && selected.isSubset(of: $0) } ?? false
                    let target: Set<PerformerID> = inside || clickCount > 1 ? [dot.id] : (group ?? [dot.id])
                    host?.canvasSelect(target, additive: false)
                    ids = Array(target)
                }
                // Clicking inside a larger selection narrows to that dot on release, except
                // in a selected form, where a double-click is needed so the form stays selected.
                let wholeForm = group != nil && group == selected
                let narrowTo = dot.selected && ids.count > 1 && (!wholeForm || clickCount > 1) ? dot.id : nil
                if state.editable {
                    drag = .moveDots(ids: ids, anchor: dot.point, start: world(v), delta: .zero, narrowTo: narrowTo)
                } else {
                    if let narrowTo { host?.canvasSelect([narrowTo], additive: false) }
                    host?.canvasMessage("Select a set to move performers. The canvas is showing a moment between sets.")
                }
            } else {
                drag = .box(start: v, current: v, additive: additive)
            }
        }
    }

    public func pointerDragged(to v: CGPoint, modifiers: CanvasModifiers) {
        if let index = curveDragIndex, curvePoints.indices.contains(index) {
            curvePoints[index] = snapped(world(v), modifiers)
            return
        }
        switch drag {
        case .none:
            return
        case .pan(let start, let center):
            followsFieldFit = false
            transform.center = center - Point2(Double((v.x - start.x) / transform.scale), Double((v.y - start.y) / transform.scale))
        case .moveDots(let ids, let anchor, let start, _, let narrowTo):
            let raw = constrain(world(v) - start)
            let target = snapped(anchor + raw, modifiers)
            drag = .moveDots(ids: ids, anchor: anchor, start: start, delta: constrain(target - anchor), narrowTo: narrowTo)
        case .box(let start, _, let additive):
            drag = .box(start: start, current: v, additive: additive)
        case .form(let start, _, let startView):
            drag = .form(start: start, end: snapped(world(v), modifiers), startView: startView)
        case .handle(let form, let index, let start, _):
            let target = form.geometry.handles[index] + (world(v) - start)
            drag = .handle(form: form, index: index, start: start, geometry: form.geometry.movingHandle(index, to: snapped(target, modifiers)))
        case .moveNote(let id, let start, _):
            drag = .moveNote(id: id, start: start, delta: constrain(world(v) - start))
        case .waypoint(let path, let i, _):
            drag = .waypoint(path: path, segment: i, point: snapped(world(v), modifiers))
        case .insertWaypoint(let path, let count, _, _):
            drag = .insertWaypoint(path: path, count: count, point: snapped(world(v), modifiers), moved: true)
        case .curve(let path, let i, _):
            curveSnaps = !modifiers.contains(.option)
            drag = .curve(path: path, segment: i, sagitta: sagitta(of: world(v), path: path, segment: i))
        case .drawShape(let start, _):
            drag = .drawShape(start: start, end: snapped(world(v), modifiers))
        }
    }

    public func pointerUp(at v: CGPoint, clickCount: Int, modifiers: CanvasModifiers) {
        curveDragIndex = nil
        let finished = drag
        drag = .none
        cursor = spaceDown ? .openHand : .arrow
        guard let state else { return }
        switch finished {
        case .moveDots(let ids, _, _, let delta, let narrowTo):
            if delta.length > 1e-9 {
                host?.canvasCommitMove(ids, delta: delta)
            } else if let narrowTo {
                host?.canvasSelect([narrowTo], additive: false)
            }
        case .box(let start, let current, let additive):
            let rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
            if rect.width < 3 && rect.height < 3 {
                if !additive { host?.canvasClearSelection() }
            } else {
                let ids = Set(state.dots.filter { rect.contains(view($0.point)) }.map(\.id))
                host?.canvasSelect(ids, additive: additive)
            }
        case .form(let start, let end, let startView):
            guard start.distance(to: end) > 0.25 else {
                // A click (not a drag) with Line or Arc still selects performers.
                if let dot = hitDot(at: startView) {
                    host?.canvasSelect([dot.id], additive: modifiers.extendsSelection)
                } else {
                    host?.canvasMessage("Drag on the field to draw the \(state.tool.title.lowercased()).")
                }
                return
            }
            if state.tool == .text {
                host?.canvasCommitText(from: start, to: end)
                return
            }
            let geometry: FormGeometry = state.tool == .arc ? .arc(start: start, end: end, bulge: start.distance(to: end) * 0.25) : .line(start: start, end: end)
            host?.canvasCommitForm(geometry)
        case .handle(let form, _, _, let geometry):
            if geometry != form.geometry {
                host?.canvasCommitHandle(form.id, geometry: geometry)
            } else if clickCount > 1, let dot = hitDot(at: v) {
                // Double-clicking the performer under a handle selects just that performer.
                host?.canvasSelect([dot.id], additive: false)
            }
        case .moveNote(let id, _, let delta):
            if delta.length > 1e-9, let note = state.notes.first(where: { $0.id == id }) {
                host?.canvasCommitNoteMove(id, to: note.position + delta)
            }
        case .waypoint(let path, let i, let point):
            if point.distance(to: path.path.pieces(from: path.start)[i].end) > 1e-9 { host?.canvasCommitWaypoint(path.id, segment: i, to: point) }
        case .insertWaypoint(let path, let count, let point, let moved):
            if moved {
                host?.canvasInsertWaypoint(path.id, atCount: count, at: point)
            } else {
                host?.canvasMessage("Drag the path to add a waypoint at count \(count). Double-click a waypoint to remove it.")
            }
        case .curve(let path, let i, let sagitta):
            if abs(sagitta - path.path.pieces(from: path.start)[i].sagitta) > 1e-9 {
                host?.canvasCommitCurve(path.id, segment: i, sagitta: sagitta, snaps: curveSnaps)
            }
        case .drawShape(let start, let end):
            guard let draft = state.draft else { break }
            if start.distance(to: end) > 0.25 {
                host?.canvasCommitDraftShape(Self.drawnShape(draft.tool, from: start, to: end, text: state.text))
            } else {
                host?.canvasMessage("Drag on the field to draw a \(draft.tool.title.lowercased()).")
            }
        case .pan, .none:
            break
        }
    }

    /// Drops the gesture without committing (focus loss, a captured pointer taken away).
    public func cancelGesture() {
        drag = .none
        curveDragIndex = nil
        cursor = .arrow
    }

    /// Wheel or trackpad scroll: with the zoom modifier (or a notched wheel) zooms about the
    /// pointer; otherwise pans. `dy` is positive away from the user.
    public func scroll(dx: CGFloat, dy: CGFloat, at v: CGPoint, precise: Bool, modifiers: CanvasModifiers) {
        if modifiers.contains(.command) || !precise {
            let factor = exp(dy * (precise ? 0.01 : 0.1))
            zoom(by: factor, at: v)
        } else {
            followsFieldFit = false
            transform.center = transform.center - Point2(Double(dx / transform.scale), Double(-dy / transform.scale))
        }
    }

    public func magnify(by magnification: CGFloat, at v: CGPoint) {
        zoom(by: 1 + magnification, at: v)
    }

    // MARK: Keyboard

    /// Returns false for keys the canvas leaves to the window (menu shortcuts and so on).
    @discardableResult
    public func keyDown(_ key: CanvasKey, modifiers: CanvasModifiers, isRepeat: Bool) -> Bool {
        let fine = modifiers.contains(.option)
        let coarse = modifiers.contains(.shift)
        let amount = fine ? 0.25 : (coarse ? 4 : 1)
        if let tool = key.tool {
            // Plain letters only, never mid-gesture, and not while drawing the next set (its bar has its own tools).
            guard modifiers.isEmpty, !isRepeat, case .none = drag, state?.draft == nil, let host else { return false }
            host.canvasSetTool(tool)
            return true
        }
        if curveToolActive, !curvePoints.isEmpty {
            switch key {
            case .returnKey: finishCurve(); return true
            case .escape: cancelCurve(); return true
            case .delete:
                curvePoints = curveHistory.popLast() ?? []
                curveHover = nil
                curveDragIndex = nil
                return true
            default: break
            }
        }
        switch key {
        case .left: host?.canvasNudge(dx: -amount, dy: 0)
        case .right: host?.canvasNudge(dx: amount, dy: 0)
        case .down: host?.canvasNudge(dx: 0, dy: -amount)
        case .up: host?.canvasNudge(dx: 0, dy: amount)
        case .escape:
            // Escape cancels a drag or tool preview before it clears the selection.
            if case .none = drag { host?.canvasClearSelection() } else { cancelGesture() }
        case .delete:
            // Delete removes the focused note; performers are removed from the roster instead.
            if state?.draft != nil {
                host?.canvasRemoveLastDraftShape()
            } else if let note = state?.notes.first(where: \.focused) {
                host?.canvasDeleteNote(note.id)
            } else {
                return false
            }
        case .space:
            if !isRepeat {
                spaceDown = true
                spaceUsedForPan = false
                cursor = .openHand
            }
        case .returnKey, .toolSelect, .toolLine, .toolArc, .toolText, .toolCurve:
            return false
        }
        return true
    }

    @discardableResult
    public func keyUp(_ key: CanvasKey) -> Bool {
        guard key == .space, spaceDown else { return false }
        spaceDown = false
        cursor = .arrow
        if !spaceUsedForPan { host?.canvasTogglePlay() }
        return true
    }
}

import Foundation
#if canImport(CoreGraphics)
// Apple's CGPoint, CGRect and CGFloat members (zero, width, contains, ...) come from the CoreGraphics
// overlay, which the macOS 26 SDK no longer brings in through Foundation alone.
import CoreGraphics
#endif
import DrillTiming
import DrillCore

// What the canvas draws besides the field and the performer dots, in draw order, as the Mac
// `FieldCanvasView.draw` does: ghosts, paths, notes, form outlines and draft shapes under the dots;
// form grips, path handles and gesture previews over them. Coordinates are view points with +y up.
// Colors are roles each platform resolves from its tokens, so the field matches across platforms.

public enum OverlayColor: Equatable, Sendable {
    /// The field accent (Tokens.fieldAccent).
    case accent(Double)
    /// White on dark fields, dark ink on paper and the light default field.
    case ink(Double)
    case warning(Double)
    case white(Double)
    case black(Double)
    case section(Int, Double)
    /// Placeholder text ("Empty note").
    case gray(Double)
}

public enum OverlayText: Equatable, Sendable {
    /// Body text: notes.
    case regular
    /// Tabular digits: hold lengths.
    case mono
    /// Italic placeholder: an empty note.
    case italic
    /// Semibold white text on a rounded dark pill: captions on the field.
    case caption
}

public enum OverlayItem: Equatable, Sendable {
    /// `dash` is empty for a solid line. A closed polyline joins the last point to the first.
    case polyline([CGPoint], color: OverlayColor, width: CGFloat, dash: [CGFloat] = [], closed: Bool = false, fill: OverlayColor? = nil)
    case circle(center: CGPoint, radius: CGFloat, stroke: OverlayColor?, width: CGFloat = 1, fill: OverlayColor? = nil)
    case rect(CGRect, stroke: OverlayColor?, width: CGFloat = 1, fill: OverlayColor? = nil)
    /// `origin` is the bottom-left of the line box, which is `ceil(size * 1.25)` tall. Text wider than
    /// `maxWidth` (when non-zero) is condensed to fit, since notes are laid out with estimated widths.
    case text(String, origin: CGPoint, size: CGFloat, color: OverlayColor, style: OverlayText, maxWidth: CGFloat = 0)
    case symbol(PerformerSymbol, center: CGPoint, radius: CGFloat, color: OverlayColor)
}

public struct CanvasOverlay: Equatable, Sendable {
    public var under: [OverlayItem] = []
    public var over: [OverlayItem] = []
    public init() {}
}

extension CanvasInteraction {
    public func overlay() -> CanvasOverlay {
        var overlay = CanvasOverlay()
        guard let state else { return overlay }
        let r = dotRadius

        // The previous set, faint and unlabeled, behind everything while drawing the next set.
        for ghost in state.ghosts {
            overlay.under.append(.symbol(ghost.symbol, center: view(ghost.point), radius: r, color: .section(ghost.colorIndex, 0.3)))
        }

        // Incoming paths with a tick at each count and hold markers; flagged paths are dashed with the warning color.
        for path in state.paths { appendPath(path, to: &overlay.under) }

        // Field notes sit under the forms and dots so performers stay clickable.
        for note in state.notes {
            var offset = Point2.zero
            if case .moveNote(let id, _, let delta) = drag, id == note.id { offset = delta }
            let layout = layout(note, offset: offset)
            overlay.under.append(.rect(layout.box.insetBy(dx: 0.5, dy: 0.5), stroke: note.focused ? .accent(1) : .black(0.75),
                                       width: note.focused ? 2 : 1, fill: .white(0.94)))
            let pad = layout.fontSize * 0.5
            for (index, line) in layout.lines.enumerated() {
                let lineBottom = layout.box.maxY - pad - CGFloat(index + 1) * layout.lineHeight
                overlay.under.append(.text(line, origin: CGPoint(x: layout.box.minX + pad, y: lineBottom), size: layout.fontSize,
                                           color: layout.empty ? .gray(1) : .black(1), style: layout.empty ? .italic : .regular,
                                           maxWidth: layout.box.width - 2 * pad))
            }
        }

        // Dot drag preview. Dragging every member of a form carries the form along.
        let preview = dragPreview
        func shownGeometry(_ form: CanvasForm) -> FormGeometry {
            if case .handle(let dragged, _, _, let geometry) = drag, dragged.id == form.id { return geometry }
            if let preview, form.members.isSubset(of: preview.ids) { return form.geometry.translated(by: preview.delta) }
            return form.geometry
        }

        // Form outlines.
        for form in state.forms {
            overlay.under.append(.polyline(shownGeometry(form).polyline().map(view), color: .accent(0.55), width: 1.5))
            if state.editable, case .handle(let dragged, _, _, let geometry) = drag, dragged.id == form.id {
                for p in geometry.distribute(form.memberCount) {
                    overlay.under.append(.circle(center: view(p), radius: r, stroke: nil, fill: .accent(0.5)))
                }
            }
        }

        // Draw Next Set shapes, dashed, with rings where the chosen performers would stand.
        if let draft = state.draft {
            for shape in draft.shapes { appendOutlines(shape.outlines, color: .accent(0.85), width: 1.5, dash: [6, 4], to: &overlay.under) }
            if !draft.routed, !(curveToolActive && curvePoints.count >= 2) {
                for p in draft.preview { overlay.under.append(.circle(center: view(p), radius: r, stroke: .accent(1))) }
            }
        }

        // Reshape grips sit away from the performer dots; leaders show what they control. All leaders
        // come first so a platform can batch them beneath the grips.
        if state.editable {
            let grips = state.forms.flatMap { form in
                let geometry = shownGeometry(form)
                return Array(zip(geometry.handles, formHandlePositions(geometry)))
            }
            for (anchor, grip) in grips { overlay.over.append(.polyline([view(anchor), grip], color: .accent(0.7), width: 1)) }
            for (_, grip) in grips {
                overlay.over.append(.rect(CGRect(x: grip.x - handleRadius, y: grip.y - handleRadius, width: 2 * handleRadius, height: 2 * handleRadius),
                                          stroke: .accent(1), width: 1.5, fill: .white(1)))
            }
        }

        // Path handles above the dots: rings on waypoints, diamonds on leg midpoints.
        if let path = editablePath { appendPathHandles(path, to: &overlay.over) }

        // Gesture previews.
        switch drag {
        case .box(let start, let current, _):
            let rect = CGRect(x: min(start.x, current.x), y: min(start.y, current.y), width: abs(current.x - start.x), height: abs(current.y - start.y))
            overlay.over.append(.rect(rect, stroke: .accent(1), width: 1, fill: .accent(0.12)))
        case .form(let start, let end, _) where state.tool == .text:
            // Only the letters; dots are placed once the drag ends.
            overlay.over.append(.polyline([view(start), view(end)], color: .accent(0.5), width: 1))
            appendOutlines(Self.drawnShape(.text, from: start, to: end, text: state.text).outlines, color: .accent(1), width: 2, to: &overlay.over)
        case .drawShape(let start, let end):
            guard let draft = state.draft else { break }
            if draft.tool == .text { overlay.over.append(.polyline([view(start), view(end)], color: .accent(0.5), width: 1)) }
            appendOutlines(Self.drawnShape(draft.tool, from: start, to: end, text: state.text).outlines, color: .accent(1), width: 2, to: &overlay.over)
        case .form(let start, let end, _):
            let geometry: FormGeometry = state.tool == .arc ? .arc(start: start, end: end, bulge: start.distance(to: end) * 0.25) : .line(start: start, end: end)
            overlay.over.append(.polyline(geometry.polyline().map(view), color: .accent(1), width: 2))
            for p in geometry.distribute(max(state.dots.filter(\.selected).count, 2)) {
                overlay.over.append(.circle(center: view(p), radius: r, stroke: nil, fill: .accent(0.6)))
            }
        case .moveDots(_, _, _, let delta, _) where delta.length > 0:
            let steps = delta.length / state.field.stepSize
            overlay.over.append(.text("Δ \(TimeFormat.decimal(steps, places: 2)) steps", origin: CGPoint(x: 12, y: 32),
                                      size: 12, color: .white(0.85), style: .caption))
        default:
            break
        }
        if curveToolActive {
            var points = curvePoints
            if let hover = curveHover, !points.isEmpty { points.insert(hover, at: Self.curveInsertionIndex(hover, in: points)) }
            let geometry = FormGeometry.curve(points: points)
            appendOutlines([geometry.polyline()], color: .accent(1), width: 2, to: &overlay.over)
            let targets: [Point2]
            if let draft = state.draft {
                targets = (try? Show(title: "Curve preview", field: state.field, movements: [], sets: [])
                    .drawnTargets(draft.shapes + [.curve(points: points)], count: draft.memberCount).flatMap { $0 }) ?? []
            } else {
                targets = points.count >= 2 ? geometry.distribute(state.dots.filter(\.selected).count) : []
            }
            for point in targets { overlay.over.append(.circle(center: view(point), radius: r, stroke: .accent(1))) }
            for (index, point) in curvePoints.enumerated() {
                let p = view(point)
                overlay.over.append(.circle(center: p, radius: 5, stroke: nil, fill: .accent(1)))
                overlay.over.append(.text(index == 0 ? "Start" : (index == curvePoints.count - 1 ? "End" : "\(index)"),
                                          origin: CGPoint(x: p.x + 9, y: p.y + 9), size: 12, color: .white(0.85), style: .caption))
            }
        }
        return overlay
    }

    /// Strokes shape outlines; a one-point outline (the dot of "!") is a small filled dot.
    private func appendOutlines(_ outlines: [[Point2]], color: OverlayColor, width: CGFloat, dash: [CGFloat] = [], to items: inout [OverlayItem]) {
        for outline in outlines {
            if outline.count == 1 {
                items.append(.circle(center: view(outline[0]), radius: 2, stroke: nil, fill: color))
            } else if outline.count > 1 {
                items.append(.polyline(outline.map(view), color: color, width: width, dash: dash))
            }
        }
    }

    private func appendPath(_ path: CanvasPath, to items: inout [OverlayItem]) {
        let segments = shownSegments(path)
        let route = PerformerPath(segments)
        let pieces = route.pieces(from: path.start)
        let editing = segments != path.segments
        let color: OverlayColor = path.flagged ? .warning(1) : (editing ? .accent(1) : .ink(path.editable ? 0.6 : 0.35))
        items.append(.polyline(polyline(pieces).map(view), color: color, width: path.flagged || path.editable ? 1.5 : 1, dash: path.flagged ? [5, 3] : []))

        // A small tick at every whole count, once counts are far enough apart to read.
        let resolved = ResolvedPath(route, from: path.start)
        let total = route.totalCounts.doubleValue
        let tick: OverlayColor = path.flagged ? .warning(0.9) : (editing ? .accent(0.9) : .ink((path.editable ? 0.6 : 0.35) * 0.9))
        if transform.scale >= 4, total >= 2 {
            for k in 1..<Int(total.rounded(.up)) where Double(k) < total {
                items.append(.circle(center: view(resolved.point(at: Double(k)).point), radius: 1.5, stroke: nil, fill: tick))
            }
        }
        // Holds: a square where the performer marks time, with its length when zoomed in.
        for piece in pieces where piece.segment.isHold {
            let p = view(piece.start)
            items.append(.rect(CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8), stroke: color, width: 1.2))
            if transform.scale >= 8 {
                let counts = piece.counts
                items.append(.text("hold \(TimeFormat.decimal(counts.doubleValue, places: counts.isInteger ? 0 : 2))",
                                   origin: CGPoint(x: p.x + 6, y: p.y - 14), size: 10, color: color, style: .mono))
            }
        }
    }

    private func appendPathHandles(_ path: CanvasPath, to items: inout [OverlayItem]) {
        let shown = CanvasPath(id: path.id, start: path.start, segments: shownSegments(path), editable: true, flagged: path.flagged)
        let hr = pathHandleRadius
        for (_, point) in waypointPoints(shown) {
            items.append(.circle(center: view(point), radius: hr, stroke: .white(1), width: 3))
            items.append(.circle(center: view(point), radius: hr, stroke: .accent(1), width: 1.5))
        }
        for (_, point) in legMidpoints(shown) {
            let v = view(point), d = hr * 0.8
            items.append(.polyline([CGPoint(x: v.x, y: v.y + d), CGPoint(x: v.x + d, y: v.y), CGPoint(x: v.x, y: v.y - d), CGPoint(x: v.x - d, y: v.y)],
                                   color: .white(1), width: 1, closed: true, fill: .accent(0.85)))
        }
        if case .insertWaypoint(let dragged, _, let point, true) = drag, dragged.id == path.id {
            items.append(.circle(center: view(point), radius: hr, stroke: .accent(1), width: 1.5))
        }
    }
}

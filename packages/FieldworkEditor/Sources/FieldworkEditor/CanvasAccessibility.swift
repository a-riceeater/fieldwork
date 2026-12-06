import DrillCore

/// What screen readers say about the canvas, shared by VoiceOver and Narrator: a summary of the
/// field, and each placed performer as its own element with its position in words.
extension CanvasState {
    /// "Set 2 · m3 b1. 40 performers placed, 3 selected. … Arrow keys nudge the selection."
    public var accessibilitySummary: String {
        let selected = dots.filter(\.selected).count
        let notes = notes.isEmpty ? "" : " \(notes.count) note\(notes.count == 1 ? "" : "s")."
        let curved = paths.filter { path in path.segments.count > 1 || path.segments.contains { segment in if case .arc = segment { return true }; return false } }.count
        let paths = curved == 0 ? "" : " \(curved) shown path\(curved == 1 ? "" : "s") curve, hold or turn."
        let draft = draft.map { " Drawing the next set: \($0.shapes.count) shape\($0.shapes.count == 1 ? "" : "s") drawn. Drag to draw a \($0.tool.title.lowercased()); Delete removes the last shape." } ?? ""
        return "\(caption). \(dots.count) performers placed, \(selected) selected.\(notes)\(paths)\(draft) Arrow keys nudge the selection."
    }

    /// "S1: 4.00 outside 35, 2.00 behind front hash" for a performer's spot.
    public func accessibilityPosition(of dot: CanvasDot) -> String {
        let describer = CoordinateDescriber(field: field)
        return "\(describer.sideToSide(dot.point.x)), \(describer.frontToBack(dot.point.y))"
    }
}

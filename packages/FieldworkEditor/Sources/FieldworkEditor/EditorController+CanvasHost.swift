import Foundation
import DrillTiming
import DrillCore

/// The editor answers the shared canvas directly, so every platform's canvas commits the same way.
extension EditorController: CanvasInteractionHost {
    public func canvasCommitMove(_ ids: [PerformerID], delta: Point2) { commitMove(ids, by: delta) }
    public func canvasCommitForm(_ geometry: FormGeometry) { commitForm(geometry) }
    public func canvasCommitHandle(_ form: FormID, geometry: FormGeometry) { commitHandle(form, geometry: geometry) }
    public func canvasNudge(dx: Double, dy: Double) { nudge(dx: dx, dy: dy) }
    public func canvasMessage(_ text: String) { statusMessage = text }
    public func canvasTogglePlay() { togglePlay() }
    public func canvasFocusNote(_ id: NoteID) { focusNote(id) }
    public func canvasCommitNoteMove(_ id: NoteID, to position: Point2) { moveNote(id, to: position) }
    public func canvasDeleteNote(_ id: NoteID) { deleteNote(id) }
    public func canvasCommitWaypoint(_ id: PerformerID, segment: Int, to point: Point2) { commitWaypointMove(id, segment: segment, to: point) }
    public func canvasInsertWaypoint(_ id: PerformerID, atCount count: Rational, at point: Point2) { commitWaypointInsert(id, atCount: count, at: point) }
    public func canvasDeleteWaypoint(_ id: PerformerID, segment: Int) { deleteWaypoint(id, segment: segment) }
    public func canvasCommitCurve(_ id: PerformerID, segment: Int, sagitta: Double, snaps: Bool) {
        commitCurveLeg(id, segment: segment, sagitta: sagitta, snaps: snaps)
    }
    public func canvasCommitText(from start: Point2, to end: Point2) { commitText(from: start, to: end) }
    public func canvasCommitDraftShape(_ shape: DrawnShape) { addDraftShape(shape) }
    public func canvasRemoveLastDraftShape() { removeLastDraftShape() }
    public func canvasSetTool(_ tool: EditorTool) { self.tool = tool }
}

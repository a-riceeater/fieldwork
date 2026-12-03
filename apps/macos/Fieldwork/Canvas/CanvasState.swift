import CoreGraphics
import DrillTiming
import DrillCore
import FieldworkEditor

// The canvas value types (CanvasState, CanvasTransform, CanvasDot, FieldStyle, ...) live in the
// shared FieldworkEditor package, built by `EditorController.canvasState(at:)`.

/// Semantic intents the canvas reports. Previews stay inside the canvas; only
/// committed results reach the model (one command per gesture).
@MainActor
protocol FieldCanvasDelegate: AnyObject {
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
}

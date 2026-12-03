import SwiftUI
import Combine
import DrillTiming
import DrillCore
import FieldworkEditor

/// Hosts the AppKit field canvas inside the SwiftUI editor.
struct FieldCanvas: NSViewRepresentable {
    @ObservedObject var model: EditorModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> FieldCanvasView {
        let view = FieldCanvasView(frame: .zero)
        view.delegate = context.coordinator
        context.coordinator.connect(view)
        return view
    }

    func updateNSView(_ view: FieldCanvasView, context: Context) {
        view.state = model.canvasState()
        if let request = model.canvasRequest, request.token != context.coordinator.lastRequest {
            context.coordinator.lastRequest = request.token
            view.fit(request.command)
        }
    }

    @MainActor
    final class Coordinator: NSObject, FieldCanvasDelegate {
        let model: EditorModel
        var lastRequest: UUID?
        private var frames: AnyCancellable?

        func connect(_ view: FieldCanvasView) {
            model.attachPlaybackView(view)
            frames = model.playbackPosition.frames.sink { [weak self, weak view] seconds in
                guard let self, self.model.isPlaying else { return }
                view?.state = self.model.canvasState(at: seconds)
            }
        }

        init(model: EditorModel) { self.model = model }

        func canvasSelect(_ ids: Set<PerformerID>, additive: Bool) {
            if !additive { model.focusedNoteID = nil }
            if additive { model.selection.formSymmetricDifference(ids) } else { model.selection = ids }
        }
        func canvasCommitMove(_ ids: [PerformerID], delta: Point2) { model.commitMove(ids, by: delta) }
        func canvasCommitForm(_ geometry: FormGeometry) { model.commitForm(geometry) }
        func canvasCommitHandle(_ form: FormID, geometry: FormGeometry) { model.commitHandle(form, geometry: geometry) }
        func canvasNudge(dx: Double, dy: Double) { model.nudge(dx: dx, dy: dy) }
        /// Escape clears the selection first; with nothing selected it leaves canvas focus.
        func canvasClearSelection() {
            if model.selection.isEmpty, model.focusedNoteID == nil { model.focusesCanvas = false }
            model.selection = []
            model.focusedNoteID = nil
        }
        func canvasMessage(_ text: String) { model.statusMessage = text }
        func canvasTogglePlay() { model.togglePlay() }
        func canvasFocusNote(_ id: NoteID) { model.focusNote(id) }
        func canvasCommitNoteMove(_ id: NoteID, to position: Point2) { model.moveNote(id, to: position) }
        func canvasDeleteNote(_ id: NoteID) { model.deleteNote(id) }
        func canvasCommitWaypoint(_ id: PerformerID, segment: Int, to point: Point2) { model.commitWaypointMove(id, segment: segment, to: point) }
        func canvasInsertWaypoint(_ id: PerformerID, atCount count: Rational, at point: Point2) { model.commitWaypointInsert(id, atCount: count, at: point) }
        func canvasDeleteWaypoint(_ id: PerformerID, segment: Int) { model.deleteWaypoint(id, segment: segment) }
        func canvasCommitCurve(_ id: PerformerID, segment: Int, sagitta: Double, snaps: Bool) {
            model.commitCurveLeg(id, segment: segment, sagitta: sagitta, snaps: snaps)
        }
        func canvasCommitText(from start: Point2, to end: Point2) { model.commitText(from: start, to: end) }
        func canvasCommitDraftShape(_ shape: DrawnShape) { model.addDraftShape(shape) }
        func canvasRemoveLastDraftShape() { model.removeLastDraftShape() }
    }
}

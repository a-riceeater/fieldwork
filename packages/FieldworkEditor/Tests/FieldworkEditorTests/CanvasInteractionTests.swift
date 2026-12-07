import XCTest
#if canImport(CoreGraphics)
import CoreGraphics // CGPoint and CGRect members on macOS 26 (see CanvasInteraction.swift)
#endif
import DrillTiming
import DrillCore
@testable import FieldworkEditor

/// The shared canvas gestures, driven the way a platform canvas drives them: view points, +y up.
final class CanvasInteractionTests: XCTestCase {
    private func makeCanvas(performers: Int = 4) throws -> (EditorController, CanvasInteraction) {
        let session = try DocumentSession(show: Show.makeNew(title: "Canvas", measures: 16))
        try session.perform(try session.show.makeRoster([RosterSectionRequest(name: "Trumpet", prefix: "T", count: performers)]))
        let preset = session.show.sets[0].id
        let points = (0..<performers).map { Point2(Double($0) * 4 - 6, 0) }
        try session.perform(.setPlacements(preset, Dictionary(uniqueKeysWithValues: zip(session.show.performers.map(\.id), points).map {
            ($0, Placement.placed(Position(x: $1.x, y: $1.y)))
        })))
        let editor = EditorController(session: session, assets: [:], preferences: MemoryPreferences())
        editor.snapEnabled = false
        let canvas = CanvasInteraction()
        canvas.host = editor
        canvas.resize(to: CGSize(width: 1200, height: 700))
        canvas.state = editor.canvasState()
        canvas.fit(.fitField)
        return (editor, canvas)
    }

    private func refresh(_ editor: EditorController, _ canvas: CanvasInteraction) { canvas.state = editor.canvasState() }

    func testClickSelectsAndShiftClickExtends() throws {
        let (editor, canvas) = try makeCanvas()
        let ids = editor.show.performers.map(\.id)
        let first = canvas.view(Point2(-6, 0)), second = canvas.view(Point2(-2, 0))
        canvas.pointerDown(at: first, clickCount: 1, modifiers: [])
        canvas.pointerUp(at: first, clickCount: 1, modifiers: [])
        XCTAssertEqual(editor.selection, [ids[0]])
        refresh(editor, canvas)
        canvas.pointerDown(at: second, clickCount: 1, modifiers: .shift)
        canvas.pointerUp(at: second, clickCount: 1, modifiers: .shift)
        XCTAssertEqual(editor.selection, [ids[0], ids[1]])
    }

    func testDraggingPreviewsThenCommitsOneMoveAndEscapeCancels() throws {
        let (editor, canvas) = try makeCanvas()
        let id = editor.show.performers[0].id
        let start = canvas.view(Point2(-6, 0))
        canvas.pointerDown(at: start, clickCount: 1, modifiers: [])
        refresh(editor, canvas)
        canvas.pointerDragged(to: canvas.view(Point2(-5, 1)), modifiers: [])
        XCTAssertEqual(canvas.dragPreview?.ids, [id])
        XCTAssertEqual(canvas.dragPreview?.delta.x ?? 0, 1, accuracy: 1e-6)
        // Escape drops the preview first; nothing moved.
        canvas.keyDown(.escape, modifiers: [], isRepeat: false)
        XCTAssertNil(canvas.dragPreview)
        canvas.pointerUp(at: canvas.view(Point2(-5, 1)), clickCount: 1, modifiers: [])
        XCTAssertEqual(try XCTUnwrap(editor.show.formation(editor.currentSetID)[id].position).x, -6, accuracy: 1e-9)

        canvas.pointerDown(at: start, clickCount: 1, modifiers: [])
        canvas.pointerDragged(to: canvas.view(Point2(-5, 1)), modifiers: [])
        canvas.pointerUp(at: canvas.view(Point2(-5, 1)), clickCount: 1, modifiers: [])
        let moved = try XCTUnwrap(editor.show.formation(editor.currentSetID)[id].position)
        XCTAssertEqual(moved.x, -5, accuracy: 1e-6)
        XCTAssertEqual(moved.y, 1, accuracy: 1e-6)
        XCTAssertEqual(editor.undoName, "Move Performer", "One undoable command")
    }

    func testAxisLockAndSnapShapeTheDrag() throws {
        let (editor, canvas) = try makeCanvas()
        editor.axisLock = .horizontal
        editor.snapEnabled = true
        refresh(editor, canvas)
        canvas.pointerDown(at: canvas.view(Point2(-6, 0)), clickCount: 1, modifiers: [])
        refresh(editor, canvas)
        canvas.pointerDragged(to: canvas.view(Point2(-4.9, 3)), modifiers: [])
        let delta = try XCTUnwrap(canvas.dragPreview).delta
        XCTAssertEqual(delta.y, 0)
        let step = editor.show.field.stepSize * editor.snapSteps
        XCTAssertEqual((-6 + delta.x) / step, ((-6 + delta.x) / step).rounded(), accuracy: 1e-6, "Lands on the snap grid")
        // Holding the bypass modifier drags freely.
        canvas.pointerDragged(to: canvas.view(Point2(-4.9, 3)), modifiers: .option)
        XCTAssertEqual(try XCTUnwrap(canvas.dragPreview).delta.x, 1.1, accuracy: 1e-6)
    }

    func testBoxSelectAndEmptyClickClears() throws {
        let (editor, canvas) = try makeCanvas()
        let ids = editor.show.performers.map(\.id)
        canvas.pointerDown(at: canvas.view(Point2(-8, 2)), clickCount: 1, modifiers: [])
        canvas.pointerDragged(to: canvas.view(Point2(-1, -2)), modifiers: [])
        XCTAssertEqual(canvas.overlay().over.count, 1, "The selection box previews")
        canvas.pointerUp(at: canvas.view(Point2(-1, -2)), clickCount: 1, modifiers: [])
        XCTAssertEqual(editor.selection, [ids[0], ids[1]])
        canvas.pointerDown(at: canvas.view(Point2(0, 10)), clickCount: 1, modifiers: [])
        canvas.pointerUp(at: canvas.view(Point2(0, 10)), clickCount: 1, modifiers: [])
        XCTAssertTrue(editor.selection.isEmpty)
    }

    func testNudgeStepsBySteps() throws {
        let (editor, canvas) = try makeCanvas()
        let id = editor.show.performers[0].id
        editor.selection = [id]
        refresh(editor, canvas)
        XCTAssertTrue(canvas.keyDown(.right, modifiers: .shift, isRepeat: false))
        XCTAssertEqual(try XCTUnwrap(editor.show.formation(editor.currentSetID)[id].position).x, -6 + 4 * editor.show.field.stepSize, accuracy: 1e-6)
        XCTAssertFalse(canvas.keyDown(.returnKey, modifiers: [], isRepeat: false), "Return goes to the window")
    }

    func testSingleKeysChooseToolsOnlyWithoutModifiers() throws {
        let (editor, canvas) = try makeCanvas()
        XCTAssertTrue(canvas.keyDown(.toolLine, modifiers: [], isRepeat: false))
        XCTAssertEqual(editor.tool, .line)
        refresh(editor, canvas)
        XCTAssertFalse(canvas.keyDown(.toolCurve, modifiers: .command, isRepeat: false), "Chords belong to the menus")
        XCTAssertFalse(canvas.keyDown(.toolCurve, modifiers: .shift, isRepeat: false))
        XCTAssertEqual(editor.tool, .line)
        XCTAssertTrue(canvas.keyDown(.toolSelect, modifiers: [], isRepeat: false))
        XCTAssertEqual(editor.tool, .select)
    }

    func testSpaceTapPlaysAndSpaceDragPans() throws {
        let (editor, canvas) = try makeCanvas()
        canvas.keyDown(.space, modifiers: [], isRepeat: false)
        canvas.keyUp(.space)
        XCTAssertTrue(editor.isPlaying)
        editor.pause()
        let center = canvas.transform.center
        canvas.keyDown(.space, modifiers: [], isRepeat: false)
        canvas.pointerDown(at: CGPoint(x: 600, y: 350), clickCount: 1, modifiers: [])
        canvas.pointerDragged(to: CGPoint(x: 700, y: 350), modifiers: [])
        canvas.pointerUp(at: CGPoint(x: 700, y: 350), clickCount: 1, modifiers: [])
        canvas.keyUp(.space)
        XCTAssertFalse(editor.isPlaying, "A pan is not a tap")
        XCTAssertLessThan(canvas.transform.center.x, center.x)
        XCTAssertFalse(canvas.followsFieldFit)
        canvas.fit(.fitField)
        XCTAssertTrue(canvas.followsFieldFit)
    }

    func testZoomOutStopsAtTheFieldFit() throws {
        let (_, canvas) = try makeCanvas()
        let fitted = canvas.transform.scale
        canvas.scroll(dx: 0, dy: 3, at: CGPoint(x: 600, y: 350), precise: false, modifiers: [])
        XCTAssertGreaterThan(canvas.transform.scale, fitted)
        canvas.scroll(dx: 0, dy: -30, at: CGPoint(x: 600, y: 350), precise: false, modifiers: [])
        XCTAssertEqual(canvas.transform.scale, fitted, accuracy: 1e-9)
        XCTAssertTrue(canvas.followsFieldFit)
    }

    func testCurveToolPlacesPointsAndFinishesWithReturn() throws {
        let (editor, canvas) = try makeCanvas()
        editor.selectAll()
        editor.tool = .curve
        refresh(editor, canvas)
        for p in [Point2(-10, 6), Point2(0, 10), Point2(10, 6)] {
            canvas.pointerDown(at: canvas.view(p), clickCount: 1, modifiers: [])
            canvas.pointerUp(at: canvas.view(p), clickCount: 1, modifiers: [])
        }
        XCTAssertEqual(canvas.curvePoints.count, 3)
        XCTAssertTrue(canvas.keyDown(.delete, modifiers: [], isRepeat: false))
        XCTAssertEqual(canvas.curvePoints.count, 2, "Delete removes the last point")
        XCTAssertTrue(canvas.keyDown(.returnKey, modifiers: [], isRepeat: false))
        XCTAssertTrue(canvas.curvePoints.isEmpty)
        XCTAssertNotNil(editor.pendingJob, "Finishing arranges the selection along the curve")
    }

    func testNotesWrapAndHitTest() throws {
        XCTAssertEqual(CanvasInteraction.wrap("one two three", width: 40, glyph: 5), ["one two", "three"])
        XCTAssertEqual(CanvasInteraction.wrap("abcdefghij", width: 20, glyph: 5), ["abcd", "efgh", "ij"])
        let (editor, canvas) = try makeCanvas()
        editor.addNote()
        let note = try XCTUnwrap(editor.focusedNote)
        editor.canvasClearSelection()
        refresh(editor, canvas)
        let box = canvas.layout(try XCTUnwrap(canvas.state?.notes.first)).box
        canvas.pointerDown(at: CGPoint(x: box.midX, y: box.midY), clickCount: 1, modifiers: [])
        XCTAssertEqual(editor.focusedNote?.id, note.id)
        canvas.pointerDragged(to: CGPoint(x: box.midX + canvas.transform.scale * 2, y: box.midY), modifiers: [])
        canvas.pointerUp(at: CGPoint(x: box.midX + canvas.transform.scale * 2, y: box.midY), clickCount: 1, modifiers: [])
        XCTAssertEqual(try XCTUnwrap(editor.show.fieldNote(note.id)).position.x, note.position.x + 2, accuracy: 1e-6)
    }
}

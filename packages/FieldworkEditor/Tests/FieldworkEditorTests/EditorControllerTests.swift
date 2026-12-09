import XCTest
import DrillTiming
import DrillCore
@testable import FieldworkEditor

final class EditorControllerTests: XCTestCase {
    private func makeEditor(performers: Int = 4) throws -> EditorController {
        let session = try DocumentSession(show: Show.makeNew(title: "Editor", measures: 16))
        try session.perform(try session.show.makeRoster([RosterSectionRequest(name: "Trumpet", prefix: "T", count: performers)]))
        let preset = session.show.sets[0].id
        let points = (0..<performers).map { Point2(Double($0) * 2 - 3, 0) }
        try session.perform(.setPlacements(preset, Dictionary(uniqueKeysWithValues: zip(session.show.performers.map(\.id), points).map {
            ($0, Placement.placed(Position(x: $1.x, y: $1.y)))
        })))
        return EditorController(session: session, assets: [:], preferences: MemoryPreferences())
    }

    func testAddingSteppingAndDeletingSetsReportsChanges() throws {
        let editor = try makeEditor()
        _ = editor.takeChanges()
        editor.addSet(counts: 8)
        XCTAssertEqual(editor.setsInMovement.count, 2)
        XCTAssertEqual(editor.currentSetID, editor.setsInMovement[1].id)
        let changes = editor.takeChanges()
        XCTAssertTrue(changes.contains(.document))
        XCTAssertTrue(changes.contains(.currentSet))
        XCTAssertEqual(editor.takeChanges(), [])

        editor.stepSet(-1)
        XCTAssertEqual(editor.currentSetID, editor.setsInMovement[0].id)
        editor.stepSet(5)
        XCTAssertEqual(editor.currentSetID, editor.setsInMovement[1].id)
        XCTAssertEqual(editor.playheadSeconds, try XCTUnwrap(editor.map).audioTime(at: editor.setsInMovement[1].cursor), accuracy: 1e-9)

        editor.deleteCurrentSet()
        XCTAssertEqual(editor.setsInMovement.count, 1)
        editor.deleteCurrentSet()
        XCTAssertEqual(editor.statusMessage, "The preset cannot be deleted. Clear its positions instead.")
        editor.undo()
        XCTAssertEqual(editor.setsInMovement.count, 2)
        XCTAssertEqual(editor.undoName, "Add Set")
    }

    func testUndoingAnAddedSetStaysWhereItWas() throws {
        let editor = try makeEditor()
        editor.addSet(counts: 8)
        editor.addSet(counts: 8)
        let sets = editor.setsInMovement.map(\.id)
        editor.selectSet(sets[0])
        editor.addSet(counts: 8)
        XCTAssertEqual(editor.setsInMovement.count, 4)
        let added = editor.currentSetID
        XCTAssertFalse(sets.contains(added))
        editor.undo()
        XCTAssertEqual(editor.setsInMovement.map(\.id), sets)
        // The set now where the added one was, not the last set.
        XCTAssertEqual(editor.currentSetID, sets[1])
    }

    func testArrangementJobCommitsOnlyWhenItsStartStillHolds() throws {
        let editor = try makeEditor()
        editor.selectAll()
        let ids = Array(editor.selection)
        editor.commitForm(.line(start: Point2(-6, 4), end: Point2(6, 4)))
        let job = try XCTUnwrap(editor.pendingJob)
        XCTAssertTrue(editor.isArranging)
        XCTAssertFalse(editor.isEditable)
        job.run()
        editor.finish(job)
        XCTAssertFalse(editor.isArranging)
        XCTAssertEqual(editor.show.forms.count, 1)
        let formation = editor.show.formation(editor.currentSetID)
        for id in ids { XCTAssertEqual(try XCTUnwrap(formation[id].position).point.y, 4, accuracy: 1e-9) }

        // A job whose selection changed before it finished is dropped.
        editor.commitForm(.line(start: Point2(-6, -4), end: Point2(6, -4)))
        let stale = try XCTUnwrap(editor.pendingJob)
        stale.run()
        editor.selection = [ids[0]]
        XCTAssertNil(editor.pendingJob)
        editor.finish(stale)
        XCTAssertEqual(editor.show.forms.count, 1)
    }

    func testJobRunnerRunsArrangementsImmediately() throws {
        let editor = try makeEditor()
        editor.jobRunner = { [unowned editor] job in
            job.run()
            editor.finish(job)
        }
        editor.selectAll()
        editor.placeSelection(in: .circle)
        XCTAssertFalse(editor.isArranging)
        XCTAssertEqual(editor.undoName, editor.session.undoName)
        XCTAssertNotNil(editor.session.undoName)
    }

    func testDrawNextSetKeepsItsOwnUndoAndAsksBeforeLeaving() throws {
        let editor = try makeEditor()
        editor.drawNextSet(counts: 8)
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertEqual(draft.setID, editor.currentSetID)
        editor.addDraftShape(.line(start: Point2(-4, 6), end: Point2(4, 6)))
        XCTAssertEqual(editor.draft?.shapes.count, 1)
        XCTAssertEqual(editor.undoName, "Draw Shape")
        XCTAssertEqual(editor.canvasState().caption, "Drawing set \(editor.currentSet!.label) · 4 performers")
        XCTAssertEqual(editor.canvasState().draft?.preview.count, 4)
        editor.undo()
        XCTAssertEqual(editor.draft?.shapes.count, 0)
        editor.redo()
        XCTAssertEqual(editor.draft?.shapes.count, 1)

        // Leaving with an unrouted drawing waits for a choice.
        let preset = editor.setsInMovement[0].id
        editor.selectSet(preset)
        XCTAssertTrue(editor.showsDraftExitConfirmation)
        XCTAssertNotEqual(editor.currentSetID, preset)
        editor.confirmDraftExit()
        XCTAssertNil(editor.draft)
        XCTAssertEqual(editor.currentSetID, preset)
    }

    func testPlaybackFollowsTheTransportAndSnapsToArrivals() throws {
        let editor = try makeEditor()
        editor.addSet(counts: 8)
        let preset = editor.setsInMovement[0], arrival = editor.setsInMovement[1]
        let arrivalTime = try XCTUnwrap(editor.map).audioTime(at: arrival.cursor)
        editor.selectSet(preset.id)
        editor.play()
        XCTAssertTrue(editor.isPlaying)
        XCTAssertFalse(editor.isEditable)
        editor.seek(to: arrivalTime / 2)
        editor.tick()
        XCTAssertTrue(editor.canvasState().caption.contains("Set \(preset.label) → \(arrival.label)"))
        editor.pause()
        XCTAssertTrue(editor.isBetweenSets)
        XCTAssertTrue(editor.canvasState().caption.hasSuffix("· select a set to edit"))
        editor.seek(to: arrivalTime)
        XCTAssertFalse(editor.isBetweenSets)
        XCTAssertEqual(editor.currentSetID, arrival.id)
        XCTAssertTrue(editor.isEditable)
    }

    func testProjectSettingsApplyAsOneUndoableStep() throws {
        let editor = try makeEditor()
        let original = editor.show.field
        XCTAssertEqual(editor.projectSettingsField(preset: original.preset, length: 1, width: 1), original,
                       "An unchanged preset keeps the current field")
        let custom = editor.projectSettingsField(preset: .custom, length: 80, width: 50)
        XCTAssertEqual(custom.length, 80)
        XCTAssertEqual(custom.stepSize, original.stepSize, "Custom keeps the step size")

        editor.applyProjectSettings(preset: .custom, length: 80, width: 50, countingMode: .counts)
        XCTAssertEqual(editor.show.field.length, 80)
        XCTAssertEqual(editor.show.countingMode, .counts)
        editor.undo()
        XCTAssertEqual(editor.show.field, original)
        XCTAssertEqual(editor.show.countingMode, .measures, "Both settings undo together")

        let revision = editor.revision
        editor.applyProjectSettings(preset: original.preset, length: 0, width: 0, countingMode: .measures)
        XCTAssertEqual(editor.revision, revision, "Nothing changed, nothing committed")
    }

    func testViewPreferencesPersist() throws {
        let preferences = MemoryPreferences()
        let session = try DocumentSession(show: Show.makeNew(title: "Prefs", measures: 4))
        let editor = EditorController(session: session, assets: [:], preferences: preferences)
        editor.fieldStyle = .texturedGrass
        editor.circlesOnly = true
        editor.labelPlacement = .offset
        let reopened = EditorController(session: session, assets: [:], preferences: preferences)
        XCTAssertEqual(reopened.fieldStyle, .texturedGrass)
        XCTAssertTrue(reopened.circlesOnly)
        XCTAssertEqual(reopened.labelPlacement, .offset)
    }

    func testSetDetailMatchesTheNavigator() {
        XCTAssertEqual(EditorController.setDetail(isPreset: false, counts: Rational(16), music: "m. 222-223", arrivalCount: Rational(208), countsOnly: true),
                       "Count 208 · 16 counts · m. 222-223")
        XCTAssertEqual(EditorController.setDetail(isPreset: true, counts: Rational(0), music: "m. 1", arrivalCount: Rational(0), countsOnly: true),
                       "Preset · m. 1")
        XCTAssertEqual(EditorController.setDetail(isPreset: false, counts: Rational(16), music: "m17 b1", arrivalCount: nil, countsOnly: false),
                       "Arrival m17 b1 · move 16 counts")
    }

    func testReadOnlyShowsRefuseEdits() throws {
        let editor = try makeEditor()
        editor.readOnlyReason = "Made by a newer Fieldwork."
        editor.addSet(counts: 8)
        XCTAssertEqual(editor.setsInMovement.count, 1)
        XCTAssertEqual(editor.statusMessage, "This show is read-only.")
        // Like the Mac, a read-only show draws the evaluated frame, so its caption is the playback one.
        XCTAssertFalse(editor.isEditable)
    }
}

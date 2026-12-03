import XCTest
import DrillCore
import DrillDocument
import FieldworkEditor
@testable import FieldworkCore

/// New shows, opening with progress, verified saves and crash recovery through ABI v2.
final class DocumentExportTests: XCTestCase, EditorCalls {

    func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fw-recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testNewShowTemplateBuildsRosterTimingAndSets() throws {
        let editor = makeEditor(options: #"""
        {"newShow":{"title":"Opener","field":"collegeFootball","sections":[{"name":"Trumpet","prefix":"T","count":3},{"name":"Tuba","prefix":"","count":2}],
          "countingMode":"counts","bpm":144,"setCount":3,"countsPerSet":8}}
        """#)
        defer { fw_editor_destroy(editor) }
        let document = state(editor, FWPart.document)["document"] as! [String: Any]
        XCTAssertEqual(document["title"] as? String, "Opener")
        XCTAssertEqual((document["performers"] as! [Any]).count, 5)
        XCTAssertEqual((document["sets"] as! [Any]).count, 3)
        XCTAssertEqual(document["countingMode"] as? String, "counts")
        XCTAssertEqual(((document["sections"] as! [[String: Any]])[1])["prefix"] as? String, "T", "An empty letter falls back to the name's first")
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["dirty"] as? Bool, false)

        var handle: UInt64 = 0
        let bad = Array(#"{"newShow":{"field":"moon"}}"#.utf8)
        XCTAssertEqual(json { fw_editor_create(nil, 0, bad, Int64(bad.count), &handle, $0, $1) }.0, FWStatus.invalidArgument)
    }

    func testOpenJobReportsProgressAndHandsOverTheEditor() throws {
        let bytes = try sampleDocument()
        var open: UInt64 = 0
        let created = bytes.withUnsafeBytes { fw_open_create($0.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), nil, 0, &open) }
        XCTAssertEqual(created, 0)
        defer { fw_open_destroy(open) }
        var editor: UInt64 = 0
        XCTAssertEqual(json { fw_open_finish(open, &editor, $0, $1) }.0, FWStatus.invalidArgument, "Not finished before running")
        let done = expectation(description: "open")
        let job = open
        DispatchQueue.global().async { XCTAssertEqual(fw_open_run(job), 0); done.fulfill() }
        wait(for: [done], timeout: 10)
        var stage: Int32 = 0, fraction = 0.0, finished: Int32 = 0
        XCTAssertEqual(fw_open_progress(open, &stage, &fraction, &finished), 0)
        XCTAssertEqual(finished, 1)
        XCTAssertEqual(stage, FWOpenStage.preparing.rawValue)
        XCTAssertEqual(json { fw_open_finish(open, &editor, $0, $1) }.0, 0)
        XCTAssertNotEqual(editor, 0)
        fw_editor_destroy(editor)

        var broken: UInt64 = 0
        let junk = Array("not a show".utf8)
        XCTAssertEqual(fw_open_create(junk, Int64(junk.count), nil, 0, &broken), 0)
        defer { fw_open_destroy(broken) }
        fw_open_run(broken)
        XCTAssertEqual(json { fw_open_finish(broken, &editor, $0, $1) }.0, FWStatus.decodeFailed)
    }

    func testJournalRecoversUnsavedChangesAndCleanCloseDiscardsIt() throws {
        let journal = try temporaryDirectory().appendingPathComponent("a", isDirectory: true)
        let options = #"{"recoveryDirectory":"\#(journal.path.replacingOccurrences(of: "\\", with: "\\\\"))","file":"C:\\shows\\x.fieldwork"}"#
        let editor = makeEditor(try sampleDocument(), options: options)
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["journal"] as? Bool, true)
        intent(editor, #"{"type":"renameShow","title":"Unsaved Title"}"#)
        intent(editor, #"{"type":"addSet","counts":4}"#)

        // The app "crashes": the editor is never destroyed. The journal describes the changes.
        let path = Array(journal.path.utf8)
        let inspected = json { fw_recovery_inspect(path, Int64(path.count), $0, $1) }
        XCTAssertEqual(inspected.0, 0)
        XCTAssertEqual(inspected.1["changes"] as? Int, 2)
        XCTAssertEqual(inspected.1["file"] as? String, #"C:\shows\x.fieldwork"#)

        var restored: UInt64 = 0
        let restoreResult = json { fw_recovery_restore(path, Int64(path.count), nil, 0, &restored, $0, $1) }
        XCTAssertEqual(restoreResult.0, 0, "\(restoreResult.1)")
        defer { fw_editor_destroy(restored) }
        let status = state(restored, FWPart.status)["status"] as! [String: Any]
        XCTAssertEqual(status["title"] as? String, "Unsaved Title")
        XCTAssertEqual(status["dirty"] as? Bool, true)
        XCTAssertNotNil(status["recovered"] as? String)

        // A clean close discards the journal.
        fw_editor_destroy(editor)
        XCTAssertEqual(json { fw_recovery_inspect(path, Int64(path.count), $0, $1) }.1["empty"] as? Bool, true)
    }

    func testSavingRestartsTheJournalAndRefusesReadOnlyShows() throws {
        let journal = try temporaryDirectory().appendingPathComponent("b", isDirectory: true)
        let options = #"{"recoveryDirectory":"\#(journal.path.replacingOccurrences(of: "\\", with: "\\\\"))"}"#
        let editor = makeEditor(try sampleDocument(), options: options)
        defer { fw_editor_destroy(editor) }
        intent(editor, #"{"type":"renameShow","title":"Saved"}"#)
        var data: UnsafeMutablePointer<UInt8>?
        var length: Int64 = 0
        XCTAssertEqual(fw_editor_encode(editor, 1, &data, &length), 0)
        fw_buffer_free(data, length)
        let path = Array(journal.path.utf8)
        XCTAssertEqual(json { fw_recovery_inspect(path, Int64(path.count), $0, $1) }.1["empty"] as? Bool, true, "Saved changes need no recovery")

        // Encoding without marking saved leaves the show edited until the frontend confirms the write.
        intent(editor, #"{"type":"renameShow","title":"Written"}"#)
        XCTAssertEqual(fw_editor_encode(editor, 0, &data, &length), 0)
        fw_buffer_free(data, length)
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["dirty"] as? Bool, true)
        intent(editor, #"{"type":"markSaved"}"#)
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["dirty"] as? Bool, false)
        XCTAssertEqual(json { fw_recovery_inspect(path, Int64(path.count), $0, $1) }.1["empty"] as? Bool, true)

        let bridge = try XCTUnwrap(EditorRegistry.shared.editor(editor))
        bridge.editor.readOnlyReason = "Made by a newer Fieldwork."
        XCTAssertEqual(json { fw_editor_encode(editor, 1, $0, $1) }.0, FWStatus.commandFailed)
    }

    func testCatalogListsFieldsInstrumentsAndTheDefaultEnsemble() throws {
        let catalog = json { fw_catalog($0, $1) }
        XCTAssertEqual(catalog.0, 0)
        let fields = catalog.1["fields"] as! [[String: Any]]
        XCTAssertEqual(fields.first?["id"] as? String, "highSchoolFootball")
        XCTAssertFalse(fields.contains { $0["id"] as? String == "custom" })
        XCTAssertGreaterThan((fields.first?["checkpoints"] as! [Any]).count, 10)
        XCTAssertEqual((catalog.1["families"] as! [Any]).count, InstrumentPreset.Family.allCases.count)
        XCTAssertEqual((catalog.1["defaultSections"] as! [Any]).count, ShowTemplate.defaultSections.count)
    }
}

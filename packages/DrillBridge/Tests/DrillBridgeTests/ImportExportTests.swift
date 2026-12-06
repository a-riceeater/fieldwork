import XCTest
@testable import FieldworkCore

/// Import Drill through the C ABI: the dialog's rules, and a run that ends in a plain explanation
/// (the converter is not bundled beside the test runner, so the run cannot convert).
final class ImportExportTests: XCTestCase, EditorCalls {
    func testCheckReportsWhatConvertStillNeeds() {
        let empty = Array("{}".utf8)
        XCTAssertEqual(json { fw_import_check(empty, Int64(empty.count), $0, $1) }.1["missing"] as? String, "Choose where to save the show.")
        let ready = Array(#"{"showDestination":"C:/shows/show.fieldwork","stepsPerUnit":"1,6"}"#.utf8)
        XCTAssertNil(json { fw_import_check(ready, Int64(ready.count), $0, $1) }.1["missing"])
        let music = Array(#"{"showDestination":"C:/s.fieldwork","exportMusicXML":true}"#.utf8)
        XCTAssertEqual(json { fw_import_check(music, Int64(music.count), $0, $1) }.1["missing"] as? String, "Choose where to save the MusicXML file.")
    }

    func testARunEndsWithAProgressDoneAndAnExplanation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = Array(folder.appendingPathComponent("show.3du").path.utf8)
        let choices = Array(try JSONSerialization.data(withJSONObject: ["showDestination": folder.appendingPathComponent("show.fieldwork").path]))
        var handle: UInt64 = 0
        XCTAssertEqual(fw_import_create(source, Int64(source.count), choices, Int64(choices.count), &handle), 0)
        defer { fw_import_destroy(handle) }
        XCTAssertEqual(json { fw_import_progress(handle, $0, $1) }.1["done"] as? Bool, false)
        XCTAssertEqual(fw_import_run(handle), 0)
        XCTAssertEqual(json { fw_import_progress(handle, $0, $1) }.1["done"] as? Bool, true)
        let finish = json { fw_import_finish(handle, $0, $1) }
        XCTAssertNotEqual(finish.0, 0)
        XCTAssertTrue((finish.1["error"] as? String ?? "").contains("Converter:"), "names the converter build: \(finish.1)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("show.fieldwork").path), "nothing half-written")
        let realign = json { fw_import_realign(handle, 0.5, $0, $1) }
        XCTAssertNotEqual(realign.0, 0, "no count track to realign")
    }

    func testCancelBeforeRunReportsCancelled() {
        let source = Array("C:/show.3du".utf8)
        let choices = Array(#"{"showDestination":"C:/show.fieldwork"}"#.utf8)
        var handle: UInt64 = 0
        XCTAssertEqual(fw_import_create(source, Int64(source.count), choices, Int64(choices.count), &handle), 0)
        defer { fw_import_destroy(handle) }
        XCTAssertEqual(fw_import_cancel(handle), 0)
        XCTAssertEqual(fw_import_run(handle), 0)
        XCTAssertEqual(json { fw_import_finish(handle, $0, $1) }.1["cancelled"] as? Bool, true)
    }
}

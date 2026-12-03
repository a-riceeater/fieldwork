import XCTest
import DrillCore
import DrillDocument
import FieldworkEditor
@testable import FieldworkCore

/// ABI v2 editor surface, called through raw pointers as the C++ frontend calls it.
final class EditorExportTests: XCTestCase, EditorCalls {
    func testSetIntentsReportChangesAndUpdateState() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        let before = (state(editor, FWPart.document)["document"] as! [String: Any])["sets"] as! [[String: Any]]
        XCTAssertNotNil(before.first?["detail"])

        let added = intent(editor, #"{"type":"addSet","counts":8}"#)
        XCTAssertEqual(added.status, 0)
        XCTAssertTrue(added.changes.contains(.document))
        XCTAssertTrue(added.changes.contains(.currentSet))
        let after = state(editor, FWPart.document | FWPart.inspector | FWPart.toolbar)
        XCTAssertEqual(((after["document"] as! [String: Any])["sets"] as! [Any]).count, before.count + 1)
        XCTAssertEqual((after["inspector"] as! [String: Any])["currentSet"] as? Int, 1)
        XCTAssertEqual((after["toolbar"] as! [String: Any])["canUndo"] as? Bool, true)

        XCTAssertTrue(intent(editor, #"{"type":"undo"}"#).changes.contains(.document))
        XCTAssertEqual(((state(editor, FWPart.document)["document"] as! [String: Any])["sets"] as! [Any]).count, before.count)

        XCTAssertEqual(intent(editor, #"{"type":"selectSet","index":99}"#).status, FWStatus.invalidArgument)
        XCTAssertEqual(intent(editor, #"{"type":"nonsense"}"#).status, FWStatus.invalidArgument)
    }

    func testPointerSelectsAndDragsThroughTheEditor() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        guard let bridge = EditorRegistry.shared.editor(editor) else { return XCTFail() }
        let performer = bridge.editor.show.performers[0]
        let start = try XCTUnwrap(bridge.editor.show.formation(bridge.editor.currentSetID)[performer.id].position)
        var changes: UInt32 = 0
        XCTAssertEqual(fw_canvas_pointer(editor, 0, start.x, start.y, 0, 0.5, &changes), 0)
        XCTAssertTrue(EditorChanges(rawValue: changes).contains(.selection))
        let step = bridge.editor.show.field.stepSize
        XCTAssertEqual(fw_canvas_pointer(editor, 1, start.x + 2.2 * step, start.y, 0, 0, &changes), 0)
        XCTAssertEqual(changes & fwChangedDrag, fwChangedDrag)
        XCTAssertEqual(fw_canvas_pointer(editor, 2, start.x + 2.2 * step, start.y, 0, 0, &changes), 0)
        XCTAssertTrue(EditorChanges(rawValue: changes).contains(.document))
        let moved = try XCTUnwrap(bridge.editor.show.formation(bridge.editor.currentSetID)[performer.id].position)
        XCTAssertEqual(moved.x - start.x, 2 * step, accuracy: 1e-9)

        // The frame marks the selection and has one row per performer.
        var size: Int64 = 0
        XCTAssertEqual(fw_canvas_frame(editor, 0, 0, nil, 0, &size), FWPreview.bufferTooSmall)
        var buffer = [UInt8](repeating: 0, count: Int(size))
        XCTAssertEqual(buffer.withUnsafeMutableBytes { fw_canvas_frame(editor, 0, 0, $0.baseAddress, size, &size) }, 0)
        let rows = buffer.withUnsafeBytes { raw -> [FWXFramePerformer] in
            let header = raw.load(as: FWXFrameHeader.self)
            return (0..<Int(header.performerCount)).map { raw.load(fromByteOffset: MemoryLayout<FWXFrameHeader>.stride + $0 * MemoryLayout<FWXFramePerformer>.stride, as: FWXFramePerformer.self) }
        }
        XCTAssertEqual(rows.count, bridge.editor.show.performers.count)
        XCTAssertEqual(rows[0].flags & FWPreview.selected, FWPreview.selected)
        XCTAssertEqual(Double(rows[0].x), moved.x, accuracy: 1e-4)
    }

    func testJobsRunOnAWorkerAndCommitOnTheEditorThread() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        let bridge = try XCTUnwrap(EditorRegistry.shared.editor(editor))
        bridge.editor.buildArrangement { _ in .renameShow("Arranged") }
        var job: UInt64 = 0
        XCTAssertEqual(fw_job_take(editor, &job), 0)
        XCTAssertNotEqual(job, 0)
        defer { fw_job_destroy(job) }
        var changes: UInt32 = 0
        XCTAssertEqual(fw_job_commit(editor, job, &changes), FWStatus.invalidArgument, "Unfinished jobs are refused")
        let done = expectation(description: "worker")
        let taken = job
        DispatchQueue.global().async { XCTAssertEqual(fw_job_run(taken), 0); done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(fw_job_commit(editor, job, &changes), 0)
        XCTAssertTrue(EditorChanges(rawValue: changes).contains(.document))
        XCTAssertEqual(bridge.editor.show.title, "Arranged")
        var none: UInt64 = 1
        XCTAssertEqual(fw_job_take(editor, &none), 0)
        XCTAssertEqual(none, 0)
    }

    func testPreferencesRoundTripAndPlaybackTicks() throws {
        let editor = makeEditor(options: #"{"title":"New","preferences":{"FieldworkAlwaysShowLabels":true}}"#)
        defer { fw_editor_destroy(editor) }
        let toolbar = state(editor, FWPart.toolbar)["toolbar"] as! [String: Any]
        XCTAssertEqual(toolbar["alwaysShowLabels"] as? Bool, true)
        intent(editor, #"{"type":"preference","key":"circlesOnly","value":true}"#)
        let prefs = state(editor, FWPart.preferences)["preferences"] as! [String: Any]
        XCTAssertEqual(prefs["FieldworkCirclesOnly"] as? Bool, true)
        XCTAssertEqual((state(editor, FWPart.document)["document"] as! [String: Any])["title"] as? String, "New")

        XCTAssertTrue(intent(editor, #"{"type":"play"}"#).changes.contains(.playback))
        var seconds = 0.0, changes: UInt32 = 0
        XCTAssertEqual(fw_editor_tick(editor, &seconds, &changes), 0)
        intent(editor, #"{"type":"pause"}"#)
        XCTAssertEqual((state(editor, FWPart.playback)["playback"] as! [String: Any])["playing"] as? Bool, false)
    }

    func testEncodeRoundTripsAndMarksSaved() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        intent(editor, #"{"type":"renameShow","title":"Saved Show"}"#)
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["dirty"] as? Bool, true)
        var data: UnsafeMutablePointer<UInt8>?
        var length: Int64 = 0
        XCTAssertEqual(fw_editor_encode(editor, 1, &data, &length), 0)
        let bytes = Data(bytes: data!, count: Int(length))
        fw_buffer_free(data, length)
        XCTAssertEqual((state(editor, FWPart.status)["status"] as! [String: Any])["dirty"] as? Bool, false)
        XCTAssertEqual(try DocumentCodec.decode(bytes).show.title, "Saved Show")
        XCTAssertEqual(fw_editor_intent(9_999, nil, 0, nil, nil, nil), FWStatus.invalidArgument)
    }
}

/// Raw-pointer calls shared by the ABI v2 tests.
protocol EditorCalls {}

extension EditorCalls {
    func json(_ body: (UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, UnsafeMutablePointer<Int64>) -> Int32) -> (Int32, [String: Any]) {
        var data: UnsafeMutablePointer<UInt8>?
        var length: Int64 = 0
        let status = body(&data, &length)
        defer { fw_buffer_free(data, length) }
        guard let data else { return (status, [:]) }
        return (status, (try? JSONSerialization.jsonObject(with: Data(bytes: data, count: Int(length)))) as? [String: Any] ?? [:])
    }

    func makeEditor(_ document: Data = Data(), options: String = "{}") -> UInt64 {
        var handle: UInt64 = 0
        let opts = Array(options.utf8)
        let result = document.withUnsafeBytes { raw in
            json { fw_editor_create(raw.bindMemory(to: UInt8.self).baseAddress, Int64(document.count), opts, Int64(opts.count), &handle, $0, $1) }
        }
        XCTAssertEqual(result.0, 0, "\(result.1)")
        return handle
    }

    @discardableResult
    func intent(_ handle: UInt64, _ text: String) -> (status: Int32, changes: EditorChanges, result: [String: Any]) {
        let bytes = Array(text.utf8)
        var changes: UInt32 = 0
        let (status, result) = json { fw_editor_intent(handle, bytes, Int64(bytes.count), &changes, $0, $1) }
        return (status, EditorChanges(rawValue: changes), result)
    }

    func state(_ handle: UInt64, _ parts: UInt32) -> [String: Any] {
        let (status, result) = json { fw_editor_state(handle, parts, $0, $1) }
        XCTAssertEqual(status, 0)
        return result
    }

    func sampleDocument() throws -> Data {
        try DocumentCodec.encode(ShowDocument(show: try SampleShow.make()))
    }
}

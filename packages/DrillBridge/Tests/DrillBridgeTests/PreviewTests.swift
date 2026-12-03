import XCTest
@testable import FieldworkCore

/// The W0 preview surface: binary frames and dragging through the bridge.
final class PreviewTests: XCTestCase {
    func testLayoutsMatchTheHeader() {
        XCTAssertEqual(MemoryLayout<FWXFrameHeader>.stride, 48)
        XCTAssertEqual(MemoryLayout<FWXFramePerformer>.stride, 12)
        XCTAssertEqual(MemoryLayout<FWXFrameHeader>.offset(of: \.revision), 16)
        XCTAssertEqual(MemoryLayout<FWXFrameHeader>.offset(of: \.dragDX), 40)
    }

    func testFrameReportsItsSizeThenFillsTheBuffer() throws {
        var handle: UInt64 = 0
        XCTAssertEqual(fwx_session_create_fixture(40, 6, &handle), 0)
        defer { fw_session_destroy(handle) }

        var needed: Int64 = 0
        XCTAssertEqual(fwx_scene_frame(handle, 0, nil, 0, &needed), FWPreview.bufferTooSmall)
        XCTAssertEqual(needed, 48 + 40 * 12)

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(needed), alignment: 8)
        defer { buffer.deallocate() }
        var written: Int64 = 0
        XCTAssertEqual(fwx_scene_frame(handle, 4, buffer, needed, &written), 0)
        let header = buffer.load(as: FWXFrameHeader.self)
        XCTAssertEqual(header.magic, FWPreview.frameMagic)
        XCTAssertEqual(header.performerCount, 40)
        XCTAssertEqual(header.setIndex, 0)
        XCTAssertEqual(header.progress, 0.5, accuracy: 1e-9)
        let first = (buffer + 48).load(as: FWXFramePerformer.self)
        XCTAssertEqual(first.flags & FWPreview.placed, FWPreview.placed)
        XCTAssertEqual(first.flags & FWPreview.moving, FWPreview.moving)
    }

    func testDragPreviewsThenCommitsOneUndoableTranslate() throws {
        var handle: UInt64 = 0
        XCTAssertEqual(fwx_session_create_fixture(10, 3, &handle), 0)
        defer { fw_session_destroy(handle) }
        var pulse = 0.0
        XCTAssertEqual(fwx_set_current(handle, 1, &pulse), 0)
        XCTAssertEqual(pulse, 8)

        let session = try XCTUnwrap(BridgeRegistry.shared.get(handle))
        let setID = session.session.show.sets[1].id
        let first = session.session.show.performers[0].id
        let start = try XCTUnwrap(session.session.show.formation(setID)[first].position)
        let step = session.session.show.field.stepSize

        var changes: UInt32 = 0
        XCTAssertEqual(fwx_canvas_pointer(handle, 0, start.x, start.y, 0, 0.5, &changes), 0)
        XCTAssertEqual(changes, FWPreview.changedSelection)
        // 2.4 steps snaps to 2 steps.
        XCTAssertEqual(fwx_canvas_pointer(handle, 1, start.x + 2.4 * step, start.y, 0, 0.5, &changes), 0)
        XCTAssertEqual(changes, FWPreview.changedPreview)
        XCTAssertEqual(session.preview.dragDelta.x, 2 * step, accuracy: 1e-9)
        let revision = session.session.revision
        XCTAssertEqual(session.session.show.formation(setID)[first].position?.x, start.x, "no commit while dragging")

        XCTAssertEqual(fwx_canvas_pointer(handle, 2, start.x + 2.4 * step, start.y, 0, 0.5, &changes), 0)
        XCTAssertEqual(changes, FWPreview.changedDocument | FWPreview.changedPreview)
        XCTAssertEqual(session.session.revision, revision + 1)
        XCTAssertEqual(try XCTUnwrap(session.session.show.formation(setID)[first].position).x, start.x + 2 * step, accuracy: 1e-9)

        _ = session.session.undo()
        XCTAssertEqual(try XCTUnwrap(session.session.show.formation(setID)[first].position).x, start.x, accuracy: 1e-9)
    }

    func testInfoListsSetsWithAudioTimes() throws {
        var handle: UInt64 = 0
        XCTAssertEqual(fwx_session_create_fixture(10, 3, &handle), 0)
        defer { fw_session_destroy(handle) }
        var data: UnsafeMutablePointer<UInt8>?
        var length: Int64 = 0
        XCTAssertEqual(fwx_session_info(handle, &data, &length), 0)
        defer { fw_buffer_free(data, length) }
        let info = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(bytes: data!, count: Int(length))) as? [String: Any])
        let sets = try XCTUnwrap(info["sets"] as? [[String: Any]])
        XCTAssertEqual(sets.count, 3)
        XCTAssertEqual(sets[1]["pulse"] as? Double, 8)
        XCTAssertEqual(try XCTUnwrap(sets[1]["seconds"] as? Double), 4, accuracy: 1e-9) // 8 counts at 120 BPM
        var located = 0.0
        XCTAssertEqual(fwx_locate(handle, 4, &located), 0)
        XCTAssertEqual(located, 8, accuracy: 1e-9)
    }
}

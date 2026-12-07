import XCTest
import DrillCore
import DrillDocument
import FieldworkEditor
import DrillMedia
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

    func testCanvasInputSelectsAndDragsThroughTheEditor() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        guard let bridge = EditorRegistry.shared.editor(editor) else { return XCTFail() }
        let performer = bridge.editor.show.performers[0]
        let start = try XCTUnwrap(bridge.editor.show.formation(bridge.editor.currentSetID)[performer.id].position)
        var changes: UInt32 = 0
        XCTAssertEqual(fw_canvas_resize(editor, 1200, 700, &changes), 0)
        XCTAssertEqual(changes & fwChangedView, fwChangedView, "The first size fits the field")
        // View points with +y down, as Qt delivers them.
        func viewPoint(_ p: Point2) -> (Double, Double) { let v = bridge.canvas.view(p); return (Double(v.x), 700 - Double(v.y)) }
        func send(_ kind: UInt32, _ p: Point2, modifiers: UInt32 = 0, key: UInt32 = 0) -> (UInt32, Int32) {
            let (x, y) = viewPoint(p)
            var event = FWCanvasEventRecord(kind: kind, modifiers: modifiers, x: x, y: y, dx: 0, dy: 0, clicks: 1, key: key)
            var changes: UInt32 = 0, handled: Int32 = 0
            XCTAssertEqual(fw_canvas_input(editor, &event, &changes, &handled), 0)
            return (changes, handled)
        }
        let origin = Point2(start.x, start.y)
        XCTAssertTrue(EditorChanges(rawValue: send(0, origin).0).contains(.selection))
        XCTAssertFalse(bridge.editor.focusesCanvas, "A click selects; it does not hide the panels (Hide Panels is focusesCanvas)")
        let step = bridge.editor.show.field.stepSize
        let target = origin + Point2(2 * step, 0)
        XCTAssertEqual(send(1, target, modifiers: 4).0 & fwChangedDrag, fwChangedDrag, "Dragging previews")
        XCTAssertTrue(EditorChanges(rawValue: send(2, target, modifiers: 4).0).contains(.document))
        let moved = try XCTUnwrap(bridge.editor.show.formation(bridge.editor.currentSetID)[performer.id].position)
        XCTAssertEqual(moved.x - start.x, 2 * step, accuracy: 1e-6)
        XCTAssertEqual(send(7, origin, key: 6).1, 0, "Return is left to the window")

        var view = [UInt8](repeating: 0, count: 40)
        XCTAssertEqual(view.withUnsafeMutableBytes { fw_canvas_view(editor, $0.baseAddress) }, 0)
        XCTAssertGreaterThan(view.withUnsafeBytes { $0.load(as: Double.self) }, 0, "Scale")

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

    func testOverlayDescribesTheBoxSelectionInViewPoints() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        var changes: UInt32 = 0, handled: Int32 = 0
        XCTAssertEqual(fw_canvas_resize(editor, 800, 600, &changes), 0)
        // A press far outside the field starts a selection box.
        var down = FWCanvasEventRecord(kind: 0, modifiers: 0, x: 4, y: 4, dx: 0, dy: 0, clicks: 1, key: 0)
        var drag = FWCanvasEventRecord(kind: 1, modifiers: 0, x: 40, y: 30, dx: 0, dy: 0, clicks: 1, key: 0)
        XCTAssertEqual(fw_canvas_input(editor, &down, &changes, &handled), 0)
        XCTAssertEqual(fw_canvas_input(editor, &drag, &changes, &handled), 0)
        XCTAssertEqual(changes & fwChangedOverlay, fwChangedOverlay)
        var size: Int64 = 0
        XCTAssertEqual(fw_canvas_overlay(editor, nil, 0, &size), FWPreview.bufferTooSmall)
        var buffer = [UInt8](repeating: 0, count: Int(size))
        XCTAssertEqual(buffer.withUnsafeMutableBytes { fw_canvas_overlay(editor, $0.baseAddress, size, &size) }, 0)
        let (magic, total, under, over) = buffer.withUnsafeBytes {
            ($0.load(as: UInt32.self), $0.load(fromByteOffset: 4, as: UInt32.self), $0.load(fromByteOffset: 8, as: UInt32.self), $0.load(fromByteOffset: 12, as: UInt32.self))
        }
        XCTAssertEqual(magic, FWPreview.overlayMagic)
        XCTAssertEqual(Int(total), buffer.count)
        XCTAssertGreaterThan(over, 0)
        // The box is the last item: a rect from the press to the pointer, +y down.
        let offset = 16 + Int(under + over - 1) * MemoryLayout<FWOverlayItem>.stride
        let box = buffer.withUnsafeBytes { $0.load(fromByteOffset: offset, as: FWOverlayItem.self) }
        XCTAssertEqual(MemoryLayout<FWOverlayItem>.stride, 48)
        XCTAssertEqual(box.kind, 3)
        XCTAssertEqual(box.x, 4, accuracy: 1e-3)
        XCTAssertEqual(box.y, 4, accuracy: 1e-3)
        XCTAssertEqual(box.w, 36, accuracy: 1e-3)
        XCTAssertEqual(box.h, 26, accuracy: 1e-3)
    }

    func testContextDescribesTheSelectionAndJumpsToWarnings() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        XCTAssertEqual(intent(editor, #"{"type":"selectSet","index":1}"#).status, 0)
        XCTAssertEqual(intent(editor, #"{"type":"select","performers":[0]}"#).status, 0)
        var context = state(editor, FWPart.context)["context"] as! [String: Any]
        let performer = try XCTUnwrap(context["performer"] as? [String: Any])
        XCTAssertNotNil(performer["sideToSide"])
        XCTAssertNotNil(context["path"])

        XCTAssertEqual(intent(editor, #"{"type":"select","performers":[0,1,2]}"#).status, 0)
        context = state(editor, FWPart.context)["context"] as! [String: Any]
        XCTAssertEqual((context["group"] as? [String: Any])?["count"] as? Int, 3)

        XCTAssertEqual(intent(editor, #"{"type":"clearSelection"}"#).status, 0)
        XCTAssertEqual(intent(editor, #"{"type":"addNote"}"#).status, 0)
        XCTAssertEqual(intent(editor, #"{"type":"editNote","text":"Horns face the box"}"#).status, 0)
        context = state(editor, FWPart.context)["context"] as! [String: Any]
        XCTAssertEqual((context["note"] as? [String: Any])?["text"] as? String, "Horns face the box")
        XCTAssertEqual(intent(editor, #"{"type":"deleteNote"}"#).status, 0)
        XCTAssertNil((state(editor, FWPart.context)["context"] as! [String: Any])["note"])

        if let issue = (context["issues"] as? [[String: Any]])?.first {
            XCTAssertEqual(intent(editor, #"{"type":"jumpToIssue","index":0}"#).status, 0)
            let inspector = state(editor, FWPart.inspector)["inspector"] as! [String: Any]
            XCTAssertEqual(inspector["currentSet"] as? Int, issue["set"] as? Int)
        }
        XCTAssertEqual(intent(editor, #"{"type":"reverseForm","form":99}"#).status, FWStatus.invalidArgument)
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

    func testHostClockDrivesPlaybackAndSegmentsRestart() throws {
        let editor = makeEditor(options: #"{"title":"Clock"}"#)
        defer { fw_editor_destroy(editor) }
        func transport() -> FWTransportRecord {
            var record = FWTransportRecord(serial: 0, originSeconds: 0, rate: 0, playing: 0, needsDecode: 0, audioGeneration: 0)
            XCTAssertEqual(fw_editor_transport(editor, &record), 0)
            return record
        }
        XCTAssertEqual(MemoryLayout<FWTransportRecord>.size, 40)
        intent(editor, #"{"type":"seek","seconds":2}"#)
        intent(editor, #"{"type":"play"}"#)
        let playing = transport()
        XCTAssertEqual(playing.playing, 1)
        XCTAssertEqual(playing.originSeconds, 2, accuracy: 1e-9)

        var seconds = 0.0, changes: UInt32 = 0
        XCTAssertEqual(fw_editor_clock(editor, playing.serial, 1.5), 0)
        XCTAssertEqual(fw_editor_tick(editor, &seconds, &changes), 0)
        XCTAssertEqual(seconds, 3.5, accuracy: 1e-9, "The host's report is the clock")
        XCTAssertEqual(fw_editor_clock(editor, playing.serial - 1, 9), 0)
        XCTAssertEqual(fw_editor_tick(editor, &seconds, &changes), 0)
        XCTAssertEqual(seconds, 3.5, accuracy: 1e-9, "Reports for an older segment are ignored")

        intent(editor, #"{"type":"rate","rate":0.5}"#)
        let slowed = transport()
        XCTAssertGreaterThan(slowed.serial, playing.serial, "A rate change while playing starts a segment")
        XCTAssertEqual(slowed.originSeconds, 3.5, accuracy: 1e-9)
        XCTAssertEqual(slowed.rate, 0.5)

        intent(editor, #"{"type":"pause"}"#)
        let paused = transport()
        XCTAssertEqual(paused.playing, 0)
        XCTAssertEqual(paused.originSeconds, 3.5, accuracy: 0.05)
    }

    func testAudioTheCoreCannotDecodeWaitsForTheHost() throws {
        let editor = makeEditor(options: #"{"title":"MP3"}"#)
        defer { fw_editor_destroy(editor) }
        // An MPEG-1 Layer III frame header is enough for the sniffer.
        var mp3 = Data([0xFF, 0xFB, 0x90, 0x64])
        mp3.append(Data(repeating: 0, count: 413))
        let name = Data("song.mp3".utf8)
        var changes: UInt32 = 0
        var out: UnsafeMutablePointer<UInt8>?, length: Int64 = 0
        let status = mp3.withUnsafeBytes { a in name.withUnsafeBytes { n in
            fw_editor_import_decoded_audio(editor, a.bindMemory(to: UInt8.self).baseAddress, Int64(mp3.count),
                                           n.bindMemory(to: UInt8.self).baseAddress, Int64(name.count), 44100, 441000, 2, &changes, &out, &length)
        } }
        if let out { fw_buffer_free(out, length) }
        XCTAssertEqual(status, 0)
        var record = FWTransportRecord(serial: 0, originSeconds: 0, rate: 0, playing: 0, needsDecode: 0, audioGeneration: 0)
        XCTAssertEqual(fw_editor_transport(editor, &record), 0)
        XCTAssertEqual(record.needsDecode, 1)

        var generation: Int64 = -1
        XCTAssertEqual(fw_editor_audio(editor, &generation, &out, &length), 0)
        XCTAssertEqual(length, Int64(mp3.count))
        if let out { fw_buffer_free(out, length) }
        XCTAssertEqual(generation, record.audioGeneration)

        let mono = [Float](repeating: 0.25, count: 44100)
        XCTAssertEqual(mono.withUnsafeBufferPointer { fw_editor_audio_decoded(editor, generation, $0.baseAddress, 44100, 44100, 2, &changes) }, 0)
        XCTAssertEqual(fw_editor_transport(editor, &record), 0)
        XCTAssertEqual(record.needsDecode, 0)
        let status2 = state(editor, FWPart.status)["status"] as! [String: Any]
        XCTAssertEqual(status2["audio"] as? String, "song.mp3 · 00:01.000 · 44100 Hz")
        var peaks = [Float](repeating: 0, count: 8), count: Int32 = 0
        XCTAssertEqual(fw_editor_waveform(editor, 4, &peaks, &count), 0)
        XCTAssertEqual(count, 4)
        XCTAssertEqual(peaks[1], 0.25, accuracy: 1e-6)
    }

    func testAudioPinsMoveAndRemoveByIndex() throws {
        let editor = makeEditor(options: #"{"title":"Pins"}"#)
        defer { fw_editor_destroy(editor) }
        let wav = WAVDecoder.encode16([Float](repeating: 0, count: 44100 * 4), sampleRate: 44100)
        let name = Data("click.wav".utf8)
        var changes: UInt32 = 0
        var out: UnsafeMutablePointer<UInt8>?, length: Int64 = 0
        _ = wav.withUnsafeBytes { a in name.withUnsafeBytes { n in
            fw_editor_import_audio(editor, a.bindMemory(to: UInt8.self).baseAddress, Int64(wav.count),
                                   n.bindMemory(to: UInt8.self).baseAddress, Int64(name.count), &changes, &out, &length)
        } }
        if let out { fw_buffer_free(out, length) }
        intent(editor, #"{"type":"seek","seconds":1}"#)
        XCTAssertEqual(intent(editor, #"{"type":"alignHere","measure":1,"beat":1}"#).status, 0)
        func pins() -> [[Any]] { (state(editor, FWPart.document)["document"] as! [String: Any])["anchors"] as! [[Any]] }
        XCTAssertEqual(pins().count, 1)
        XCTAssertEqual(intent(editor, #"{"type":"moveAnchor","anchor":0,"seconds":1.5}"#).status, 0)
        XCTAssertEqual(pins().first?.first as? Double ?? 0, 1.5, accuracy: 1e-3)
        XCTAssertEqual(intent(editor, #"{"type":"moveAnchor","anchor":3,"seconds":1}"#).status, FWStatus.invalidArgument)
        XCTAssertEqual(intent(editor, #"{"type":"removeAnchor","anchor":0}"#).status, 0)
        XCTAssertTrue(pins().isEmpty)
    }

    func testCoordinatePDFFollowsTheSelection() throws {
        let editor = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(editor) }
        func pdf(_ options: String) -> Data {
            var changes: UInt32 = 0
            var out: UnsafeMutablePointer<UInt8>?, length: Int64 = 0
            let status = Array(options.utf8).withUnsafeBufferPointer { fw_editor_coordinate_pdf(editor, $0.baseAddress, Int64($0.count), &changes, &out, &length) }
            defer { if let out { fw_buffer_free(out, length) } }
            XCTAssertEqual(status, 0)
            return out.map { Data(bytes: $0, count: Int(length)) } ?? Data()
        }
        let everyone = pdf(#"{"rounding":0.5,"includeSetCharts":false}"#)
        XCTAssertEqual(everyone.prefix(5), Data("%PDF-".utf8))
        intent(editor, #"{"type":"select","performers":[0]}"#)
        let one = pdf(#"{"rounding":0.5,"includeSetCharts":false}"#)
        XCTAssertLessThan(one.count, everyone.count, "Only the selected performer's sheet")
    }

    func testStretcherRendersAtHalfRate() throws {
        let frames = 48000
        let samples = (0..<frames).map { Float(sin(Double($0) * 2 * .pi * 440 / 48000)) }
        var handle: UInt64 = 0
        try samples.withUnsafeBufferPointer { pcm in
            XCTAssertEqual(fw_stretcher_create(pcm.baseAddress, Int64(frames), 1, 48000, &handle), 0)
            defer { fw_stretcher_destroy(handle) }
            XCTAssertEqual(fw_stretcher_reset(handle, 0, 0.5), 0)
            var out = [Float](repeating: 0, count: 4800)
            XCTAssertEqual(fw_stretcher_render(handle, &out, 4800), 0)
            let energy = out[2400...].reduce(0) { $0 + $1 * $1 } / 2400
            XCTAssertEqual(energy, 0.5, accuracy: 0.1, "A sine stays a sine at half rate")
            _ = try XCTUnwrap(out.last)
        }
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

    /// The New Show flow's request, as the Windows acceptance run sends it: every state part must
    /// keep encoding through the first edits, or the window stops refreshing.
    func testNewShowStateEncodesThroughTheFirstEdits() throws {
        let options = #"{"newShow":{"title":"Acceptance","field":"collegeFootball","sections":[{"name":"Trumpet","prefix":"T","count":12},{"name":"Mellophone","prefix":"M","count":8},{"name":"Baritone","prefix":"E","count":12}],"numerator":4,"denominator":4,"bpm":120,"measures":16,"countingMode":"measures","setCount":1,"countsPerSet":16}}"#
        let editor = makeEditor(options: options)
        defer { fw_editor_destroy(editor) }
        let all: UInt32 = 0xFFFF
        _ = state(editor, all)
        for text in [#"{"type":"tourDismiss"}"#, #"{"type":"placeUnplaced"}"#] {
            XCTAssertEqual(intent(editor, text).status, 0, text)
            _ = state(editor, all)
        }
        XCTAssertEqual((state(editor, 32)["tour"] as? [String: Any])?["active"] as? Bool, false)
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

/// Screen reader text: the canvas summary and performers, and announcements taken once.
final class AccessibilityExportTests: XCTestCase, EditorCalls {
    func testCanvasDescribesPerformersAndAnnouncementsAreTakenOnce() throws {
        let handle = makeEditor(try sampleDocument())
        defer { fw_editor_destroy(handle) }
        var changes: UInt32 = 0
        XCTAssertEqual(fw_canvas_resize(handle, 800, 500, &changes), 0)
        let canvas = json { fw_canvas_accessibility(handle, $0, $1) }.1
        XCTAssertTrue((canvas["summary"] as? String ?? "").contains("performers placed"), "\(canvas)")
        let performers = canvas["performers"] as? [[String: Any]] ?? []
        XCTAssertFalse(performers.isEmpty)
        XCTAssertFalse((performers.first?["name"] as? String ?? "").isEmpty)
        XCTAssertTrue((performers.first?["position"] as? String ?? "").contains(","), "side to side, front to back")

        let intent = Array(#"{"type":"report","message":"Nothing to paste."}"#.utf8)
        _ = json { fw_editor_intent(handle, intent, Int64(intent.count), &changes, $0, $1) }
        XCTAssertEqual(json { fw_editor_announcements(handle, $0, $1) }.1["announcements"] as? [String], ["Nothing to paste."])
        XCTAssertEqual(json { fw_editor_announcements(handle, $0, $1) }.1["announcements"] as? [String], [])
    }
}

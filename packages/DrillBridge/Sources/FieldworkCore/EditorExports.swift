import Foundation
import DrillTiming
import DrillCore
import DrillMedia
import DrillDocument
import FieldworkEditor

// ABI v2 editor surface (docs/WINDOWS_PLAN.md §5): one `EditorController` (the code the Mac app
// runs) behind an opaque handle. The frontend sends intents, applies the returned change masks and
// reads JSON state parts and binary frames. The GUI thread owns an editor; arrangement jobs are the
// only work that runs elsewhere, and nothing calls back into the frontend.

/// State parts for `fw_editor_state`, as in fieldwork_core.h.
enum FWPart {
    static let document: UInt32 = 1
    static let inspector: UInt32 = 2
    static let status: UInt32 = 4
    static let toolbar: UInt32 = 8
    static let alerts: UInt32 = 16
    static let tour: UInt32 = 32
    static let playback: UInt32 = 64
    static let preferences: UInt32 = 128
}

enum FWFrameTime: UInt32 {
    /// What the canvas shows: the current set while editing, the playhead while playing or between sets.
    case editor = 0, pulse = 1, seconds = 2
}

/// The transient drag preview bit, beside the `EditorChanges` bits.
let fwChangedDrag: UInt32 = 1 << 24

final class BridgeEditor: @unchecked Sendable {
    let lock = NSLock()
    let editor: EditorController
    let preferences: MemoryPreferences
    /// Frames, document info and waveform peaks, read from the editor's own session.
    let core: BridgeSession
    let extensionMembers: [String: Data]
    let extensions: [ManifestExtension]
    /// Jobs the editor started, waiting for the frontend to take and run them.
    var queuedJobs: [ArrangementJob] = []
    var drag: (start: Point2, delta: Point2, moved: Bool)?

    init(document: ShowDocument, preferences: [String: Any]) throws {
        self.preferences = MemoryPreferences(values: preferences)
        extensionMembers = document.extensionMembers
        extensions = document.extensions
        let session = try DocumentSession(show: document.show)
        editor = EditorController(session: session, assets: document.assets, readOnlyReason: document.readOnlyReason,
                                  preferences: self.preferences, transport: ClockTransport())
        core = BridgeSession(sharing: session, assets: document.assets)
        editor.jobRunner = { [unowned self] job in queuedJobs.append(job) }
        editor.audioLoader = { [unowned self] asset, data, generation in loadAudio(asset, data: data, generation: generation) }
        editor.loadAudioForCurrentMovement()
        _ = editor.takeChanges()
    }

    /// Decodes WAV here; MP3 waits for the Windows Media Foundation adapter.
    private func loadAudio(_ asset: MediaAssetInfo, data: Data, generation: Int) {
        let result = Result { () throws -> (peaks: WaveformPeaks, duration: Double, sampleRate: Double) in
            guard AudioSniffer.detect(data) == .wav else { throw DrillError("This build plays WAV audio only.") }
            let pcm = try WAVDecoder.decode(data)
            let peaks = WaveformPeaks(audio: pcm)
            core.peaksCache = (asset.id, peaks)
            return (peaks, pcm.duration, pcm.sampleRate)
        }
        editor.audioLoaded(result, generation: generation)
    }

    func syncCore() {
        core.assets = editor.assets
        core.circlesOnly = editor.circlesOnly
        core.preview.selection = editor.selection
        core.preview.dragging = drag?.moved ?? false
        core.preview.dragDelta = drag?.moved == true ? drag!.delta : Point2(0, 0)
    }

    func setIndex(_ id: SetID) -> Int { editor.setsInMovement.firstIndex { $0.id == id } ?? 0 }

    func setID(_ index: Int?) throws -> SetID {
        let sets = editor.setsInMovement
        guard let index, sets.indices.contains(index) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "No set at that index.") }
        return sets[index].id
    }

    func performerIDs(_ value: Any?) throws -> [PerformerID] {
        guard let indices = value as? [Int] else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "Expected performer indices.") }
        let performers = editor.show.performers
        return try indices.map { i in
            guard performers.indices.contains(i) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "No performer \(i).") }
            return performers[i].id
        }
    }

    func sectionID(_ value: Any?) throws -> SectionID {
        let sections = editor.show.sections
        guard let i = value as? Int, sections.indices.contains(i) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "No such section.") }
        return sections[i].id
    }

    /// Pulse the canvas shows now.
    func editorPulse() throws -> Double {
        let evaluator = try core.evaluator()
        if editor.isPlaying || editor.isBetweenSets { return evaluator.map.locate(audioTime: editor.playheadSeconds).pulse }
        let i = evaluator.sets.firstIndex { $0.id == editor.currentSetID } ?? 0
        return evaluator.pulses[i]
    }
}

/// Process-wide registry of editors and the jobs taken from them.
final class EditorRegistry: @unchecked Sendable {
    static let shared = EditorRegistry()
    private let lock = NSLock()
    private var editors: [UInt64: BridgeEditor] = [:]
    private var jobs: [UInt64: ArrangementJob] = [:]
    private var next: UInt64 = 1

    func insert(_ editor: BridgeEditor) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        defer { next += 1 }
        editors[next] = editor
        return next
    }
    func editor(_ handle: UInt64) -> BridgeEditor? { lock.lock(); defer { lock.unlock() }; return editors[handle] }
    func removeEditor(_ handle: UInt64) { lock.lock(); defer { lock.unlock() }; editors[handle] = nil }

    func insert(_ job: ArrangementJob) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        defer { next += 1 }
        jobs[next] = job
        return next
    }
    func job(_ handle: UInt64) -> ArrangementJob? { lock.lock(); defer { lock.unlock() }; return jobs[handle] }
    func removeJob(_ handle: UInt64) { lock.lock(); defer { lock.unlock() }; jobs[handle] = nil }
}

/// Runs `body` on a locked editor, reports its changes and turns thrown errors into statuses.
func withEditor(_ handle: UInt64, _ outChanges: UnsafeMutablePointer<UInt32>?,
                _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?,
                _ body: (BridgeEditor) throws -> [String: Any]) -> Int32 {
    outChanges?.pointee = 0
    guard let bridge = EditorRegistry.shared.editor(handle) else {
        return failure(FWStatus.invalidHandle, "Unknown editor handle.", outData, outLength)
    }
    bridge.lock.lock()
    defer { bridge.lock.unlock() }
    do {
        var result = try body(bridge)
        outChanges?.pointee |= UInt32(truncatingIfNeeded: bridge.editor.takeChanges().rawValue)
        result["ok"] = true
        emitJSON(result, outData, outLength)
        return FWStatus.ok
    } catch {
        outChanges?.pointee |= UInt32(truncatingIfNeeded: bridge.editor.takeChanges().rawValue)
        if let error = error as? BridgeFailure { return failure(error.status, error.message, outData, outLength) }
        if let error = error as? DrillError { return failure(FWStatus.commandFailed, error.message, outData, outLength) }
        return failure(FWStatus.commandFailed, "\(error)", outData, outLength)
    }
}

// MARK: Lifecycle

@c(fw_editor_create)
public func fw_editor_create(_ document: UnsafePointer<UInt8>?, _ length: Int64, _ options: UnsafePointer<UInt8>?, _ optionsLength: Int64,
                             _ outHandle: UnsafeMutablePointer<UInt64>?,
                             _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let outHandle, let data = bytes(document, length), let optionBytes = bytes(options, optionsLength) else {
        return failure(FWStatus.invalidArgument, "Missing arguments.", outData, outLength)
    }
    outHandle.pointee = 0
    let settings = (optionBytes.isEmpty ? nil : try? JSONSerialization.jsonObject(with: optionBytes)) as? [String: Any] ?? [:]
    let showDocument: ShowDocument
    do {
        if data.isEmpty {
            let title = settings["title"] as? String ?? ""
            showDocument = ShowDocument(show: try Show.makeNew(title: title.isEmpty ? "Untitled Show" : title))
        } else {
            showDocument = try DocumentCodec.decode(data)
        }
    } catch {
        return failure(FWStatus.decodeFailed, (error as? DrillError)?.message ?? "\(error)", outData, outLength)
    }
    do {
        let editor = try BridgeEditor(document: showDocument, preferences: settings["preferences"] as? [String: Any] ?? [:])
        outHandle.pointee = EditorRegistry.shared.insert(editor)
        emitJSON(["ok": true, "readOnly": showDocument.readOnlyReason ?? NSNull()], outData, outLength)
        return FWStatus.ok
    } catch {
        return failure(FWStatus.internalError, "\(error)", outData, outLength)
    }
}

@c(fw_editor_destroy)
public func fw_editor_destroy(_ handle: UInt64) {
    guard let bridge = EditorRegistry.shared.editor(handle) else { return }
    bridge.lock.lock()
    bridge.editor.cancelArrangement()
    bridge.queuedJobs.forEach { $0.cancel() }
    bridge.queuedJobs = []
    bridge.lock.unlock()
    EditorRegistry.shared.removeEditor(handle)
}

// MARK: Intents and state

@c(fw_editor_intent)
public func fw_editor_intent(_ handle: UInt64, _ json: UnsafePointer<UInt8>?, _ length: Int64, _ outChanges: UnsafeMutablePointer<UInt32>?,
                             _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let data = bytes(json, length), let intent = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let type = intent["type"] as? String else {
        outChanges?.pointee = 0
        return failure(FWStatus.invalidArgument, "Malformed intent JSON.", outData, outLength)
    }
    return withEditor(handle, outChanges, outData, outLength) { try $0.apply(type, intent) }
}

@c(fw_editor_state)
public func fw_editor_state(_ handle: UInt64, _ parts: UInt32, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                            _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    withEditor(handle, nil, outData, outLength) { try $0.state(parts) }
}

/// Samples the playback clock once per displayed frame while playing.
@c(fw_editor_tick)
public func fw_editor_tick(_ handle: UInt64, _ outSeconds: UnsafeMutablePointer<Double>?, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.editor.tick()
    outSeconds?.pointee = bridge.editor.playheadSeconds
    outChanges?.pointee = UInt32(truncatingIfNeeded: bridge.editor.takeChanges().rawValue)
    return FWStatus.ok
}

/// Encodes the show for saving and, when `mark_saved` is non-zero, marks the session clean.
@c(fw_editor_encode)
public func fw_editor_encode(_ handle: UInt64, _ markSaved: Int32, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                             _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let bridge = EditorRegistry.shared.editor(handle) else { return failure(FWStatus.invalidHandle, "Unknown editor handle.", outData, outLength) }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    do {
        let document = ShowDocument(show: bridge.editor.show, assets: bridge.editor.assets,
                                    extensionMembers: bridge.extensionMembers, extensions: bridge.extensions)
        emit(try DocumentCodec.encode(document), outData, outLength)
        if markSaved != 0 { bridge.editor.session.markSaved() }
        return FWStatus.ok
    } catch {
        return failure(FWStatus.internalError, "\(error)", outData, outLength)
    }
}

/// Embeds audio bytes in the current movement (WAV in this build).
@c(fw_editor_import_audio)
public func fw_editor_import_audio(_ handle: UInt64, _ audio: UnsafePointer<UInt8>?, _ length: Int64, _ name: UnsafePointer<UInt8>?, _ nameLength: Int64,
                                   _ outChanges: UnsafeMutablePointer<UInt32>?,
                                   _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let data = bytes(audio, length), !data.isEmpty, let nameData = bytes(name, nameLength),
          let filename = String(data: nameData, encoding: .utf8) else {
        outChanges?.pointee = 0
        return failure(FWStatus.invalidArgument, "Missing audio bytes or name.", outData, outLength)
    }
    return withEditor(handle, outChanges, outData, outLength) { bridge in
        let revision = bridge.editor.revision
        bridge.editor.importAudio(data, originalFilename: filename)
        return ["imported": bridge.editor.revision != revision]
    }
}

/// Min/max waveform pairs of the current movement's audio; `out_count` receives the pairs written.
@c(fw_editor_waveform)
public func fw_editor_waveform(_ handle: UInt64, _ buckets: Int32, _ out: UnsafeMutablePointer<Float>?, _ outCount: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard buckets > 0, let out, let outCount else { return FWStatus.invalidArgument }
    outCount.pointee = 0
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.syncCore()
    guard let values = try? bridge.core.waveform(buckets: Int(buckets)) else { return FWStatus.decodeFailed }
    let pairs = min(values.count / 2, Int(buckets))
    if pairs > 0 { values.withUnsafeBufferPointer { out.update(from: $0.baseAddress!, count: pairs * 2) } }
    outCount.pointee = Int32(pairs)
    return FWStatus.ok
}

// MARK: Canvas

/// Writes the evaluated scene into a caller-owned buffer (`fw_frame_header` + rows). `time_mode` picks
/// the editor's own time, a count position or an audio time. FW_ERR_BUFFER_TOO_SMALL reports the size.
@c(fw_canvas_frame)
public func fw_canvas_frame(_ handle: UInt64, _ timeMode: UInt32, _ time: Double, _ buffer: UnsafeMutableRawPointer?, _ capacity: Int64,
                            _ outSize: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let mode = FWFrameTime(rawValue: timeMode), capacity >= 0, mode == .editor || time.isFinite else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    do {
        bridge.syncCore()
        let pulse: Double
        switch mode {
        case .editor: pulse = try bridge.editorPulse()
        case .pulse: pulse = time
        case .seconds: pulse = try bridge.core.evaluator().map.locate(audioTime: time).pulse
        }
        let needed = try bridge.core.writeFrame(pulse: pulse, into: buffer, capacity: Int(capacity))
        outSize?.pointee = Int64(needed)
        return needed > Int(capacity) || buffer == nil ? FWPreview.bufferTooSmall : FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

/// Pointer at world coordinates (meters) on the current set: click selection and dragging the selection.
@c(fw_canvas_pointer)
public func fw_canvas_pointer(_ handle: UInt64, _ phase: UInt32, _ x: Double, _ y: Double, _ modifiers: UInt32, _ pickRadius: Double,
                              _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard let phase = FWPreview.Phase(rawValue: phase), x.isFinite, y.isFinite, pickRadius >= 0 else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let extra = bridge.pointer(phase, at: Point2(x, y), modifiers: modifiers, pickRadius: pickRadius)
    outChanges?.pointee = extra | UInt32(truncatingIfNeeded: bridge.editor.takeChanges().rawValue)
    return FWStatus.ok
}

extension BridgeEditor {
    func pointer(_ phase: FWPreview.Phase, at point: Point2, modifiers: UInt32, pickRadius: Double) -> UInt32 {
        switch phase {
        case .down:
            drag = nil
            let formation = editor.show.formation(editor.currentSetID)
            var hit: PerformerID?
            var best = pickRadius
            for performer in editor.show.performers {
                guard let position = formation[performer.id].position else { continue }
                let d = (Point2(position.x, position.y) - point).length
                if d <= best { best = d; hit = performer.id }
            }
            let additive = modifiers & FWPreview.extendSelection != 0
            if let hit {
                if additive || !editor.selection.contains(hit) { editor.canvasSelect([hit], additive: additive) }
                if editor.selection.contains(hit), editor.isEditable { drag = (point, Point2(0, 0), false) }
            } else if !additive {
                editor.canvasClearSelection()
            }
            editor.focusesCanvas = true
            return 0
        case .move:
            guard var current = drag else { return 0 }
            var delta = point - current.start
            switch editor.axisLock {
            case .horizontal: delta = Point2(delta.x, 0)
            case .vertical: delta = Point2(0, delta.y)
            case .none: break
            }
            if editor.snapEnabled, modifiers & FWPreview.bypassSnap == 0 {
                let step = editor.show.field.stepSize * max(editor.snapSteps, 1e-6)
                delta = Point2((delta.x / step).rounded() * step, (delta.y / step).rounded() * step)
            }
            guard delta != current.delta || !current.moved else { return 0 }
            current.delta = delta
            current.moved = true
            drag = current
            return fwChangedDrag
        case .up:
            guard let finished = drag else { return 0 }
            drag = nil
            guard finished.moved else { return 0 }
            let ids = editor.show.performers.map(\.id).filter(editor.selection.contains)
            editor.commitMove(ids, by: finished.delta)
            return fwChangedDrag
        case .cancel:
            let moved = drag?.moved ?? false
            drag = nil
            return moved ? fwChangedDrag : 0
        }
    }
}

// MARK: Arrangement jobs

/// Takes the next job the editor started (0 when none). Run it with fw_job_run on a worker thread,
/// then hand it back with fw_job_commit on the editor's thread.
@c(fw_job_take)
public func fw_job_take(_ handle: UInt64, _ outJob: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let outJob else { return FWStatus.invalidArgument }
    outJob.pointee = 0
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    guard !bridge.queuedJobs.isEmpty else { return FWStatus.ok }
    outJob.pointee = EditorRegistry.shared.insert(bridge.queuedJobs.removeFirst())
    return FWStatus.ok
}

/// Runs the job's calculation; blocks. Any thread, without the editor.
@c(fw_job_run)
public func fw_job_run(_ job: UInt64) -> Int32 {
    guard let job = EditorRegistry.shared.job(job) else { return FWStatus.invalidHandle }
    job.run()
    return FWStatus.ok
}

/// Asks a running job to stop; its result is then never committed. Any thread.
@c(fw_job_cancel)
public func fw_job_cancel(_ job: UInt64) -> Int32 {
    guard let job = EditorRegistry.shared.job(job) else { return FWStatus.invalidHandle }
    job.cancel()
    return FWStatus.ok
}

/// Applies a finished job's result if the editor has not moved on since it started. Editor's thread.
@c(fw_job_commit)
public func fw_job_commit(_ handle: UInt64, _ jobHandle: UInt64, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard let job = EditorRegistry.shared.job(jobHandle) else { return FWStatus.invalidHandle }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    guard job.isFinished else { return FWStatus.invalidArgument }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.editor.finish(job)
    outChanges?.pointee = UInt32(truncatingIfNeeded: bridge.editor.takeChanges().rawValue)
    return FWStatus.ok
}

@c(fw_job_destroy)
public func fw_job_destroy(_ job: UInt64) {
    EditorRegistry.shared.removeJob(job)
}

// MARK: Preview

/// An editor on the profiling show (SampleShow.makeLarge), for benchmarks. Unstable.
@c(fwx_editor_create_fixture)
public func fwx_editor_create_fixture(_ performers: Int32, _ sets: Int32, _ outHandle: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let outHandle, performers > 0, sets > 1 else { return FWStatus.invalidArgument }
    do {
        let show = try SampleShow.makeLarge(performers: Int(performers), sets: Int(sets))
        outHandle.pointee = EditorRegistry.shared.insert(try BridgeEditor(document: ShowDocument(show: show), preferences: [:]))
        return FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

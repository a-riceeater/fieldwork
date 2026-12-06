import Foundation
import DrillConvert

// Import Drill (.3du) for frontends without Swift UI code: the shared `DrillImporter` runs the
// bundled converter, and the report it returns is described as JSON for the frontend's report
// sheet. Create and read progress on the GUI thread; run (and realign) on a worker.

/// One import: the source, the dialog's choices and, once run, its result.
final class BridgeImport: @unchecked Sendable {
    let source: URL
    let choices: DrillImportChoices
    private let lock = NSLock()
    private var step = ""
    private var task: Task<Void, Never>?
    private var cancelled = false
    private var outcome: Result<(show: URL, report: ImportReport), Error>?
    var result: Result<(show: URL, report: ImportReport), Error>? {
        get { lock.withLock { outcome } }
    }

    init(source: URL, choices: DrillImportChoices) {
        self.source = source
        self.choices = choices
    }

    var progress: (step: String, done: Bool) {
        lock.lock(); defer { lock.unlock() }
        return (step, outcome != nil)
    }

    /// Blocks until the conversion ends.
    func run() {
        let finished = DispatchSemaphore(value: 0)
        lock.lock()
        if cancelled {
            outcome = .failure(ConverterError.cancelled)
            lock.unlock()
            return
        }
        task = Task { [self] in
            let outcome: Result<(show: URL, report: ImportReport), Error>
            do {
                outcome = .success(try await DrillImporter.convert(source, choices: choices) { [self] text in
                    lock.withLock { step = text }
                })
            } catch {
                outcome = .failure(error)
            }
            lock.withLock { self.outcome = outcome }
            finished.signal()
        }
        lock.unlock()
        finished.wait()
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        task?.cancel()
    }

    /// Rewrites the count track (and click check) with count 0 at `offset`; blocks.
    func realign(offset: Double) throws {
        guard case .success(let done)? = result, let realignment = done.report.realignment else {
            throw DrillImportFailure("There is no count track to align again.")
        }
        let finished = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        Task {
            do { try await realignment.apply(offset: offset) } catch { failure = error }
            finished.signal()
        }
        finished.wait()
        if let failure { throw failure }
    }
}

final class ImportRegistry: @unchecked Sendable {
    static let shared = ImportRegistry()
    private let lock = NSLock()
    private var imports: [UInt64: BridgeImport] = [:]
    private var next: UInt64 = 1
    func insert(_ item: BridgeImport) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        defer { next += 1 }
        imports[next] = item
        return next
    }
    func get(_ handle: UInt64) -> BridgeImport? { lock.lock(); defer { lock.unlock() }; return imports[handle] }
    func remove(_ handle: UInt64) { lock.lock(); defer { lock.unlock() }; imports[handle] = nil }
}

/// The dialog's JSON choices: paths are native file paths, numbers stay text as typed.
func importChoices(_ json: [String: Any]) -> DrillImportChoices {
    func url(_ key: String) -> URL? { (json[key] as? String).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } }
    var c = DrillImportChoices()
    c.showDestination = url("showDestination")
    c.allowApproximations = json["allowApproximations"] as? Bool ?? false
    c.pageMap = url("pageMap")
    c.flipX = json["flipX"] as? Bool ?? false
    c.flipY = json["flipY"] as? Bool ?? false
    c.stepsPerUnit = json["stepsPerUnit"] as? String ?? ""
    c.exportMusicXML = json["exportMusicXML"] as? Bool ?? false
    c.musicXMLDestination = url("musicXMLDestination")
    c.audio = url("audio")
    c.audioOffset = json["audioOffset"] as? String ?? ""
    c.followAudio = json["followAudio"] as? Bool ?? false
    c.clickCheck = json["clickCheck"] as? Bool ?? false
    c.clickCheckDestination = url("clickCheckDestination")
    return c
}

func describe(_ note: ImportNote) -> [String: Any] {
    var out: [String: Any] = ["kind": ["changed", "check", "info"][note.kind.rawValue], "code": note.code, "title": note.title,
                              "detail": note.detail, "icon": note.systemImage, "technical": note.technical]
    if let offset = note.suggestedOffset { out["suggestedOffset"] = offset }
    if let text = note.suggestedOffsetText { out["suggestedOffsetText"] = text }
    return out
}

func describe(_ report: ImportReport, show: URL) -> [String: Any] {
    var out: [String: Any] = [
        "show": show.path, "sourceName": report.sourceName,
        "savedFiles": report.savedFiles.map { ["role": $0.role, "name": $0.name] },
        "needsAttention": report.needsAttention.map(describe), "forYourInformation": report.forYourInformation.map(describe),
        "technicalText": report.technicalText, "canRealign": report.realignment != nil,
        "realignsClickCheck": report.realignment?.clickCheck != nil,
    ]
    if let recording = report.recording { out["recording"] = recording.path }
    if let offset = report.recordingOffset { out["recordingOffset"] = offset }
    if let hits = report.alignmentHits { out["matchQuality"] = DrillImporter.matchQuality(hits) }
    return out
}

private func json(_ data: UnsafePointer<UInt8>?, _ length: Int64) -> [String: Any]? {
    guard let bytes = bytes(data, length) else { return nil }
    if bytes.isEmpty { return [:] }
    return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
}

/// What Convert still needs, for the dialog: {"missing": "Choose where to save the show."} or {}.
@c(fw_import_check)
public func fw_import_check(_ choices: UnsafePointer<UInt8>?, _ length: Int64,
                            _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let object = json(choices, length) else { return failure(FWStatus.invalidArgument, "Choices are not JSON.", outData, outLength) }
    var out: [String: Any] = ["ok": true]
    if let missing = importChoices(object).missing { out["missing"] = missing }
    emitJSON(out, outData, outLength)
    return FWStatus.ok
}

@c(fw_import_create)
public func fw_import_create(_ source: UnsafePointer<UInt8>?, _ sourceLength: Int64, _ choices: UnsafePointer<UInt8>?, _ choicesLength: Int64,
                             _ outImport: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let outImport, let pathData = bytes(source, sourceLength), let path = String(data: pathData, encoding: .utf8), !path.isEmpty,
          let object = json(choices, choicesLength) else { return FWStatus.invalidArgument }
    outImport.pointee = ImportRegistry.shared.insert(BridgeImport(source: URL(fileURLWithPath: path), choices: importChoices(object)))
    return FWStatus.ok
}

/// Runs the conversion; blocks until it ends. Call from a worker thread.
@c(fw_import_run)
public func fw_import_run(_ handle: UInt64) -> Int32 {
    guard let item = ImportRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    item.run()
    return FWStatus.ok
}

/// {"step":"Converting the drill…","done":false}
@c(fw_import_progress)
public func fw_import_progress(_ handle: UInt64, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                               _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let item = ImportRegistry.shared.get(handle) else { return failure(FWStatus.invalidHandle, "Unknown import.", outData, outLength) }
    let p = item.progress
    emitJSON(["ok": true, "step": p.step, "done": p.done], outData, outLength)
    return FWStatus.ok
}

@c(fw_import_cancel)
public func fw_import_cancel(_ handle: UInt64) -> Int32 {
    guard let item = ImportRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    item.cancel()
    return FWStatus.ok
}

/// After run: {"ok":true,"report":{...}}, {"ok":true,"cancelled":true}, or a failure whose error
/// explains why in plain language and names the converter build.
@c(fw_import_finish)
public func fw_import_finish(_ handle: UInt64, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                             _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let item = ImportRegistry.shared.get(handle), let result = item.result else {
        return failure(FWStatus.invalidHandle, "The import has not run.", outData, outLength)
    }
    switch result {
    case .success(let done):
        emitJSON(["ok": true, "report": describe(done.report, show: done.show)], outData, outLength)
        return FWStatus.ok
    case .failure(ConverterError.cancelled):
        emitJSON(["ok": true, "cancelled": true], outData, outLength)
        return FWStatus.ok
    case .failure(let error):
        return failure(FWStatus.commandFailed, DrillImporter.explain(error), outData, outLength)
    }
}

/// Rewrites the count track and click check with count 0 at `offset` seconds; blocks. Call from a worker.
@c(fw_import_realign)
public func fw_import_realign(_ handle: UInt64, _ offset: Double, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                              _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let item = ImportRegistry.shared.get(handle) else { return failure(FWStatus.invalidHandle, "Unknown import.", outData, outLength) }
    do {
        try item.realign(offset: offset)
        emitJSON(["ok": true], outData, outLength)
        return FWStatus.ok
    } catch {
        return failure(FWStatus.commandFailed, DrillImporter.explain(error), outData, outLength)
    }
}

@c(fw_import_destroy)
public func fw_import_destroy(_ handle: UInt64) {
    ImportRegistry.shared.get(handle)?.cancel()
    ImportRegistry.shared.remove(handle)
}

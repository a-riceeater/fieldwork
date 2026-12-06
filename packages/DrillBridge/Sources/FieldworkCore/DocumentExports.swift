import Foundation
import DrillCore
import DrillDocument
import FieldworkEditor

// Documents over ABI v2: opening large shows on a worker with progress, and crash recovery from
// the journals editors write. The frontend owns file access, dialogs and the recovery root; the
// core owns the format, the journal and what a recovered show contains.

/// Steps of opening a show, as the progress window lists them (the Mac's `OpenStep`).
enum FWOpenStage: Int32 {
    case reading = 0, verifying = 1, loadingDrill = 2, recovery = 3, preparing = 4
}

/// Where a journal came from, beside the journal (the Mac's `RecoveryStore`).
enum RecoveryStore {
    static func writeOrigin(file: String, title: String, in directory: URL) {
        let info: [String: String] = ["title": title, "file": file, "written": ISO8601DateFormatter().string(from: Date())]
        if let data = try? JSONSerialization.data(withJSONObject: info) {
            try? data.write(to: directory.appendingPathComponent("origin.json"), options: .atomic)
        }
    }

    static func origin(in directory: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("origin.json")),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return [:] }
        return object
    }
}

/// One show being opened: run on a worker, polled for progress, finished on the GUI thread.
final class OpenJob: @unchecked Sendable {
    private let lock = NSLock()
    private let data: Data
    private let options: [String: Any]
    private var stage = FWOpenStage.verifying
    private var fraction = 0.0
    private var result: Result<(BridgeEditor, String?), BridgeFailure>?

    init(data: Data, options: [String: Any]) {
        self.data = data
        self.options = options
    }

    func run() {
        let outcome: Result<(BridgeEditor, String?), BridgeFailure>
        do {
            outcome = .success(try makeBridgeEditor(data, options) { [self] stage, fraction in report(stage, fraction) })
        } catch let error as BridgeFailure {
            outcome = .failure(error)
        } catch {
            outcome = .failure(BridgeFailure(status: FWStatus.internalError, message: "\(error)"))
        }
        lock.lock(); result = outcome; lock.unlock()
    }

    private func report(_ stage: FWOpenStage, _ fraction: Double) {
        lock.lock(); defer { lock.unlock() }
        self.stage = stage
        self.fraction = min(max(fraction, 0), 1)
    }

    var progress: (FWOpenStage, Double, Bool) {
        lock.lock(); defer { lock.unlock() }
        return (stage, fraction, result != nil)
    }

    var outcome: Result<(BridgeEditor, String?), BridgeFailure>? {
        lock.lock(); defer { lock.unlock() }
        return result
    }
}

final class OpenRegistry: @unchecked Sendable {
    static let shared = OpenRegistry()
    private let lock = NSLock()
    private var jobs: [UInt64: OpenJob] = [:]
    private var next: UInt64 = 1
    func insert(_ job: OpenJob) -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        defer { next += 1 }
        jobs[next] = job
        return next
    }
    func get(_ handle: UInt64) -> OpenJob? { lock.lock(); defer { lock.unlock() }; return jobs[handle] }
    func remove(_ handle: UInt64) { lock.lock(); defer { lock.unlock() }; jobs[handle] = nil }
}

private func utf8String(_ pointer: UnsafePointer<UInt8>?, _ length: Int64) -> String? {
    bytes(pointer, length).flatMap { String(data: $0, encoding: .utf8) }
}

private func jsonOptions(_ pointer: UnsafePointer<UInt8>?, _ length: Int64) -> [String: Any]? {
    guard let data = bytes(pointer, length) else { return nil }
    if data.isEmpty { return [:] }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

// MARK: Opening

/// Copies the document bytes (or, empty, a new-show request in `options`) into an open job.
@c(fw_open_create)
public func fw_open_create(_ document: UnsafePointer<UInt8>?, _ length: Int64, _ options: UnsafePointer<UInt8>?, _ optionsLength: Int64,
                           _ outOpen: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let outOpen, let data = bytes(document, length), let settings = jsonOptions(options, optionsLength) else { return FWStatus.invalidArgument }
    outOpen.pointee = OpenRegistry.shared.insert(OpenJob(data: data, options: settings))
    return FWStatus.ok
}

/// Decodes, starts crash recovery and builds the editor; blocks. Any thread, once.
@c(fw_open_run)
public func fw_open_run(_ open: UInt64) -> Int32 {
    guard let job = OpenRegistry.shared.get(open) else { return FWStatus.invalidHandle }
    job.run()
    return FWStatus.ok
}

/// The current FW_OPEN_STAGE_* and the fraction through it; `out_done` is 1 once run has returned.
@c(fw_open_progress)
public func fw_open_progress(_ open: UInt64, _ outStage: UnsafeMutablePointer<Int32>?, _ outFraction: UnsafeMutablePointer<Double>?,
                             _ outDone: UnsafeMutablePointer<Int32>?) -> Int32 {
    guard let job = OpenRegistry.shared.get(open) else { return FWStatus.invalidHandle }
    let (stage, fraction, done) = job.progress
    outStage?.pointee = stage.rawValue
    outFraction?.pointee = fraction
    outDone?.pointee = done ? 1 : 0
    return FWStatus.ok
}

/// Hands over the opened editor (the GUI thread owns it from here) or the failure.
@c(fw_open_finish)
public func fw_open_finish(_ open: UInt64, _ outEditor: UnsafeMutablePointer<UInt64>?,
                           _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let outEditor else { return failure(FWStatus.invalidArgument, "Missing editor output.", outData, outLength) }
    outEditor.pointee = 0
    guard let job = OpenRegistry.shared.get(open) else { return failure(FWStatus.invalidHandle, "Unknown open handle.", outData, outLength) }
    switch job.outcome {
    case nil:
        return failure(FWStatus.invalidArgument, "The show is still opening.", outData, outLength)
    case .failure(let error)?:
        return failure(error.status, error.message, outData, outLength)
    case .success(let (editor, readOnly))?:
        OpenRegistry.shared.remove(open)
        outEditor.pointee = EditorRegistry.shared.insert(editor)
        emitJSON(["ok": true, "readOnly": readOnly ?? NSNull()], outData, outLength)
        return FWStatus.ok
    }
}

/// Releases an open job; an editor it built but nobody finished is closed with it.
@c(fw_open_destroy)
public func fw_open_destroy(_ open: UInt64) {
    if case .success(let (editor, _))? = OpenRegistry.shared.get(open)?.outcome { editor.discardJournal() }
    OpenRegistry.shared.remove(open)
}

// MARK: Crash recovery

/// Describes a journal left by a session that did not close cleanly:
/// {"empty":true} when it holds no changes, otherwise {"title","file","changes","partial"}.
@c(fw_recovery_inspect)
public func fw_recovery_inspect(_ directory: UnsafePointer<UInt8>?, _ length: Int64,
                                _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let path = utf8String(directory, length), !path.isEmpty else { return failure(FWStatus.invalidArgument, "Missing directory.", outData, outLength) }
    let url = URL(fileURLWithPath: path, isDirectory: true)
    do {
        guard let recovery = try RecoveryJournal.recover(from: url), !recovery.events.isEmpty else {
            emitJSON(["ok": true, "empty": true], outData, outLength)
            return FWStatus.ok
        }
        let origin = RecoveryStore.origin(in: url)
        emitJSON(["ok": true, "empty": false, "title": origin["title"] ?? recovery.base.show.title, "file": origin["file"] ?? "",
                  "changes": recovery.events.count, "partial": recovery.ignoredPartialLine], outData, outLength)
        return FWStatus.ok
    } catch {
        return failure(FWStatus.decodeFailed, "\(error)", outData, outLength)
    }
}

/// Opens the recovered show as an unsaved editor. `options` as for fw_editor_create; its
/// "recoveryDirectory" should be a new journal directory. The old one is the frontend's to delete.
@c(fw_recovery_restore)
public func fw_recovery_restore(_ directory: UnsafePointer<UInt8>?, _ length: Int64, _ options: UnsafePointer<UInt8>?, _ optionsLength: Int64,
                                _ outEditor: UnsafeMutablePointer<UInt64>?,
                                _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let outEditor, let path = utf8String(directory, length), let settings = jsonOptions(options, optionsLength) else {
        return failure(FWStatus.invalidArgument, "Missing arguments.", outData, outLength)
    }
    outEditor.pointee = 0
    do {
        guard let recovery = try RecoveryJournal.recover(from: URL(fileURLWithPath: path, isDirectory: true)) else {
            return failure(FWStatus.commandFailed, "The recovery journal is empty.", outData, outLength)
        }
        let (session, document) = try RecoveryJournal.restore(recovery)
        let restored = ShowDocument(show: session.show, assets: document.assets, extensionMembers: document.extensionMembers, extensions: document.extensions)
        let editor = try BridgeEditor(document: restored, preferences: settings["preferences"] as? [String: Any] ?? [:],
                                      recovery: settings["recoveryDirectory"] as? String, file: "")
        let count = recovery.events.count
        editor.editor.session.markUnsaved()
        editor.editor.recoveredBanner = "Recovered \(count) unsaved change\(count == 1 ? "" : "s"). Save to keep them."
        _ = editor.editor.takeChanges()
        outEditor.pointee = EditorRegistry.shared.insert(editor)
        emitJSON(["ok": true, "file": RecoveryStore.origin(in: URL(fileURLWithPath: path, isDirectory: true))["file"] ?? ""], outData, outLength)
        return FWStatus.ok
    } catch {
        return failure(FWStatus.decodeFailed, "Recovery failed: \(error)", outData, outLength)
    }
}

// MARK: Catalog

/// What the New Show flow offers: field presets with their size and checkpoints (for previews),
/// instrument presets by family, and the default ensemble.
@c(fw_catalog)
public func fw_catalog(_ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    let fields = Field.Preset.allCases.filter { $0 != .custom }.map { preset -> [String: Any] in
        let field = Field.make(preset)
        return ["id": preset.rawValue, "name": preset.displayName, "length": field.length, "width": field.width, "stepSize": field.stepSize,
                "checkpoints": field.checkpoints.map { ["axis": $0.axis.rawValue, "position": $0.position, "prominence": $0.prominence.rawValue] }]
    }
    let families = InstrumentPreset.Family.allCases.map { family -> [String: Any] in
        ["name": family.displayName, "instruments": InstrumentPreset.family(family).map { ["name": $0.name, "prefix": $0.prefix] }]
    }
    let ensemble = ShowTemplate.defaultSections.map { ["name": $0.name, "prefix": $0.prefix, "count": $0.count] as [String: Any] }
    emitJSON(["ok": true, "fields": fields, "families": families, "defaultSections": ensemble], outData, outLength)
    return FWStatus.ok
}

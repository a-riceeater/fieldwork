import Foundation
import DrillCore

/// An arrangement (Auto Route, a form, a quick shape, Place All) built from a snapshot of the show
/// away from the frontend's thread. Only a completed job whose starting point still holds enters the
/// normal atomic command and undo pipeline (`EditorController.finish(_:)`).
public final class ArrangementJob: @unchecked Sendable {
    public let id = UUID()
    let snapshot: Show
    let startingRevision: Int
    let setID: SetID
    let members: Set<PerformerID>
    private let build: @Sendable (Show) throws -> DrillCommand
    let completion: (EditorController) -> Void

    private let lock = NSLock()
    private var cancelled = false
    private var outcome: Result<DrillCommand, Error>?

    init(snapshot: Show, startingRevision: Int, setID: SetID, members: Set<PerformerID>,
         build: @escaping @Sendable (Show) throws -> DrillCommand, completion: @escaping (EditorController) -> Void) {
        self.snapshot = snapshot
        self.startingRevision = startingRevision
        self.setID = setID
        self.members = members
        self.build = build
        self.completion = completion
    }

    /// Builds the command. Blocking; call it on a worker thread. Safe to call once.
    public func run() {
        guard !isCancelled else { return }
        let result = Result { try build(snapshot) }
        lock.withLock { outcome = result }
    }

    public func cancel() { lock.withLock { cancelled = true } }
    public var isCancelled: Bool { lock.withLock { cancelled } }
    public var isFinished: Bool { lock.withLock { outcome != nil } }
    var result: Result<DrillCommand, Error>? { lock.withLock { outcome } }
}

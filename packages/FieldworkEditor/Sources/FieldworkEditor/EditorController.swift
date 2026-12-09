import Foundation
import DrillTiming
import DrillCore
import DrillDocument
import DrillMedia
import FieldworkTour

/// The editor for one open document. The `DocumentSession` owns the show; this controller owns
/// selection, tools, playhead and tour progress (none of which are saved in the show). Document
/// commands are short, validated and atomic.
///
/// Use one controller from one thread (the frontend's UI thread). Every state change is recorded in
/// `pendingChanges` and reported to `onChange`, so a frontend refreshes only what changed.
public final class EditorController {
    public let session: DocumentSession
    public weak var host: EditorDocumentHost?
    public weak var announcer: Announcer?
    public var assets: [String: Data]
    public let transport: AudioTransport
    private let preferences: PreferencesStore

    /// Called after each change, with what changed.
    public var onChange: ((EditorChanges) -> Void)?
    /// Changes since the last `takeChanges()`.
    public private(set) var pendingChanges: EditorChanges = []

    /// Runs arrangement jobs. The Mac runs them on a detached task; without a runner a job waits
    /// in `pendingJob` for the frontend (the C ABI's `fw_job_*`).
    public var jobRunner: ((ArrangementJob) -> Void)?
    /// Loads audio for playback and decodes its peaks. Called with the asset and its bytes whenever
    /// the movement's audio changes; the loader reports back with `audioLoaded`.
    public var audioLoader: ((MediaAssetInfo, Data, _ generation: Int) -> Void)?

    public private(set) var revision = 0
    public var selection: Set<PerformerID> = [] {
        didSet {
            guard selection != oldValue else { return }
            cancelArrangement()
            if !selection.isEmpty { focusedNoteID = nil }
            changed(.selection)
        }
    }
    /// The field note shown in the inspector. Notes are focused, never selected with performers.
    public var focusedNoteID: NoteID? { didSet { if focusedNoteID != oldValue { changed(.notes) } } }
    /// Text being typed into the focused note, drawn on the field before it commits.
    public var noteDraft: FieldNote? { didSet { changed(.notes) } }
    public var currentSetID: SetID {
        didSet {
            guard currentSetID != oldValue else { return }
            cancelArrangement()
            // A draft belongs to its set; going elsewhere ends it.
            if let draft, draft.setID != currentSetID { self.draft = nil }
            changed(.currentSet)
        }
    }
    /// Draw Next Set in progress, if any.
    public var draft: SetDraft? {
        didSet {
            if draft?.shapes != oldValue?.shapes || draft?.sections != oldValue?.sections { cancelArrangement() }
            if draft != oldValue { changed(.draft) }
        }
    }
    public internal(set) var showsDraftExitConfirmation = false
    var pendingDraftExit: (() -> Void)?

    /// Text the Text tool and the Spell button put performers in.
    public var shapeText = "" { didSet { if shapeText != oldValue { changed(.tool) } } }
    /// The set Align Set Here pins: the last set the user chose. Scrubbing changes the
    /// set shown on the field, but not this, so a set can be aligned anywhere in the music.
    public internal(set) var alignSetID: SetID { didSet { if alignSetID != oldValue { changed(.currentSet) } } }
    public var tool: EditorTool = .select { didSet { if tool != oldValue { changed(.tool) } } }
    public var snapEnabled = true { didSet { if snapEnabled != oldValue { changed(.tool) } } }
    public var snapSteps: Double = 1 { didSet { if snapSteps != oldValue { changed(.tool) } } }
    /// Interval between neighbors for quick shapes and Place All, in steps.
    public var shapeSpacingSteps: Double = 2 { didSet { if shapeSpacingSteps != oldValue { changed(.tool) } } }
    public var axisLock: AxisLock = .none { didSet { if axisLock != oldValue { changed(.tool) } } }
    public var playheadSeconds: Double = 0 { didSet { if playheadSeconds != oldValue { changed(.playhead) } } }
    /// True while the canvas shows an interpolated frame between sets.
    public var isBetweenSets = false { didSet { if isBetweenSets != oldValue { changed(.playback) } } }
    public internal(set) var isPlaying = false { didSet { if isPlaying != oldValue { changed(.playback) } } }
    public var playbackRate: Double = 1 {
        didSet {
            transport.rate = playbackRate
            if playbackRate != oldValue { changed(.playback) }
        }
    }
    public var wholeCountsOnly: Bool {
        didSet {
            preferences.set(wholeCountsOnly, forKey: "FieldworkWholeCountsOnly")
            changed(.playback)
        }
    }
    /// Draws every performer as a circle in their section color, ignoring
    /// section and individual symbols. A per-user view preference, not show data.
    public var circlesOnly: Bool {
        didSet {
            preferences.set(circlesOnly, forKey: "FieldworkCirclesOnly")
            changed(.view)
        }
    }
    /// Fixed-size performer labels at every zoom level; a per-user view preference.
    public var alwaysShowLabels: Bool {
        didSet {
            preferences.set(alwaysShowLabels, forKey: "FieldworkAlwaysShowLabels")
            changed(.view)
        }
    }
    public var labelPlacement: PerformerLabelPlacement {
        didSet {
            preferences.set(labelPlacement.rawValue, forKey: "FieldworkLabelPlacement")
            changed(.view)
        }
    }
    /// Draws the field dark, as mowed grass or as graph paper. A per-user view preference, not show data.
    public var fieldStyle: FieldStyle {
        didSet {
            preferences.set(fieldStyle.rawValue, forKey: "FieldworkFieldStyle")
            changed(.view)
        }
    }
    /// Draws every performer's path into the current set, not only the selection's. A per-user view preference.
    public var showsAllPaths: Bool {
        didSet {
            preferences.set(showsAllPaths, forKey: "FieldworkShowAllPaths")
            changed(.view)
        }
    }
    /// Hides the panels, status bar and toolbar so the field fills the window. Not persisted.
    public var focusesCanvas = false { didSet { if focusesCanvas != oldValue { changed(.presentation) } } }
    public internal(set) var isArranging = false { didSet { if isArranging != oldValue { changed(.job) } } }
    /// The arrangement being built, if any.
    public internal(set) var pendingJob: ArrangementJob?
    public var statusMessage: String? { didSet { changed(.status) } }
    public var alert: EditorAlert? { didSet { changed(.alert) } }
    public var conflict: PendingConflict? { didSet { changed(.conflict) } }
    public var tour: Tour { didSet { changed(.tour) } }
    public var showExport = false { didSet { if showExport != oldValue { changed(.presentation) } } }
    public var showAddSection = false { didSet { if showAddSection != oldValue { changed(.presentation) } } }
    public var showProjectSettings = false { didSet { if showProjectSettings != oldValue { changed(.presentation) } } }
    public internal(set) var peaks: WaveformPeaks? { didSet { changed(.audio) } }
    public internal(set) var audioStatus = "No audio" { didSet { if audioStatus != oldValue { changed(.audio) } } }
    public var readOnlyReason: String? { didSet { if readOnlyReason != oldValue { changed(.presentation) } } }
    public var recoveredBanner: String? { didSet { if recoveredBanner != oldValue { changed(.presentation) } } }

    /// One-shot view request for the canvas (fit/zoom), identified by a token.
    public private(set) var canvasRequest: (command: CanvasViewCommand, token: UUID)?
    public func requestCanvas(_ command: CanvasViewCommand) {
        canvasRequest = (command, UUID())
        changed(.canvasRequest)
    }

    var lastPlaybackSetIndex: Int?
    private var evaluatorCache: (revision: Int, evaluator: SceneEvaluator)?
    public internal(set) var audioGeneration = 0
    var analysisCache: (revision: Int, issues: [DrillIssue])?
    var draftPreviewCache: (revision: Int, shapes: [DrawnShape], members: [PerformerID], result: Result<[Point2], DrillError>)?

    static let tourKey = "FieldworkTourProgress.v\(Tour.currentVersion)"

    public init(session: DocumentSession, assets: [String: Data], readOnlyReason: String? = nil,
                preferences: PreferencesStore = UserDefaults.standard, transport: AudioTransport = ClockTransport()) {
        self.preferences = preferences
        self.transport = transport
        wholeCountsOnly = preferences.bool(forKey: "FieldworkWholeCountsOnly")
        alwaysShowLabels = preferences.bool(forKey: "FieldworkAlwaysShowLabels")
        labelPlacement = PerformerLabelPlacement(rawValue: preferences.string(forKey: "FieldworkLabelPlacement") ?? "") ?? .front
        circlesOnly = preferences.bool(forKey: "FieldworkCirclesOnly")
        fieldStyle = preferences.string(forKey: "FieldworkFieldStyle").flatMap(FieldStyle.init(rawValue:)) ?? .standard
        showsAllPaths = preferences.bool(forKey: "FieldworkShowAllPaths")
        self.session = session
        self.assets = assets
        self.readOnlyReason = readOnlyReason
        currentSetID = session.show.sets[0].id
        alignSetID = session.show.sets[0].id
        tour = preferences.data(forKey: Self.tourKey).flatMap { try? JSONDecoder().decode(TourProgress.self, from: $0) }
            .map { Tour(progress: $0) } ?? Tour()
        revision = session.revision
    }

    deinit {
        pendingJob?.cancel()
    }

    // MARK: Changes

    func changed(_ changes: EditorChanges) {
        pendingChanges.formUnion(changes)
        onChange?(changes)
    }

    /// Returns and clears the changes since the last call.
    public func takeChanges() -> EditorChanges {
        defer { pendingChanges = [] }
        return pendingChanges
    }

    // MARK: Model access

    public var show: Show { session.show }
    public var movementID: MovementID { show.movements[0].id }
    public var movement: Movement { show.movements[0] }
    public var map: TimingMap? { try? session.timingMap(for: movementID) }
    public var hasAudio: Bool { movement.audioAssetID != nil }
    public var isEditable: Bool { readOnlyReason == nil && !isPlaying && !isBetweenSets && !isArranging }
    public var currentSet: ArrivalSet? { show.set(currentSetID) }
    public var alignSet: ArrivalSet? { show.set(alignSetID) }
    public var setsInMovement: [ArrivalSet] { show.sets(in: movementID) }

    public var evaluator: SceneEvaluator? {
        if let cached = evaluatorCache, cached.revision == session.revision { return cached.evaluator }
        guard let e = try? SceneEvaluator(show: show, movementID: movementID, map: map) else { return nil }
        evaluatorCache = (session.revision, e)
        return e
    }

    public var audioAsset: MediaAssetInfo? {
        guard let id = movement.audioAssetID else { return nil }
        return show.mediaAssets.first { $0.id == id }
    }

    /// Timeline length in seconds: the audio file, or the music when counts-only.
    public var timelineDuration: Double {
        let music = map.flatMap { try? $0.audioTime(at: $0.endCursor) } ?? 60
        return max(audioAsset?.durationSeconds ?? 0, music, 1)
    }

    public var currentPulse: Double { map?.locate(audioTime: playheadSeconds).pulse ?? 0 }

    // MARK: Commands

    @discardableResult
    public func perform(_ command: DrillCommand) -> Bool {
        guard readOnlyReason == nil else {
            statusMessage = "This show is read-only."
            return false
        }
        do {
            let position = currentSetPosition
            let event = try session.perform(command)
            afterCommit(event, currentSetPosition: position)
            return true
        } catch {
            report(error)
            return false
        }
    }

    public func perform(_ build: () throws -> DrillCommand) {
        do { perform(try build()) } catch { report(error) }
    }

    public var canUndo: Bool { draft.map { !$0.undoShapes.isEmpty } ?? session.canUndo }
    public var canRedo: Bool { draft.map { !$0.redoShapes.isEmpty } ?? session.canRedo }
    public var undoName: String? { draft == nil ? session.undoName : (canUndo ? "Draw Shape" : nil) }
    public var redoName: String? { draft == nil ? session.redoName : (canRedo ? "Draw Shape" : nil) }

    public func undo() {
        if var draft {
            guard let shapes = draft.undoShapes.popLast() else { return }
            draft.redoShapes.append(draft.shapes)
            draft.shapes = shapes
            self.draft = draft
            return
        }
        let position = currentSetPosition
        guard let event = session.undo() else { return }
        afterCommit(event, currentSetPosition: position)
        statusMessage = "Undid \(event.name)"
    }

    public func redo() {
        if var draft {
            guard let shapes = draft.redoShapes.popLast() else { return }
            draft.undoShapes.append(draft.shapes)
            draft.shapes = shapes
            self.draft = draft
            return
        }
        let position = currentSetPosition
        guard let event = session.redo() else { return }
        afterCommit(event, currentSetPosition: position)
        statusMessage = "Redid \(event.name)"
    }

    /// Where the current set sits in its movement, so a change that removes it can stay nearby.
    private var currentSetPosition: Int { setsInMovement.firstIndex { $0.id == currentSetID } ?? 0 }

    private func afterCommit(_ event: CommitEvent, currentSetPosition position: Int) {
        cancelArrangement()
        revision = session.revision
        changed(.document)
        host?.didCommit(event)
        if event.action == .perform {
            tour.handle(event.command.allKinds)
            saveTour()
        }
        // A removed current set (deleted, or an added or split set undone) gives way to the set
        // now in its place, or the last one when it was last.
        if show.set(currentSetID) == nil {
            let sets = setsInMovement
            currentSetID = sets.isEmpty ? show.sets[0].id : sets[min(position, sets.count - 1)].id
        }
        if show.set(alignSetID) == nil { alignSetID = currentSetID }
        selection = selection.filter { show.performer($0) != nil }
        if let id = focusedNoteID, show.fieldNote(id) == nil { focusedNoteID = nil }
        if let draft {
            if show.set(draft.setID) == nil { self.draft = nil } else { self.draft?.sections = draft.sections.filter { show.section($0) != nil } }
        }
        if case .batch(_, let list) = event.command, list.contains(where: { if case .setMovementAudio = $0 { return true }; return false }) {
            loadAudioForCurrentMovement()
        }
    }

    public func report(_ error: Error) {
        let text: String
        if let e = error as? DrillError { text = e.message } else if let e = error as? TimingError { text = e.message } else { text = "\(error)" }
        statusMessage = text
        announcer?.announce(text)
    }

    /// Runs a timing edit; contradictions become a choice instead of a change.
    public func performTiming(_ build: @escaping (TimingResolution?) throws -> (command: DrillCommand, report: FitReport),
                              resolution: TimingResolution? = nil, then committed: (() -> Void)? = nil) {
        do {
            let result = try build(resolution)
            if perform(result.command) {
                statusMessage = describe(result.report)
                committed?()
            }
        } catch let conflict as TimingEditConflict {
            var labels: [AnchorID: String] = [:]
            for anchor in movement.timing.anchors {
                let position = (try? map?.musicalPosition(at: anchor.cursor).label) ?? "pin"
                labels[anchor.id] = "\(position) @\(TimeFormat.clock(anchor.seconds))"
            }
            self.conflict = PendingConflict(conflict: conflict, anchorLabels: labels) { [weak self] choice in
                self?.conflict = nil
                guard choice != .cancel else { return }
                self?.performTiming(build, resolution: choice, then: committed)
            }
        } catch {
            report(error)
        }
    }

    /// Answers the pending timing conflict.
    public func resolveConflict(_ choice: TimingResolution) {
        conflict?.resolve(choice)
    }

    public func describe(_ report: FitReport) -> String {
        guard let last = report.intervals.last else {
            return "Music starts at \(TimeFormat.clock(report.originSeconds))."
        }
        let tempo = last.meanTempo.map { " · mean tempo \(TimeFormat.decimal($0, places: 2)) BPM" } ?? ""
        return "Fitted between pins: scale \(TimeFormat.decimal(last.scale, places: 5))\(tempo)"
    }

    // MARK: Sets and navigation

    public func selectSet(_ id: SetID) {
        if id != currentSetID {
            guard !deferDraftExit({ [weak self] in self?.selectSet(id) }) else { return }
        }
        if id != currentSetID { focusedNoteID = nil }
        currentSetID = id
        alignSetID = id
        if !isPlaying { isBetweenSets = false }
        if let set = show.set(id), let t = try? map?.audioTime(at: set.cursor) {
            playheadSeconds = t
            // While playing this restarts the audio clock at the arrival; otherwise the next tick reads the old time back.
            transport.seek(to: t)
            if isPlaying { lastPlaybackSetIndex = evaluator?.setIndex(atPulse: currentPulse) }
        }
    }

    public func stepSet(_ delta: Int) {
        let list = setsInMovement
        // During playback the current set is where play began, so step from the set at the playhead.
        let baseID = isPlaying ? evaluator.map { $0.sets[$0.setIndex(atPulse: currentPulse)].id } ?? currentSetID : currentSetID
        guard let i = list.firstIndex(where: { $0.id == baseID }) else { return }
        let j = min(max(i + delta, 0), list.count - 1)
        selectSet(list[j].id)
    }

    public func addSet(counts: Int) {
        guard !deferDraftExit({ [weak self] in self?.addSet(counts: counts) }) else { return }
        let id = SetID()
        perform { try self.show.makeCreateSet(after: self.currentSetID, counts: counts, newSetID: id) }
        if show.set(id) != nil { selectSet(id) }
    }

    public func deleteCurrentSet() {
        guard !deferDraftExit({ [weak self] in self?.deleteCurrentSet() }) else { return }
        guard let previous = show.previousSet(before: currentSetID) else {
            report(DrillError("The preset cannot be deleted. Clear its positions instead."))
            return
        }
        if perform(.deleteSet(currentSetID)) { selectSet(previous.id) }
    }

    public func setMoveCounts(_ counts: Int) {
        perform { try self.show.makeSetMoveCounts(self.currentSetID, counts: counts) }
    }

    /// Splits the move into `setID` with a subset `count` counts in, then shows the subset.
    public func splitMove(into setID: SetID, atCount count: Int) {
        guard !deferDraftExit({ [weak self] in self?.splitMove(into: setID, atCount: count) }) else { return }
        let id = SetID()
        perform { try self.show.makeSplitMove(into: setID, atCount: Rational(count), newSetID: id) }
        guard let subset = show.set(id) else { return }
        selectSet(id)
        statusMessage = "Added subset \(subset.label) at count \(count) of the move."
    }

    /// The move the playhead is inside and the whole count it rests nearest, when between sets.
    public var playheadSplit: (setID: SetID, count: Int)? {
        guard isBetweenSets, !isPlaying, let evaluator else { return nil }
        let pulse = currentPulse
        let k = evaluator.setIndex(atPulse: pulse)
        guard k + 1 < evaluator.sets.count else { return nil }
        let count = Int((pulse - evaluator.pulses[k]).rounded())
        guard count > 0, Double(count) < evaluator.pulses[k + 1] - evaluator.pulses[k] else { return nil }
        return (evaluator.sets[k + 1].id, count)
    }

    /// Splits the move under the playhead at the nearest whole count.
    public func splitMoveAtPlayhead() {
        guard let split = playheadSplit else {
            report(DrillError("Pause the playhead inside a move, between two sets, to split it there."))
            return
        }
        splitMove(into: split.setID, atCount: split.count)
    }

    public func renameCurrentSet(_ label: String) {
        guard let set = currentSet, set.label != label else { return }
        perform(.updateSet(set.id, label: label, notes: set.notes))
    }

    // MARK: Tour

    func saveTour() {
        if let data = try? JSONEncoder().encode(tour.progress) { preferences.set(data, forKey: Self.tourKey) }
    }

    public func restartTour() {
        tour.restart()
        saveTour()
    }

    public func tourBack() { tour.back(); saveTour() }
    public func tourSkip() { tour.skip(); saveTour() }
    public func tourDismiss() { tour.dismiss(); saveTour() }

    public func handleTour(_ event: String) {
        tour.handle(event)
        saveTour()
    }
}

import AppKit
import Combine
import QuartzCore
import DrillTiming
import DrillCore
import DrillDocument
import DrillMedia
import DrillExport
import DrillConvert
import FieldworkTour
import FieldworkEditor

extension EditorTool {
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .line: return "line.diagonal"
        case .curve: return "point.topleft.down.to.point.bottomright.curvepath"
        case .arc: return "circle.bottomhalf.filled"
        case .text: return "textformat"
        }
    }
}

extension DrawTool {
    var symbol: String {
        switch self {
        case .line: return "line.diagonal"
        case .curve: return "point.topleft.down.to.point.bottomright.curvepath"
        case .arc: return "rainbow"
        case .block: return "square.grid.3x3"
        case .circle: return "circle.dashed"
        case .text: return "textformat"
        }
    }
}

/// SwiftUI's view of one open document's editor. The shared `EditorController` (FieldworkEditor)
/// owns the editing state and behavior, the same code the Windows app runs; this model republishes
/// its changes to SwiftUI and adds what only the Mac has: AVFoundation audio, the display link,
/// accessibility announcements and the document window.
@MainActor
final class EditorModel: ObservableObject {
    let editor: EditorController
    var session: DocumentSession { editor.session }
    weak var document: FieldworkDocument? {
        didSet { documentHost.document = document }
    }
    var assets: [String: Data] {
        get { editor.assets }
        set { editor.assets = newValue }
    }

    /// Frame updates have their own publisher so the document UI stays idle while playing.
    let playbackPosition = PlaybackPosition()
    let transport = PlaybackTransport()
    /// Mirrors `editor.focusesCanvas` for the window controller, which observes it with Combine.
    @Published var focusesCanvas = false {
        didSet { if editor.focusesCanvas != focusesCanvas { editor.focusesCanvas = focusesCanvas } }
    }
    /// The converter's notes for a just-imported drill, shown once as a sheet.
    @Published var importReport: ImportReport?

    private let documentHost = DocumentHost()
    private let announcer = AccessibilityAnnouncer()
    private let transportAdapter: TransportAdapter
    private var displayTimer: Timer?
    private var displayLink: CADisplayLink?
    private weak var playbackView: NSView?
    private var displayTarget: PlaybackDisplayTarget?

    init(session: DocumentSession, assets: [String: Data], readOnlyReason: String? = nil, preferences: UserDefaults = .standard) {
        transportAdapter = TransportAdapter(transport)
        editor = EditorController(session: session, assets: assets, readOnlyReason: readOnlyReason,
                                  preferences: preferences, transport: transportAdapter)
        editor.host = documentHost
        editor.announcer = announcer
        editor.onChange = { [weak self] changes in
            MainActor.assumeIsolated { self?.editorChanged(changes) }
        }
        editor.jobRunner = { [weak self] job in
            let worker = Task.detached(priority: .userInitiated) { job.run() }
            Task { @MainActor [weak self] in
                await worker.value
                self?.editor.finish(job)
            }
        }
        editor.audioLoader = { [weak self] asset, data, generation in
            MainActor.assumeIsolated { self?.loadAudio(asset, data: data, generation: generation) }
        }
        editor.loadAudioForCurrentMovement()
    }

    deinit {
        displayTimer?.invalidate()
        displayLink?.invalidate()
    }

    /// Playback moves only the playhead, which reaches the canvas and timeline through
    /// `playbackPosition`; everything else republishes to SwiftUI.
    private func editorChanged(_ changes: EditorChanges) {
        if changes.contains(.playhead) {
            playbackPosition.update(editor.playheadSeconds, continuously: editor.isPlaying)
        }
        if changes.contains(.playback) {
            if editor.isPlaying { if displayLink == nil && displayTimer == nil { startDisplayRefresh() } } else { stopDisplayRefresh() }
        }
        if changes.contains(.presentation), focusesCanvas != editor.focusesCanvas { focusesCanvas = editor.focusesCanvas }
        // Without audio bytes for the movement, the transport keeps time from the host clock.
        if changes.contains(.audio), editor.audioAsset.flatMap({ editor.assets[$0.archivePath] }) == nil, transport.hasAudio {
            transport.unload()
        }
        if !changes.subtracting(.playhead).isEmpty || !editor.isPlaying { objectWillChange.send() }
    }

    // MARK: Forwarded state

    var revision: Int { editor.revision }
    var selection: Set<PerformerID> { get { editor.selection } set { editor.selection = newValue } }
    var focusedNoteID: NoteID? { get { editor.focusedNoteID } set { editor.focusedNoteID = newValue } }
    var noteDraft: FieldNote? { get { editor.noteDraft } set { editor.noteDraft = newValue } }
    var currentSetID: SetID { get { editor.currentSetID } set { editor.currentSetID = newValue } }
    var draft: SetDraft? { get { editor.draft } set { editor.draft = newValue } }
    var showsDraftExitConfirmation: Bool {
        get { editor.showsDraftExitConfirmation }
        set { if !newValue && editor.showsDraftExitConfirmation { editor.cancelDraftExit() } }
    }
    var shapeText: String { get { editor.shapeText } set { editor.shapeText = newValue } }
    var alignSetID: SetID { editor.alignSetID }
    var tool: EditorTool { get { editor.tool } set { editor.tool = newValue } }
    var snapEnabled: Bool { get { editor.snapEnabled } set { editor.snapEnabled = newValue } }
    var snapSteps: Double { get { editor.snapSteps } set { editor.snapSteps = newValue } }
    var shapeSpacingSteps: Double { get { editor.shapeSpacingSteps } set { editor.shapeSpacingSteps = newValue } }
    var axisLock: AxisLock { get { editor.axisLock } set { editor.axisLock = newValue } }
    var playheadSeconds: Double { get { editor.playheadSeconds } set { editor.playheadSeconds = newValue } }
    var isBetweenSets: Bool { get { editor.isBetweenSets } set { editor.isBetweenSets = newValue } }
    var isPlaying: Bool { editor.isPlaying }
    var playbackRate: Double { get { editor.playbackRate } set { editor.playbackRate = newValue } }
    var wholeCountsOnly: Bool { get { editor.wholeCountsOnly } set { editor.wholeCountsOnly = newValue } }
    var circlesOnly: Bool { get { editor.circlesOnly } set { editor.circlesOnly = newValue } }
    var alwaysShowLabels: Bool { get { editor.alwaysShowLabels } set { editor.alwaysShowLabels = newValue } }
    var labelPlacement: PerformerLabelPlacement { get { editor.labelPlacement } set { editor.labelPlacement = newValue } }
    var fieldStyle: FieldStyle { get { editor.fieldStyle } set { editor.fieldStyle = newValue } }
    var showsAllPaths: Bool { get { editor.showsAllPaths } set { editor.showsAllPaths = newValue } }
    var isArranging: Bool { editor.isArranging }
    var statusMessage: String? { get { editor.statusMessage } set { editor.statusMessage = newValue } }
    var alert: EditorAlert? { get { editor.alert } set { editor.alert = newValue } }
    var conflict: PendingConflict? { get { editor.conflict } set { editor.conflict = newValue } }
    var tour: Tour { get { editor.tour } set { editor.tour = newValue } }
    var showExport: Bool { get { editor.showExport } set { editor.showExport = newValue } }
    var showAddSection: Bool { get { editor.showAddSection } set { editor.showAddSection = newValue } }
    var showProjectSettings: Bool { get { editor.showProjectSettings } set { editor.showProjectSettings = newValue } }
    var peaks: WaveformPeaks? { editor.peaks }
    var audioStatus: String { editor.audioStatus }
    var readOnlyReason: String? { get { editor.readOnlyReason } set { editor.readOnlyReason = newValue } }
    var recoveredBanner: String? { get { editor.recoveredBanner } set { editor.recoveredBanner = newValue } }
    var canvasRequest: (command: CanvasViewCommand, token: UUID)? { editor.canvasRequest }
    func requestCanvas(_ command: CanvasViewCommand) { editor.requestCanvas(command) }

    var show: Show { editor.show }
    var movementID: MovementID { editor.movementID }
    var movement: Movement { editor.movement }
    var map: TimingMap? { editor.map }
    var hasAudio: Bool { editor.hasAudio }
    var isEditable: Bool { editor.isEditable }
    var currentSet: ArrivalSet? { editor.currentSet }
    var alignSet: ArrivalSet? { editor.alignSet }
    var setsInMovement: [ArrivalSet] { editor.setsInMovement }
    var evaluator: SceneEvaluator? { editor.evaluator }
    var audioAsset: MediaAssetInfo? { editor.audioAsset }
    var timelineDuration: Double { editor.timelineDuration }
    var currentPulse: Double { editor.currentPulse }
    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }
    var undoName: String? { editor.undoName }
    var redoName: String? { editor.redoName }
    var playheadSplit: (setID: SetID, count: Int)? { editor.playheadSplit }
    var focusedNote: FieldNote? { editor.focusedNote }
    var showsFieldNotes: Bool { editor.showsFieldNotes }
    var unplacedCount: Int { editor.unplacedCount }
    var draftMembers: [PerformerID] { editor.draftMembers }
    var draftPreview: Result<[Point2], DrillError> { editor.draftPreview }
    var currentMove: (transition: Transition, from: ArrivalSet, counts: Rational)? { editor.currentMove }
    var currentMoveTempo: ClosedRange<Double>? { editor.currentMoveTempo }
    var analysisIssues: [DrillIssue] { editor.analysisIssues }

    // MARK: Forwarded commands

    @discardableResult func perform(_ command: DrillCommand) -> Bool { editor.perform(command) }
    func perform(_ build: () throws -> DrillCommand) { editor.perform(build) }
    func undo() { editor.undo() }
    func redo() { editor.redo() }
    func report(_ error: Error) { editor.report(error) }
    func performTiming(_ build: @escaping (TimingResolution?) throws -> (command: DrillCommand, report: FitReport),
                       resolution: TimingResolution? = nil, then committed: (() -> Void)? = nil) {
        editor.performTiming(build, resolution: resolution, then: committed)
    }
    func describe(_ report: FitReport) -> String { editor.describe(report) }

    func selectSet(_ id: SetID) { editor.selectSet(id) }
    func stepSet(_ delta: Int) { editor.stepSet(delta) }
    func addSet(counts: Int) { editor.addSet(counts: counts) }
    func deleteCurrentSet() { editor.deleteCurrentSet() }
    func setMoveCounts(_ counts: Int) { editor.setMoveCounts(counts) }
    func splitMove(into setID: SetID, atCount count: Int) { editor.splitMove(into: setID, atCount: count) }
    func splitMoveAtPlayhead() { editor.splitMoveAtPlayhead() }
    func renameCurrentSet(_ label: String) { editor.renameCurrentSet(label) }

    func addSection(name: String, prefix: String, count: Int, symbol: PerformerSymbol) {
        editor.addSection(name: name, prefix: prefix, count: count, symbol: symbol)
    }
    func setSectionPrefix(_ id: SectionID, prefix: String) { editor.setSectionPrefix(id, prefix: prefix) }
    func setSectionSymbol(_ id: SectionID, symbol: PerformerSymbol) { editor.setSectionSymbol(id, symbol: symbol) }
    func setSymbol(_ ids: [PerformerID], symbol: PerformerSymbol?) { editor.setSymbol(ids, symbol: symbol) }
    func displaySymbol(for performer: Performer) -> PerformerSymbol { editor.displaySymbol(for: performer) }

    func focusNote(_ id: NoteID) { editor.focusNote(id) }
    func addNote() { editor.addNote() }
    func moveNote(_ id: NoteID, to position: Point2) { editor.moveNote(id, to: position) }
    func editNote(_ id: NoteID, text: String) { editor.editNote(id, text: text) }
    func deleteNote(_ id: NoteID) { editor.deleteNote(id) }
    func selectSection(_ id: SectionID) { editor.selectSection(id) }
    func applyField(_ field: Field) { editor.applyField(field) }
    func keepField() { editor.keepField() }

    func commitMove(_ ids: [PerformerID], by delta: Point2) { editor.commitMove(ids, by: delta) }
    func nudge(dx: Double, dy: Double) { editor.nudge(dx: dx, dy: dy) }
    func commitForm(_ geometry: FormGeometry) { editor.commitForm(geometry) }
    func placeSelection(in shape: QuickShape) { editor.placeSelection(in: shape) }
    func placeSelectionInText() { editor.placeSelectionInText() }
    func commitText(from start: Point2, to end: Point2) { editor.commitText(from: start, to: end) }
    func placeUnplaced() { editor.placeUnplaced() }
    func buildArrangement(_ build: @escaping @Sendable (Show) throws -> DrillCommand, completion: @escaping @MainActor () -> Void = {}) {
        editor.buildArrangement(build) { _ in MainActor.assumeIsolated { completion() } }
    }
    func cancelArrangement() { editor.cancelArrangement() }

    func drawNextSet(counts: Int = 16) { editor.drawNextSet(counts: counts) }
    func addDraftShape(_ shape: DrawnShape) { editor.addDraftShape(shape) }
    func removeLastDraftShape() { editor.removeLastDraftShape() }
    func clearDraftShapes() { editor.clearDraftShapes() }
    func toggleDraftSection(_ id: SectionID) { editor.toggleDraftSection(id) }
    func autoRouteDraft() { editor.autoRouteDraft() }
    @discardableResult func deferDraftExit(_ action: @escaping () -> Void) -> Bool { editor.deferDraftExit(action) }
    func cancelDraftExit() { editor.cancelDraftExit() }
    func confirmDraftExit() { editor.confirmDraftExit() }
    func finishDraft() { editor.finishDraft() }

    func commitHandle(_ formID: FormID, geometry: FormGeometry) { editor.commitHandle(formID, geometry: geometry) }
    func resizeCircle(_ formID: FormID, diameterSteps: Double) { editor.resizeCircle(formID, diameterSteps: diameterSteps) }
    func spaceCircle(_ formID: FormID, spacingSteps: Double) { editor.spaceCircle(formID, spacingSteps: spacingSteps) }
    func reverseForm(_ formID: FormID) { editor.reverseForm(formID) }
    func detachForm(_ formID: FormID) { editor.detachForm(formID) }

    func commitWaypointMove(_ id: PerformerID, segment: Int, to point: Point2) { editor.commitWaypointMove(id, segment: segment, to: point) }
    func commitWaypointInsert(_ id: PerformerID, atCount count: Rational, at point: Point2) { editor.commitWaypointInsert(id, atCount: count, at: point) }
    func deleteWaypoint(_ id: PerformerID, segment: Int) { editor.deleteWaypoint(id, segment: segment) }
    func commitCurveLeg(_ id: PerformerID, segment: Int, sagitta: Double, snaps: Bool) {
        editor.commitCurveLeg(id, segment: segment, sagitta: sagitta, snaps: snaps)
    }
    func setHolds(start: Rational?, end: Rational?) { editor.setHolds(start: start, end: end) }
    func evenPaceSelection() { editor.evenPaceSelection() }
    func straightenSelection() { editor.straightenSelection() }
    func setCoordinate(_ id: PerformerID, x: Double, y: Double) { editor.setCoordinate(id, x: x, y: y) }
    func setPlacementUnresolved(_ ids: [PerformerID]) { editor.setPlacementUnresolved(ids) }
    func selectAll() { editor.selectAll() }

    func configureTimeline(numerator: Int, denominator: Int, bpm: Double, pulse: Rational?, measures: Int) {
        editor.configureTimeline(numerator: numerator, denominator: denominator, bpm: bpm, pulse: pulse, measures: measures)
    }
    func setTempo(firstMeasure: Int, lastMeasure: Int, bpm: Double) { editor.setTempo(firstMeasure: firstMeasure, lastMeasure: lastMeasure, bpm: bpm) }
    func setTempoForCurrentMove(bpm: Double) { editor.setTempoForCurrentMove(bpm: bpm) }
    func setCurrentSetMarkers(rehearsalMark: String, measureMarker: String) {
        editor.setCurrentSetMarkers(rehearsalMark: rehearsalMark, measureMarker: measureMarker)
    }
    func setCountingMode(_ mode: CountingMode) { editor.setCountingMode(mode) }
    func setFitMode(_ mode: FitMode) { editor.setFitMode(mode) }
    func alignHere(measure: Int, beat: Int) { editor.alignHere(measure: measure, beat: beat) }
    func alignSelectedSetHere() { editor.alignSelectedSetHere() }
    func alignOpeningSet(atSeconds seconds: Double) { editor.alignOpeningSet(atSeconds: seconds) }
    func moveAnchor(_ id: AnchorID, toSeconds seconds: Double) { editor.moveAnchor(id, toSeconds: seconds) }
    func removeAnchor(_ id: AnchorID) { editor.removeAnchor(id) }
    func countsOnly() { editor.countsOnly() }

    func togglePlay() { isPlaying ? pause() : play() }
    func play() { editor.play() }
    func pause() {
        editor.pause()
        playbackPosition.update(editor.playheadSeconds, continuously: false)
    }
    func seek(to seconds: Double) { editor.seek(to: seconds) }
    func snapToSetIfAtArrival() { editor.snapToSetIfAtArrival() }

    func coordinatePDF(options: CoordinateExportOptions) throws -> Data { try editor.coordinatePDF(options: options) }
    func moveCountLabel(atPulse pulse: Double, places: Int) -> String { editor.moveCountLabel(atPulse: pulse, places: places) }
    func canvasState(at seconds: Double? = nil) -> CanvasState { editor.canvasState(at: seconds) }

    func restartTour() { editor.restartTour() }
    func tourBack() { editor.tourBack() }
    func tourSkip() { editor.tourSkip() }
    func tourDismiss() { editor.tourDismiss() }

    // MARK: Audio (AVFoundation)

    func importAudio(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            guard let container = AudioSniffer.detect(data) else {
                throw DrillError("\(url.lastPathComponent) is not a WAV or MP3 file.")
            }
            let decoded = try AudioDecoder.decode(url: url)
            editor.importAudio(data, fileExtension: container.rawValue, originalFilename: url.lastPathComponent,
                               sampleRate: decoded.sampleRate, frameCount: decoded.frameCount, channelCount: decoded.channelCount)
        } catch {
            report(error)
        }
    }

    func loadAudioForCurrentMovement() { editor.loadAudioForCurrentMovement() }

    private func loadAudio(_ asset: MediaAssetInfo, data: Data, generation: Int) {
        do {
            let url = try AudioDecoder.materialize(data, name: asset.archivePath.replacingOccurrences(of: "/", with: "-"))
            try transport.load(url: url)
            Task.detached(priority: .userInitiated) { [weak self] in
                let result = Result {
                    let pcm = try AudioDecoder.decode(url: url)
                    return (peaks: WaveformPeaks(audio: pcm), duration: pcm.duration, sampleRate: pcm.sampleRate)
                }
                await MainActor.run { self?.editor.audioLoaded(result, generation: generation) }
            }
        } catch {
            transport.unload()
            editor.audioFailed("Could not open audio: \(error.localizedDescription)")
        }
    }

    // MARK: Display refresh

    /// The view's display link follows its screen and stops requesting frames while hidden.
    func attachPlaybackView(_ view: NSView) {
        playbackView = view
        if isPlaying { startDisplayRefresh() }
    }

    private func startDisplayRefresh() {
        stopDisplayRefresh()
        if let playbackView {
            let target = PlaybackDisplayTarget { [weak self] in self?.editor.tick() }
            displayTarget = target
            let link = playbackView.displayLink(target: target, selector: #selector(PlaybackDisplayTarget.refresh))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            // Headless clients have no display. This refresh still only samples the media clock.
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.editor.tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            displayTimer = timer
        }
    }

    private func stopDisplayRefresh() {
        displayLink?.invalidate()
        displayLink = nil
        displayTarget = nil
        displayTimer?.invalidate()
        displayTimer = nil
    }
}

/// Only time readouts and native drawing surfaces subscribe to the display clock.
@MainActor
final class PlaybackPosition: ObservableObject {
    private(set) var seconds: Double = 0
    let frames = PassthroughSubject<Double, Never>()
    @Published private(set) var readoutSeconds: Double = 0
    private var lastReadoutTime: CFTimeInterval = 0

    func update(_ seconds: Double, continuously: Bool) {
        self.seconds = seconds
        frames.send(seconds)
        // Text entry and musical labels need fewer layout passes than moving dots.
        let now = CACurrentMediaTime()
        if !continuously || now - lastReadoutTime >= 0.1 {
            lastReadoutTime = now
            readoutSeconds = seconds
        }
    }
}

/// The display link retains its target; the callback captures the editor weakly.
@MainActor
private final class PlaybackDisplayTarget: NSObject {
    let callback: () -> Void
    init(_ callback: @escaping () -> Void) { self.callback = callback }
    @objc func refresh() { callback() }
}

// MARK: Platform adapters (all used on the main thread)

/// Crash recovery and dirty state follow every commit.
private final class DocumentHost: EditorDocumentHost {
    weak var document: FieldworkDocument?
    func didCommit(_ event: CommitEvent) { MainActor.assumeIsolated { document?.didCommit(event) } }
    func recordAsset(path: String, data: Data) { MainActor.assumeIsolated { document?.recordAsset(path: path, data: data) } }
}

private final class AccessibilityAnnouncer: Announcer {
    func announce(_ text: String) {
        MainActor.assumeIsolated {
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }
}

/// Plays the show's audio through AVFoundation; the audio is the playback clock.
private final class TransportAdapter: AudioTransport {
    let transport: PlaybackTransport
    init(_ transport: PlaybackTransport) { self.transport = transport }
    var rate: Double {
        get { MainActor.assumeIsolated { transport.rate } }
        set { MainActor.assumeIsolated { transport.rate = newValue } }
    }
    var currentTime: Double { MainActor.assumeIsolated { transport.currentTime } }
    func play(from seconds: Double) { MainActor.assumeIsolated { transport.play(from: seconds) } }
    func pause() { MainActor.assumeIsolated { transport.pause() } }
    func stop() { MainActor.assumeIsolated { transport.stop() } }
    func seek(to seconds: Double) { MainActor.assumeIsolated { transport.seek(to: seconds) } }
}

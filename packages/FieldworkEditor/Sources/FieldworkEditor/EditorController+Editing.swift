import Foundation
import DrillTiming
import DrillCore
import FieldworkTour

extension EditorController {
    // MARK: Roster and field

    public func addSection(name: String, prefix: String, count: Int, symbol: PerformerSymbol) {
        let colorIndex = show.sections.count
        perform { try self.show.makeRoster([RosterSectionRequest(name: name, prefix: prefix, count: count, symbol: symbol, colorIndex: colorIndex)]) }
    }

    public func setSectionPrefix(_ id: SectionID, prefix: String) {
        perform { try self.show.makeSectionPrefix(id, prefix: prefix) }
    }

    public func setSectionSymbol(_ id: SectionID, symbol: PerformerSymbol) {
        perform { try self.show.makeSectionSymbol(id, symbol: symbol) }
    }

    /// Gives performers their own symbol, or nil to follow their section again.
    public func setSymbol(_ ids: [PerformerID], symbol: PerformerSymbol?) {
        let wanted = Set(ids)
        perform { try self.show.makePerformerSymbol(self.show.performers.map(\.id).filter(wanted.contains), symbol: symbol) }
    }

    /// The symbol the canvas draws for a performer, honoring the circles-only preference.
    public func displaySymbol(for performer: Performer) -> PerformerSymbol {
        circlesOnly ? .circle : show.symbol(for: performer)
    }

    public func selectSection(_ id: SectionID) {
        selection = Set(show.performers(in: id).map(\.id))
    }

    public func selectAll() { selection = Set(show.performers.map(\.id)) }

    public func applyField(_ field: Field) {
        perform(.setField(field))
    }

    public func keepField() {
        handleTour(TourEvent.fieldKept)
        statusMessage = "Keeping \(show.field.name)."
    }

    // MARK: Project settings

    /// The field Project Settings would commit for a choice: an unchanged choice keeps the current
    /// field, Custom keeps the current step size, and a preset is the preset's own field.
    public func projectSettingsField(preset: Field.Preset, length: Double, width: Double) -> Field {
        let current = show.field
        if preset == .custom {
            if current.preset == .custom && length == current.length && width == current.width { return current }
            return Field.custom(length: max(1, length), width: max(1, width), stepSize: current.stepSize)
        }
        return preset == current.preset ? current : Field.make(preset)
    }

    /// Commits every changed project setting as one undoable step.
    public func applyProjectSettings(preset: Field.Preset, length: Double, width: Double, countingMode: CountingMode) {
        let candidate = projectSettingsField(preset: preset, length: length, width: width)
        var commands: [DrillCommand] = []
        if candidate != show.field { commands.append(.setField(candidate)) }
        if countingMode != show.countingMode { commands.append(.setCountingMode(countingMode)) }
        if candidate == show.field { keepField() }
        if commands.count == 1 {
            perform(commands[0])
        } else if !commands.isEmpty {
            perform(.batch("Change Project Settings", commands))
        }
    }

    // MARK: Field notes

    /// The focused note when it is on the current set and the field shows that set.
    public var focusedNote: FieldNote? {
        guard showsFieldNotes, let id = focusedNoteID, let note = show.fieldNote(id), note.setID == currentSetID else { return nil }
        return note
    }

    /// Notes belong to a set, so they are hidden during playback and between sets.
    public var showsFieldNotes: Bool { !isPlaying && !isBetweenSets }

    public func focusNote(_ id: NoteID) {
        selection = []
        focusedNoteID = id
    }

    /// Adds an empty note on the current set and focuses it so its text can be typed in the inspector.
    public func addNote() {
        guard isEditable, let set = currentSet else {
            statusMessage = "Select a set to add a note to it."
            return
        }
        let field = show.field
        // Upper left of the field, stepping down for each note so new boxes do not stack exactly.
        let step = Double(show.fieldNotes(on: set.id).count % 6) * 4
        let note = FieldNote(setID: set.id, position: Point2(-field.length / 4, field.width / 4 - step))
        if perform(.addFieldNote(note)) { focusNote(note.id) }
    }

    public func moveNote(_ id: NoteID, to position: Point2) {
        perform(.moveFieldNote(id, position))
    }

    public func editNote(_ id: NoteID, text: String) {
        if noteDraft?.id == id { noteDraft = nil }
        guard let note = show.fieldNote(id), note.text != text else { return }
        perform(.editFieldNote(id, text))
    }

    public func deleteNote(_ id: NoteID) {
        if noteDraft?.id == id { noteDraft = nil }
        if perform(.deleteFieldNote(id)) { focusedNoteID = nil }
    }

    // MARK: Canvas intents

    /// A click on the canvas: replaces the selection, or toggles `ids` in it when `additive`.
    public func canvasSelect(_ ids: Set<PerformerID>, additive: Bool) {
        if !additive { focusedNoteID = nil }
        if additive { selection.formSymmetricDifference(ids) } else { selection = ids }
    }

    /// Escape clears the selection first; with nothing selected it leaves canvas focus.
    public func canvasClearSelection() {
        if selection.isEmpty, focusedNoteID == nil { focusesCanvas = false }
        selection = []
        focusedNoteID = nil
    }

    public func commitMove(_ ids: [PerformerID], by delta: Point2) {
        guard isEditable, delta.length > 1e-9 else { return }
        perform { try self.show.makeTranslate(ids, at: self.currentSetID, by: delta) }
    }

    public func nudge(dx: Double, dy: Double) {
        guard isEditable, !selection.isEmpty else { return }
        let step = show.field.stepSize
        commitMove(Array(selection), by: Point2(dx * step, dy * step))
    }

    public func commitForm(_ geometry: FormGeometry) {
        guard isEditable else { return }
        guard !selection.isEmpty else {
            report(DrillError("Select performers first, then draw the \(geometry.kindName.lowercased())."))
            return
        }
        let members = Array(selection)
        let set = currentSetID
        buildArrangement { try $0.makeForm(geometry, members: members, at: set) }
        // Back to Select so the next click picks performers instead of drawing again.
        tool = .select
    }

    /// Performers without a position on the current set.
    public var unplacedCount: Int {
        let formation = show.formation(currentSetID)
        return show.performers.filter { formation[$0.id] == .unresolved }.count
    }

    public func placeSelection(in shape: QuickShape) {
        guard isEditable else {
            statusMessage = "Select a set to arrange performers."
            return
        }
        let members = Array(selection), set = currentSetID, spacing = shapeSpacingSteps
        buildArrangement { try $0.makeQuickShape(shape, members: members, at: set, spacingSteps: spacing) }
        tool = .select
    }

    /// Spells the text box's text with the selection, centered where they stand.
    public func placeSelectionInText() {
        guard isEditable else {
            statusMessage = "Select a set to arrange performers."
            return
        }
        let members = Array(selection), set = currentSetID, spacing = shapeSpacingSteps, text = shapeText
        buildArrangement { try $0.makeQuickText(text, members: members, at: set, spacingSteps: spacing) }
        tool = .select
    }

    /// The Text tool: spells the text along the dragged baseline with the selection.
    public func commitText(from start: Point2, to end: Point2) {
        guard isEditable else { return }
        guard !selection.isEmpty else {
            report(DrillError("Select performers first, then drag on the field to spell the text."))
            return
        }
        do {
            let text = try TextShape.validated(shapeText)
            let members = Array(selection), set = currentSetID, shape = TextShape(text, start: start, end: end)
            buildArrangement { try $0.makeDrawnSet([.text(shape)], members: members, at: set, name: "Spell \(text)") }
            tool = .select
        } catch {
            report(error)
        }
    }

    public func placeUnplaced() {
        guard isEditable else {
            statusMessage = "Select a set to place performers."
            return
        }
        let set = currentSetID, spacing = shapeSpacingSteps
        buildArrangement({ try $0.makePlaceUnplaced(at: set, spacingSteps: spacing) }) { editor in
            editor.requestCanvas(.fitField)
        }
    }

    // MARK: Arrangement jobs

    /// Builds from a value snapshot away from the frontend's thread. Only a current, completed
    /// result may enter the document's normal atomic command/undo pipeline.
    public func buildArrangement(_ build: @escaping @Sendable (Show) throws -> DrillCommand,
                                 completion: @escaping (EditorController) -> Void = { _ in }) {
        guard isEditable else { return }
        pendingJob?.cancel()
        let job = ArrangementJob(snapshot: show, startingRevision: session.revision, setID: currentSetID, members: selection,
                                 build: build, completion: completion)
        pendingJob = job
        isArranging = true
        jobRunner?(job)
    }

    /// Applies a finished job if it is still the current one and nothing it started from changed.
    public func finish(_ job: ArrangementJob) {
        guard pendingJob === job else { return }
        pendingJob = nil
        isArranging = false
        guard !job.isCancelled, let result = job.result else { return }
        switch result {
        case .success(let command):
            guard session.revision == job.startingRevision, currentSetID == job.setID, selection == job.members, isEditable else { return }
            if perform(command) { job.completion(self) }
        case .failure(let error):
            report(error)
        }
    }

    public func cancelArrangement() {
        guard isArranging else { return }
        pendingJob?.cancel()
        pendingJob = nil
        isArranging = false
    }

    // MARK: Draw Next Set

    /// Adds a set after the current one and starts drawing its shapes. The set
    /// copies the current formation, so anyone left out of the route stays put.
    public func drawNextSet(counts: Int = 16) {
        guard !deferDraftExit({ [weak self] in self?.drawNextSet(counts: counts) }) else { return }
        guard isEditable else {
            statusMessage = "Select a set to draw the next one after it."
            return
        }
        let id = SetID()
        perform { try self.show.makeCreateSet(after: self.currentSetID, counts: counts, newSetID: id) }
        guard let set = show.set(id) else { return }
        selectSet(id)
        selection = []
        focusedNoteID = nil
        tool = .select
        draft = SetDraft(setID: id, sections: Set(show.sections.map(\.id)))
        statusMessage = "Draw the shapes for set \(set.label), then choose Auto Route."
    }

    /// Performers in the draft's chosen sections, in roster order.
    public var draftMembers: [PerformerID] {
        guard let draft else { return [] }
        return show.performers.filter { draft.sections.contains($0.sectionID) }.map(\.id)
    }

    public func addDraftShape(_ shape: DrawnShape) {
        guard draft != nil else { return }
        do {
            var shape = shape
            if case .text(var text) = shape {
                text.text = try TextShape.validated(text.text)
                shape = .text(text)
            }
            try shape.validate()
            editDraftShapes { $0.append(shape) }
        } catch {
            report(error)
        }
    }

    public func removeLastDraftShape() {
        guard draft?.shapes.isEmpty == false else { return }
        editDraftShapes { $0.removeLast() }
    }

    public func clearDraftShapes() { editDraftShapes { $0.removeAll() } }

    private func editDraftShapes(_ edit: (inout [DrawnShape]) -> Void) {
        guard var draft else { return }
        let before = draft.shapes
        edit(&draft.shapes)
        guard draft.shapes != before else { return }
        draft.undoShapes.append(before)
        draft.redoShapes = []
        self.draft = draft
    }

    public func toggleDraftSection(_ id: SectionID) {
        guard let draft else { return }
        if draft.sections.contains(id) { self.draft?.sections.remove(id) } else { self.draft?.sections.insert(id) }
    }

    /// Where the chosen performers would stand, or why the shapes cannot hold them.
    public var draftPreview: Result<[Point2], DrillError> {
        guard let draft, !draft.shapes.isEmpty else { return .success([]) }
        let members = draftMembers
        if let cached = draftPreviewCache, cached.revision == session.revision, cached.shapes == draft.shapes, cached.members == members {
            return cached.result
        }
        let result: Result<[Point2], DrillError>
        do {
            result = .success(try show.drawnTargets(draft.shapes, count: members.count).flatMap { $0 })
        } catch let error as DrillError {
            result = .failure(error)
        } catch {
            result = .failure(DrillError("\(error)"))
        }
        draftPreviewCache = (session.revision, draft.shapes, members, result)
        return result
    }

    /// Fills the drawn shapes with the chosen sections using the usual shortest-move
    /// assignment, as one undoable change. Everyone else stands where they were.
    public func autoRouteDraft() {
        guard let draft, draft.setID == currentSetID else { return }
        guard !draft.shapes.isEmpty else {
            report(DrillError("Draw at least one shape first."))
            return
        }
        if case .failure(let error) = draftPreview {
            report(error)
            return
        }
        let members = draftMembers, shapes = draft.shapes, set = draft.setID
        buildArrangement({ try $0.makeDrawnSet(shapes, members: members, at: set, holdOthers: true) }) { editor in
            editor.draft?.routed = true
            editor.draft?.routedShapes = shapes
            editor.draft?.routedSections = editor.draft?.sections
            let plural = shapes.count == 1 ? "" : "s"
            editor.statusMessage = "Routed \(members.count) performers into \(shapes.count) shape\(plural). Change the shapes and route again, or choose Done."
        }
    }

    /// Defers actions which would lose an unrouted drawing until the user chooses.
    /// Returns true when the caller must stop and wait for the confirmation.
    @discardableResult
    public func deferDraftExit(_ action: @escaping () -> Void) -> Bool {
        guard let draft else { return false }
        if draft.hasPendingChanges || isArranging {
            pendingDraftExit = action
            showsDraftExitConfirmation = true
            changed(.draft)
            return true
        }
        self.draft = nil
        return false
    }

    public func cancelDraftExit() {
        pendingDraftExit = nil
        showsDraftExitConfirmation = false
        changed(.draft)
    }

    public func confirmDraftExit() {
        let action = pendingDraftExit
        pendingDraftExit = nil
        showsDraftExitConfirmation = false
        cancelArrangement()
        draft = nil
        statusMessage = nil
        changed(.draft)
        action?()
    }

    public func finishDraft() {
        guard !deferDraftExit({ [weak self] in self?.finishDraft() }) else { return }
        draft = nil
        statusMessage = nil
    }

    // MARK: Forms

    public func commitHandle(_ formID: FormID, geometry: FormGeometry) {
        guard isEditable else { return }
        perform(.updateFormGeometry(formID, geometry))
    }

    public func resizeCircle(_ formID: FormID, diameterSteps: Double) {
        guard diameterSteps.isFinite, diameterSteps > 0 else {
            statusMessage = "Diameter must be more than zero steps."
            return
        }
        guard let form = show.form(formID), case .circle(let center, _) = form.geometry else { return }
        commitHandle(formID, geometry: .circle(center: center, radius: diameterSteps * show.field.stepSize / 2))
    }

    public func spaceCircle(_ formID: FormID, spacingSteps: Double) {
        guard spacingSteps.isFinite, spacingSteps > 0 else {
            statusMessage = "Spacing must be more than zero steps."
            return
        }
        guard let form = show.form(formID), case .circle(let center, _) = form.geometry else { return }
        let radius = FormGeometry.circleRadius(spacing: spacingSteps * show.field.stepSize, count: form.members.count)
        commitHandle(formID, geometry: .circle(center: center, radius: radius))
    }

    public func reverseForm(_ formID: FormID) {
        guard let form = show.form(formID) else { return }
        perform(.updateFormMembers(formID, form.members.reversed()))
    }

    public func detachForm(_ formID: FormID) { perform(.detachForm(formID)) }

    // MARK: Paths

    /// The move into the current set, which paths edit; nil on the preset.
    public var currentMove: (transition: Transition, from: ArrivalSet, counts: Rational)? { try? show.move(into: currentSetID) }

    public func commitWaypointMove(_ id: PerformerID, segment: Int, to point: Point2) {
        guard isEditable else { return }
        perform { try self.show.makeMoveWaypoint(into: self.currentSetID, performer: id, segment: segment, to: point) }
    }

    public func commitWaypointInsert(_ id: PerformerID, atCount count: Rational, at point: Point2) {
        guard isEditable else { return }
        perform { try self.show.makeInsertWaypoint(into: self.currentSetID, performer: id, atCount: count, at: point) }
    }

    public func deleteWaypoint(_ id: PerformerID, segment: Int) {
        guard isEditable else { return }
        perform { try self.show.makeDeleteWaypoint(into: self.currentSetID, performer: id, segment: segment) }
    }

    /// Bends a leg into an arc; within a quarter step of straight it snaps back to a line.
    public func commitCurveLeg(_ id: PerformerID, segment: Int, sagitta: Double, snaps: Bool) {
        guard isEditable else { return }
        let snap = snaps ? show.field.stepSize / 4 : 0
        perform { try self.show.makeCurveLeg(into: self.currentSetID, performer: id, segment: segment, sagitta: sagitta, snap: snap) }
    }

    /// "Start late by n counts" (start) and "Arrive early by n counts" (end) for the selection; nil keeps that hold.
    public func setHolds(start: Rational?, end: Rational?) {
        guard isEditable else { return }
        perform { try self.show.makeHoldPhases(into: self.currentSetID, performers: Array(self.selection), startHold: start, endHold: end) }
    }

    public func evenPaceSelection() {
        guard isEditable else { return }
        perform { try self.show.makeEvenPace(into: self.currentSetID, performers: Array(self.selection)) }
    }

    public func straightenSelection() {
        guard isEditable else { return }
        perform { try self.show.makeStraighten(into: self.currentSetID, performers: Array(self.selection)) }
    }

    public func setCoordinate(_ id: PerformerID, x: Double, y: Double) {
        perform { try self.show.makeSetCoordinate(id, at: self.currentSetID, x: x, y: y) }
    }

    public func setPlacementUnresolved(_ ids: [PerformerID]) {
        perform(.setPlacements(currentSetID, Dictionary(uniqueKeysWithValues: ids.map { ($0, Placement.unresolved) })))
    }
}

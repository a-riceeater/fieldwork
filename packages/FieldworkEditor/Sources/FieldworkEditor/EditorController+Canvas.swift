import Foundation
import DrillTiming
import DrillCore

extension EditorController {
    /// Builds the immutable canvas snapshot: the current set when editing, or the
    /// evaluated frame at the playhead while playing or scrubbing between sets.
    public func canvasState(at seconds: Double? = nil) -> CanvasState {
        let show = self.show
        let sections = Dictionary(uniqueKeysWithValues: show.sections.map { ($0.id, $0) })
        var dots: [CanvasDot] = []
        var caption = ""
        let map = self.map
        func symbol(_ performer: Performer, _ section: DrillCore.Section?) -> PerformerSymbol {
            circlesOnly ? .circle : (performer.symbol ?? section?.symbol ?? .circle)
        }
        if isEditable || evaluator == nil {
            let formation = show.formation(currentSetID)
            for performer in show.performers {
                guard let p = formation[performer.id].position else { continue }
                let section = sections[performer.sectionID]
                dots.append(CanvasDot(id: performer.id, label: performer.label, point: p.point, colorIndex: section?.colorIndex ?? 0,
                                      symbol: symbol(performer, section), selected: selection.contains(performer.id)))
            }
            if let set = currentSet {
                let music = (try? map?.musicalPosition(at: set.cursor).label) ?? ""
                caption = "Set \(set.label) · \(music)"
                if readOnlyReason != nil { caption += " · read-only" }
            }
        } else if let evaluator {
            let scene = evaluator.evaluate(audioTime: seconds ?? playheadSeconds)
            // SceneEvaluator preserves roster order, including unresolved and inactive entries.
            dots.reserveCapacity(show.performers.count)
            for (p, performer) in zip(scene.performers, show.performers) where p.state == .placed {
                let section = sections[performer.sectionID]
                dots.append(CanvasDot(id: p.id, label: performer.label, point: Point2(p.x, p.y), colorIndex: section?.colorIndex ?? 0,
                                      symbol: symbol(performer, section), selected: selection.contains(p.id)))
            }
            caption = moveCountLabel(atPulse: scene.pulse, places: 1)
            if !isPlaying { caption += " · select a set to edit" }
        }

        var forms: [CanvasForm] = []
        var groups: [PerformerID: Set<PerformerID>] = [:]
        var paths: [CanvasPath] = []
        if isEditable {
            for form in show.forms(on: currentSetID) {
                let members = Set(form.members)
                for id in members { groups[id] = members }
                if !selection.isDisjoint(with: members) { forms.append(CanvasForm(id: form.id, geometry: form.geometry, members: members)) }
            }
            if show.previousSet(before: currentSetID) != nil {
                let shown = showsAllPaths ? show.performers.map(\.id) : show.performers.map(\.id).filter(selection.contains)
                // Analysis runs only when there is a path to flag.
                let flagged: Set<PerformerID> = shown.isEmpty ? [] : Set(analysisIssues.filter {
                    $0.setID == currentSetID && ($0.kind == .largeStride || $0.kind == .closePass)
                }.flatMap(\.performers))
                for id in shown {
                    guard let route = try? show.route(into: currentSetID, performer: id) else { continue }
                    // Someone standing still all move has nothing to draw.
                    guard route.segments.contains(where: { !$0.isHold }), route.start.distance(to: route.end) > 1e-6 || route.segments.count > 1 else { continue }
                    paths.append(CanvasPath(id: id, start: route.start, segments: route.segments, editable: selection == [id], flagged: flagged.contains(id)))
                }
            }
        }
        // Draw Next Set: the previous set shows faintly behind the drawn shapes, and the
        // new set's performers (a copy of the previous set) stay hidden until routed.
        var ghosts: [CanvasDot] = []
        var canvasDraft: CanvasDraft?
        // Arranging is not editable, but the drawing stays up while Auto Route works.
        if readOnlyReason == nil, !isPlaying, !isBetweenSets, let draft, draft.setID == currentSetID {
            if !draft.routed { dots = [] }
            if draft.showsPreviousSet, let previous = show.previousSet(before: currentSetID) {
                let formation = show.formation(previous.id)
                for performer in show.performers {
                    guard let p = formation[performer.id].position else { continue }
                    let section = sections[performer.sectionID]
                    ghosts.append(CanvasDot(id: performer.id, label: performer.label, point: p.point, colorIndex: section?.colorIndex ?? 0,
                                            symbol: symbol(performer, section), selected: false))
                }
            }
            canvasDraft = CanvasDraft(shapes: draft.shapes, tool: draft.tool, preview: (try? draftPreview.get()) ?? [], routed: draft.routed, memberCount: draftMembers.count)
            if let set = currentSet { caption = "Drawing set \(set.label) · \(draftMembers.count) performers" }
        }
        var notes: [CanvasNote] = []
        if showsFieldNotes {
            let focused = focusedNote?.id
            notes = show.fieldNotes(on: currentSetID).map { note in
                let text = noteDraft?.id == note.id ? noteDraft!.text : note.text
                return CanvasNote(id: note.id, text: text, position: note.position, focused: note.id == focused)
            }
        }
        return CanvasState(field: show.field, dots: dots, notes: notes, forms: forms, groups: groups, paths: paths, editable: isEditable, tool: tool,
                           snapEnabled: snapEnabled, snapSteps: snapSteps, axisLock: axisLock, caption: caption, fieldStyle: fieldStyle, alwaysShowLabels: alwaysShowLabels, labelPlacement: labelPlacement,
                           ghosts: ghosts, draft: canvasDraft, text: shapeText)
    }
}

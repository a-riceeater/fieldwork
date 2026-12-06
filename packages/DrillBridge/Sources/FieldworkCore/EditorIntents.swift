import Foundation
import DrillTiming
import DrillCore
import DrillDocument
import FieldworkEditor

// The JSON intents and state parts of ABI v2. Sets, performers and sections are addressed by their
// index (sets within the movement, performers and sections in roster order), as the frontend lists them.

private func value<T>(_ intent: [String: Any], _ key: String, as type: T.Type = T.self) throws -> T {
    if T.self == Double.self, let number = intent[key] as? NSNumber { return number.doubleValue as! T }
    if T.self == Int.self, let number = intent[key] as? NSNumber { return number.intValue as! T }
    guard let typed = intent[key] as? T else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "Missing or invalid \(key).") }
    return typed
}

private func choice<E: RawRepresentable>(_ intent: [String: Any], _ key: String, _ type: E.Type) throws -> E where E.RawValue == String {
    guard let raw = intent[key] as? String, let parsed = E(rawValue: raw) else {
        throw BridgeFailure(status: FWStatus.invalidArgument, message: "Invalid \(key).")
    }
    return parsed
}

private func null<T>(_ value: T?) -> Any { value.map { $0 as Any } ?? NSNull() }

extension BridgeEditor {
    /// Applies one intent. Refusals the editor reports itself (read-only, conflicts, bad input) arrive
    /// through the status and alert parts, like on the Mac; only malformed intents fail here.
    func apply(_ type: String, _ intent: [String: Any]) throws -> [String: Any] {
        let e = editor
        switch type {
        // Document
        case "undo": e.undo()
        case "redo": e.redo()
        case "renameShow": e.perform(.renameShow(try value(intent, "title", as: String.self)))
        case "documentFile": setDocumentFile(try value(intent, "path", as: String.self))
        case "dismissRecovered": e.recoveredBanner = nil
        case "markSaved": markSaved()

        // Sets
        case "selectSet": e.selectSet(try setID(try value(intent, "index", as: Int.self)))
        case "stepSet": e.stepSet(try value(intent, "delta", as: Int.self))
        case "addSet": e.addSet(counts: (intent["counts"] as? Int) ?? 16)
        case "deleteSet": e.deleteCurrentSet()
        case "setMoveCounts": e.setMoveCounts(try value(intent, "counts", as: Int.self))
        case "splitMoveAtPlayhead": e.splitMoveAtPlayhead()
        case "splitMove": e.splitMove(into: e.currentSetID, atCount: try value(intent, "count", as: Int.self))
        case "addNote": e.addNote()
        case "renameSet": e.renameCurrentSet(try value(intent, "label", as: String.self))
        case "setMarkers":
            e.setCurrentSetMarkers(rehearsalMark: intent["rehearsalMark"] as? String ?? e.currentSet?.rehearsalMark ?? "",
                                   measureMarker: intent["measureMarker"] as? String ?? e.currentSet?.measureMarker ?? "")
        case "setMoveTempo": e.setTempoForCurrentMove(bpm: try value(intent, "bpm", as: Double.self))
        case "setHolds":
            e.setHolds(start: (intent["start"] as? NSNumber).map { Rational($0.intValue) },
                       end: (intent["end"] as? NSNumber).map { Rational($0.intValue) })

        // Selection
        case "select": e.canvasSelect(Set(try performerIDs(intent["performers"])), additive: intent["additive"] as? Bool ?? false)
        case "selectAll": e.selectAll()
        case "clearSelection": e.canvasClearSelection()
        case "selectSection": e.selectSection(try sectionID(intent["section"]))

        // Placement and paths
        case "nudge": e.nudge(dx: try value(intent, "dx", as: Double.self), dy: try value(intent, "dy", as: Double.self))
        case "setCoordinate":
            guard let id = try performerIDs([try value(intent, "performer", as: Int.self)]).first else { break }
            e.setCoordinate(id, x: try value(intent, "x", as: Double.self), y: try value(intent, "y", as: Double.self))
        case "placeSelection": e.placeSelection(in: try choice(intent, "shape", QuickShape.self))
        case "placeSelectionInText": e.placeSelectionInText()
        case "placeUnplaced": e.placeUnplaced()
        case "setUnresolved": e.setPlacementUnresolved(try performerIDs(intent["performers"]))
        case "evenPace": e.evenPaceSelection()
        case "straighten": e.straightenSelection()
        case "cancelArrangement": e.cancelArrangement()

        // Roster
        case "addSection":
            e.addSection(name: try value(intent, "name", as: String.self), prefix: intent["prefix"] as? String ?? "",
                         count: try value(intent, "count", as: Int.self),
                         symbol: (intent["symbol"] as? String).flatMap(PerformerSymbol.init(rawValue:)) ?? .circle)
        case "setSectionPrefix": e.setSectionPrefix(try sectionID(intent["section"]), prefix: try value(intent, "prefix", as: String.self))
        case "setSectionSymbol": e.setSectionSymbol(try sectionID(intent["section"]), symbol: try choice(intent, "symbol", PerformerSymbol.self))
        case "setSymbol":
            e.setSymbol(try performerIDs(intent["performers"]), symbol: (intent["symbol"] as? String).flatMap(PerformerSymbol.init(rawValue:)))

        // Tools and view preferences
        case "tool": e.tool = try choice(intent, "tool", EditorTool.self)
        case "snap":
            if let enabled = intent["enabled"] as? Bool { e.snapEnabled = enabled }
            if let steps = intent["steps"] as? NSNumber, steps.doubleValue > 0 { e.snapSteps = steps.doubleValue }
        case "axisLock": e.axisLock = try choice(intent, "axis", AxisLock.self)
        case "shapeSpacing": e.shapeSpacingSteps = max(0.25, try value(intent, "steps", as: Double.self))
        case "shapeText": e.shapeText = try value(intent, "text", as: String.self)
        case "preference":
            let on = try value(intent, "value", as: Bool.self)
            switch try value(intent, "key", as: String.self) {
            case "wholeCountsOnly": e.wholeCountsOnly = on
            case "circlesOnly": e.circlesOnly = on
            case "alwaysShowLabels": e.alwaysShowLabels = on
            case "showsAllPaths": e.showsAllPaths = on
            default: throw BridgeFailure(status: FWStatus.invalidArgument, message: "Unknown preference.")
            }
        case "fieldStyle": e.fieldStyle = try choice(intent, "style", FieldStyle.self)
        case "labelPlacement": e.labelPlacement = try choice(intent, "placement", PerformerLabelPlacement.self)
        case "focusCanvas": e.focusesCanvas = intent["focused"] as? Bool ?? true

        // Timing
        case "projectSettings":
            e.applyProjectSettings(preset: try choice(intent, "preset", Field.Preset.self),
                                   length: (intent["length"] as? Double) ?? e.show.field.length,
                                   width: (intent["width"] as? Double) ?? e.show.field.width,
                                   countingMode: try choice(intent, "countingMode", CountingMode.self))
        case "countingMode": e.setCountingMode(try choice(intent, "mode", CountingMode.self))
        case "countsOnly": e.countsOnly()
        case "fitMode": e.setFitMode(try choice(intent, "mode", FitMode.self))
        case "configureTimeline":
            e.configureTimeline(numerator: try value(intent, "numerator", as: Int.self), denominator: try value(intent, "denominator", as: Int.self),
                                bpm: try value(intent, "bpm", as: Double.self),
                                pulse: [1: NoteValue.dottedQuarter, 2: NoteValue.eighth][(intent["pulse"] as? NSNumber)?.intValue ?? 0],
                                measures: try value(intent, "measures", as: Int.self))
        case "alignSelectedSetHere": e.alignSelectedSetHere()
        case "alignOpeningSet": e.alignOpeningSet(atSeconds: try value(intent, "seconds", as: Double.self))
        // Pins are indices into the document part's "anchors" (the pins on the movement's audio).
        case "moveAnchor": e.moveAnchor(try anchorID(intent["anchor"]), toSeconds: try value(intent, "seconds", as: Double.self))
        case "removeAnchor": e.removeAnchor(try anchorID(intent["anchor"]))
        case "alignHere": e.alignHere(measure: try value(intent, "measure", as: Int.self), beat: try value(intent, "beat", as: Int.self))
        case "resolveConflict":
            guard let conflict = e.conflict else { break }
            let index = try value(intent, "option", as: Int.self)
            e.resolveConflict(conflict.conflict.options.indices.contains(index) ? conflict.conflict.options[index] : .cancel)

        // Playback
        case "play": e.play()
        case "pause": e.pause()
        case "togglePlay": e.togglePlay()
        case "seek": e.seek(to: try value(intent, "seconds", as: Double.self))
        case "rate": e.playbackRate = min(max(try value(intent, "rate", as: Double.self), 0.25), 2)

        // Draw Next Set
        case "drawNextSet": e.drawNextSet(counts: (intent["counts"] as? Int) ?? 16)
        case "drawTool": e.draft?.tool = try choice(intent, "tool", DrawTool.self)
        case "toggleDraftSection": e.toggleDraftSection(try sectionID(intent["section"]))
        case "draftEveryone": e.draft?.sections = Set(e.show.sections.map(\.id))
        case "draftPreviousSet": e.draft?.showsPreviousSet = intent["on"] as? Bool ?? true
        case "removeLastDraftShape": e.removeLastDraftShape()
        case "clearDraftShapes": e.clearDraftShapes()
        case "autoRouteDraft": e.autoRouteDraft()
        case "finishDraft": e.finishDraft()
        case "cancelDraftExit": e.cancelDraftExit()
        case "confirmDraftExit": e.confirmDraftExit()

        // Messages and the tour
        case "dismissAlert": e.alert = nil
        case "showAlert": e.alert = EditorAlert(title: try value(intent, "title", as: String.self), message: try value(intent, "message", as: String.self))
        case "dismissStatus": e.statusMessage = nil
        // A failure the frontend met (decoding, writing a file), shown and announced like the editor's own.
        case "report": e.report(DrillError(try value(intent, "message", as: String.self)))
        case "tourBack": e.tourBack()
        case "tourSkip": e.tourSkip()
        case "tourDismiss": e.tourDismiss()
        case "restartTour": e.restartTour()
        case "tourEvent": e.handleTour(try value(intent, "event", as: String.self))

        default:
            guard try applyContextIntent(type, intent) else {
                throw BridgeFailure(status: FWStatus.invalidArgument, message: "Unknown intent \(type).")
            }
        }
        return ["revision": e.revision]
    }

    /// The requested state parts, keyed by part name.
    func state(_ parts: UInt32) throws -> [String: Any] {
        syncCore()
        let e = editor
        var out: [String: Any] = [:]
        if parts & FWPart.document != 0 {
            var document = try core.previewInfo()
            let countsOnly = e.show.countingMode == .counts
            if var sets = document["sets"] as? [[String: Any]], let map = e.map {
                for (i, set) in e.setsInMovement.enumerated() where i < sets.count {
                    let counts = (try? e.show.moveCounts(into: set.id, map: map)) ?? .zero
                    sets[i]["detail"] = EditorController.setDetail(isPreset: i == 0, counts: counts, music: e.show.measureLabel(for: set, map: map),
                                                                   arrivalCount: e.show.cumulativeCount(of: set, map: map), countsOnly: countsOnly)
                }
                document["sets"] = sets
            }
            document["dirty"] = e.session.isDirty
            document["fitMode"] = e.movement.timing.fitMode.rawValue
            out["document"] = document
        }
        if parts & FWPart.inspector != 0 {
            let order = Dictionary(uniqueKeysWithValues: e.show.performers.enumerated().map { ($1.id, $0) })
            var inspector: [String: Any] = [
                "currentSet": setIndex(e.currentSetID),
                "alignSet": setIndex(e.alignSetID),
                "selection": e.selection.compactMap { order[$0] }.sorted(),
                "editable": e.isEditable,
                "readOnly": null(e.readOnlyReason),
                "unplaced": e.unplacedCount,
                "playheadSplit": e.playheadSplit.map { ["set": setIndex($0.setID), "count": $0.count] as [String: Any] } ?? NSNull(),
            ]
            if let set = e.currentSet {
                var row: [String: Any] = ["label": set.label, "rehearsalMark": set.rehearsalMark, "measureMarker": set.measureMarker]
                if let move = e.currentMove { row["moveCounts"] = move.counts.doubleValue }
                if let tempo = e.currentMoveTempo { row["tempoLow"] = tempo.lowerBound; row["tempoHigh"] = tempo.upperBound }
                inspector["set"] = row
            }
            if let draft = e.draft {
                let sectionIndex = Dictionary(uniqueKeysWithValues: e.show.sections.enumerated().map { ($1.id, $0) })
                inspector["draft"] = ["set": setIndex(draft.setID), "tool": draft.tool.rawValue, "shapes": draft.shapes.count,
                                      "sections": draft.sections.compactMap { sectionIndex[$0] }.sorted(), "members": e.draftMembers.count,
                                      "routed": draft.routed, "showsPreviousSet": draft.showsPreviousSet,
                                      "problem": { if case .failure(let error) = e.draftPreview { return error.message as Any } else { return NSNull() } }(),
                                      "canRoute": e.isEditable && !draft.shapes.isEmpty && !e.draftMembers.isEmpty && (try? e.draftPreview.get()) != nil,
                                      "others": e.show.performers.count - e.draftMembers.count] as [String: Any]
            }
            out["inspector"] = inspector
        }
        if parts & FWPart.status != 0 {
            out["status"] = ["message": null(e.statusMessage), "audio": e.audioStatus, "arranging": e.isArranging,
                             "revision": e.revision, "dirty": e.session.isDirty, "recovered": null(e.recoveredBanner),
                             "readOnly": null(e.readOnlyReason), "title": e.show.title, "journal": journal != nil] as [String: Any]
        }
        if parts & FWPart.toolbar != 0 {
            out["toolbar"] = [
                "tool": e.tool.rawValue, "snapEnabled": e.snapEnabled, "snapSteps": e.snapSteps, "axisLock": e.axisLock.rawValue,
                "shapeSpacingSteps": e.shapeSpacingSteps, "shapeText": e.shapeText,
                "wholeCountsOnly": e.wholeCountsOnly, "circlesOnly": e.circlesOnly, "alwaysShowLabels": e.alwaysShowLabels,
                "showsAllPaths": e.showsAllPaths, "fieldStyle": e.fieldStyle.rawValue, "labelPlacement": e.labelPlacement.rawValue,
                "canUndo": e.canUndo, "canRedo": e.canRedo, "undoName": null(e.undoName), "redoName": null(e.redoName),
                "editable": e.isEditable, "drafting": e.draft != nil, "focusesCanvas": e.focusesCanvas,
            ] as [String: Any]
        }
        if parts & FWPart.alerts != 0 {
            var alerts: [String: Any] = ["draftExit": e.showsDraftExitConfirmation]
            alerts["alert"] = e.alert.map { ["title": $0.title, "message": $0.message] } ?? NSNull()
            alerts["conflict"] = e.conflict.map { pending -> [String: Any] in
                ["message": pending.conflict.message,
                 "options": pending.conflict.options.map { option -> String in
                     switch option {
                     case .replaceAnchor(let id): return "Replace pin \(pending.anchorLabels[id] ?? "")".trimmingCharacters(in: .whitespaces)
                     case .releaseAnchor(let id): return "Release pin \(pending.anchorLabels[id] ?? "")".trimmingCharacters(in: .whitespaces)
                     case .fitBetweenAnchors: return "Fit the interval between pins (keep both pins)"
                     case .cancel: return "Cancel"
                     }
                 }]
            } ?? NSNull()
            out["alerts"] = alerts
        }
        if parts & FWPart.tour != 0 {
            let tour = e.tour
            out["tour"] = ["active": tour.isActive, "canGoBack": tour.canGoBack, "index": tour.progress.stepIndex, "count": tour.steps.count,
                           "step": tour.currentStep.map { ["id": $0.id, "target": $0.targetID, "title": $0.title, "body": $0.body, "fallback": $0.fallback] } ?? NSNull()] as [String: Any]
        }
        if parts & FWPart.context != 0 { out["context"] = contextState() }
        if parts & FWPart.playback != 0 {
            out["playback"] = ["playing": e.isPlaying, "seconds": e.playheadSeconds, "pulse": e.currentPulse, "rate": e.playbackRate,
                               "betweenSets": e.isBetweenSets, "duration": e.timelineDuration] as [String: Any]
        }
        if parts & FWPart.preferences != 0 {
            out["preferences"] = preferences.jsonValues
        }
        return out
    }
}

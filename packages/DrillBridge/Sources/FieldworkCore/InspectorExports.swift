import Foundation
import DrillTiming
import DrillCore
import FieldworkEditor

// The inspector's contexts over ABI v2 (FW_PART_CONTEXT): what the Mac's NoteInspector,
// PerformerInspector, GroupInspector, FormInspector, PathInspector, TimingInspector and
// IssuesInspector read from the editor, computed here so both inspectors show the same facts.
// Forms are addressed by their index among the current set's forms.

extension FWPart {
    static let context: UInt32 = 256
}

private func decimal(_ value: Double, _ places: Int) -> String { TimeFormat.decimal(value, places: places) }
private func counts(_ value: Rational) -> String { decimal(value.doubleValue, value.isInteger ? 0 : 2) }

extension BridgeEditor {
    func contextState() -> [String: Any] {
        let e = editor
        let show = e.show
        let order = Dictionary(uniqueKeysWithValues: show.performers.enumerated().map { ($1.id, $0) })
        let step = show.field.stepSize
        let formation = show.formation(e.currentSetID)
        var out: [String: Any] = [:]

        if let note = e.focusedNote {
            out["note"] = ["text": note.text, "maxLength": FieldNote.maxLength]
        }

        // Symbols for one or more performers: their own choice when they agree, and the section's.
        func symbols(_ ids: [PerformerID]) -> [String: Any] {
            let performers = ids.compactMap(show.performer)
            let sections = Set(performers.map(\.sectionID))
            let choices = Set(performers.map { $0.symbol?.rawValue ?? "" })
            let section = sections.count == 1 ? sections.first.flatMap(show.section) : nil
            return ["symbol": choices.count == 1 ? (choices.first! as Any) : NSNull(),
                    "sectionSymbol": section?.symbol.rawValue ?? NSNull(), "colorIndex": section?.colorIndex ?? 0]
        }

        let ids = show.performers.map(\.id).filter(e.selection.contains)
        if ids.count == 1, let performer = show.performer(ids[0]) {
            var row: [String: Any] = ["label": performer.label, "section": show.section(performer.sectionID)?.name ?? "",
                                      "symbols": symbols(ids)]
            if let p = formation[performer.id].position {
                let describer = CoordinateDescriber(field: show.field)
                row["x"] = p.x
                row["y"] = p.y
                row["stepX"] = p.x / step
                row["stepY"] = p.y / step
                row["sideToSide"] = describer.sideToSide(p.x)
                row["frontToBack"] = describer.frontToBack(p.y)
            }
            out["performer"] = row
        } else if ids.count > 1 {
            let points = ids.compactMap { formation[$0].position?.point }
            var group: [String: Any] = ["count": ids.count, "unplaced": ids.count - points.count, "symbols": symbols(ids)]
            if !points.isEmpty {
                let bounds = Rect2(points: points)
                group["bounds"] = "Bounds \(decimal(bounds.width / step, 1)) × \(decimal(bounds.height / step, 1)) steps"
            }
            let inForm = show.forms(on: e.currentSetID).contains { !e.selection.isDisjoint(with: $0.members) }
            group["canEditCircle"] = !inForm && show.recoverCircle(members: ids, at: e.currentSetID) != nil
            out["group"] = group
        }

        if !ids.isEmpty {
            let all = show.forms(on: e.currentSetID)
            var forms: [[String: Any]] = []
            for (index, form) in all.enumerated() where !e.selection.isDisjoint(with: form.members) {
                var row: [String: Any] = ["index": index, "kind": form.geometry.kindName,
                                          "summary": "\(form.geometry.kindName) · \(form.members.count) performers · \(decimal(form.geometry.length / step, 1)) steps long",
                                          "whole": Set(form.members) == e.selection]
                switch form.geometry {
                case .circle(let center, let radius):
                    row["circle"] = ["diameter": 2 * radius / step, "centerX": center.x, "centerY": center.y,
                                     "spacing": form.members.count > 1 ? (form.geometry.neighborSpacing(count: form.members.count) / step as Any) : NSNull()]
                case .arc(_, _, let bulge):
                    row["bulge"] = bulge
                default:
                    break
                }
                forms.append(row)
            }
            out["forms"] = forms

            if let set = e.currentSet, let move = e.currentMove {
                let curved = ids.filter { move.transition.paths[$0] != nil }.count
                var path: [String: Any] = [
                    "title": "Move into Set \(set.label)",
                    "summary": "\(counts(move.counts)) counts · \(curved == 0 ? "straight" : "\(curved) of \(ids.count) on a path")",
                    "curved": curved, "maxHold": max(0, Int(move.counts.doubleValue.rounded(.up)) - 1), "startLate": 0, "arriveEarly": 0,
                ]
                if ids.count == 1 {
                    if let info = try? show.pathSegmentInfo(into: set.id, performer: ids[0]) {
                        path["segments"] = info.map { row -> String in
                            let span = "counts \(counts(row.startCount))–\(counts(row.startCount + row.counts))"
                            guard row.kind != "hold" else { return "\(row.index + 1). Hold · \(span)" }
                            let turn = row.sweep.map { " \(decimal(abs($0), 0))° \($0 > 0 ? "clockwise" : "counter-clockwise")" } ?? ""
                            let pace = row.stepsPerFiveYards.isFinite ? "\(decimal(row.stepsPerFiveYards, 1)) to 5" : "in place"
                            return "\(row.index + 1). \(row.kind == "arc" ? "Arc\(turn)" : "Line") · \(span) · \(decimal(row.length / step, 1)) steps · \(pace)"
                        }
                    }
                    if let route = try? show.route(into: e.currentSetID, performer: ids[0]) {
                        path["startLate"] = Int(route.segments.prefix { $0.isHold }.reduce(Rational.zero) { $0 + $1.counts }.floor)
                        path["arriveEarly"] = Int(route.segments.reversed().prefix { $0.isHold }.reduce(Rational.zero) { $0 + $1.counts }.floor)
                    }
                }
                out["path"] = path
            }
        }

        // Timing: what the Music and counts group offers for this movement.
        let timing = e.movement.timing
        var tempo: [String: Any] = ["measures": timing.measures.count, "anchors": timing.anchors.count,
                                    "configurable": e.setsInMovement.count == 1 && timing.anchors.isEmpty]
        if let first = timing.measures.first {
            tempo["numerator"] = first.meter.numerator
            tempo["denominator"] = first.meter.denominator
            tempo["meter"] = first.meter.description
            if let beat = timing.events.first(where: { $0.kind == .beat }), let bpm = timing.baselineTempo(of: beat) { tempo["bpm"] = bpm.rounded() }
        }
        out["timing"] = tempo

        out["unresolved"] = show.performers.filter { formation[$0.id] == .unresolved }.count
        // The roster: each section's symbol and who overrides it; who has no position at this set.
        out["sections"] = show.sections.map { section -> [String: Any] in
            ["symbol": section.symbol.rawValue,
             "custom": show.performers(in: section.id).filter { $0.symbol != nil }.compactMap { order[$0.id] }]
        }
        out["unplacedPerformers"] = show.performers.enumerated().filter { formation[$0.element.id].position == nil }.map(\.offset)
        out["issues"] = e.analysisIssues.prefix(40).enumerated().map { index, issue -> [String: Any] in
            ["index": index, "kind": issue.kind.rawValue, "title": issue.kind.title, "message": issue.message,
             "set": setIndex(issue.setID), "performers": issue.performers.compactMap { order[$0] }]
        }
        out["issueCount"] = e.analysisIssues.count
        out["stepSize"] = step
        return out
    }

    func form(_ intent: [String: Any]) throws -> Form {
        let forms = editor.show.forms(on: editor.currentSetID)
        guard let index = (intent["form"] as? NSNumber)?.intValue, forms.indices.contains(index) else {
            throw BridgeFailure(status: FWStatus.invalidArgument, message: "No form at that index.")
        }
        return forms[index]
    }

    /// Inspector intents; returns false for a type it does not know.
    func applyContextIntent(_ type: String, _ intent: [String: Any]) throws -> Bool {
        let e = editor
        func number(_ key: String) throws -> Double {
            guard let value = (intent[key] as? NSNumber)?.doubleValue, value.isFinite else {
                throw BridgeFailure(status: FWStatus.invalidArgument, message: "Missing or invalid \(key).")
            }
            return value
        }
        switch type {
        case "editNote", "noteDraft":
            guard let note = e.focusedNote, let text = intent["text"] as? String else {
                throw BridgeFailure(status: FWStatus.invalidArgument, message: "No note is focused.")
            }
            if type == "editNote" { e.editNote(note.id, text: text) } else {
                e.noteDraft = FieldNote(id: note.id, setID: note.setID, position: note.position, text: text)
            }
        case "deleteNote":
            if let note = e.focusedNote { e.deleteNote(note.id) }
        case "closeNote":
            e.focusedNoteID = nil
        case "editCircle":
            let ids = e.show.performers.map(\.id).filter(e.selection.contains)
            if let circle = e.show.recoverCircle(members: ids, at: e.currentSetID) { e.perform(.applyForm(circle)) }
        case "resizeCircle": e.resizeCircle(try form(intent).id, diameterSteps: try number("steps"))
        case "spaceCircle": e.spaceCircle(try form(intent).id, spacingSteps: try number("steps"))
        case "moveCircle":
            let form = try form(intent)
            guard case .circle(_, let radius) = form.geometry else { break }
            e.commitHandle(form.id, geometry: .circle(center: Point2(try number("x"), try number("y")), radius: radius))
        case "arcBulge":
            let form = try form(intent)
            guard case .arc(let start, let end, _) = form.geometry else { break }
            e.commitHandle(form.id, geometry: .arc(start: start, end: end, bulge: try number("bulge")))
        case "reverseForm": e.reverseForm(try form(intent).id)
        case "detachForm": e.detachForm(try form(intent).id)
        case "setTempoRange":
            e.setTempo(firstMeasure: Int(try number("first")), lastMeasure: Int(try number("last")), bpm: try number("bpm"))
        case "jumpToIssue":
            let issues = e.analysisIssues
            guard let index = (intent["index"] as? NSNumber)?.intValue, issues.indices.contains(index) else {
                throw BridgeFailure(status: FWStatus.invalidArgument, message: "No warning at that index.")
            }
            e.selectSet(issues[index].setID)
            e.selection = Set(issues[index].performers)
        default:
            return false
        }
        return true
    }
}

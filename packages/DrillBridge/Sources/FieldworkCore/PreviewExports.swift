import Foundation
import DrillTiming
import DrillCore

// W0 preview of the editor-level ABI (docs/WINDOWS_PLAN.md §5). The `fwx_` prefix marks these
// functions as unstable: they exist so the Qt prototypes can measure binary frames, cached
// evaluation and drag-through-the-bridge before ABI v2 is designed. They will be replaced by
// `fw_editor_*`, `fw_canvas_*` and `fw_timeline_*`, whose behavior moves into FieldworkEditor.

/// Selection and drag state for the preview canvas. Mirrors the Mac canvas rules in miniature:
/// click selects, extend toggles, dragging a selected dot previews and commits one translate.
struct PreviewInteraction {
    var currentSet = 0
    var selection: Set<PerformerID> = []
    var dragStart: Point2?
    var dragDelta = Point2(0, 0)
    var dragging = false
}

enum FWPreview {
    static let frameMagic: UInt32 = 0x3146_5746 // "FWF1"
    static let bufferTooSmall: Int32 = 6

    enum Phase: UInt32 { case down = 0, move = 1, up = 2, cancel = 3 }
    static let extendSelection: UInt32 = 1
    static let bypassSnap: UInt32 = 2

    static let changedDocument: UInt32 = 1
    static let changedSelection: UInt32 = 2
    static let changedPreview: UInt32 = 4

    static let placed: UInt8 = 1
    static let moving: UInt8 = 2
    static let selected: UInt8 = 4
}

/// Layout shared with `fwx_frame_header` in include/fieldwork_core.h (48 bytes).
struct FWXFrameHeader {
    var magic: UInt32
    var size: UInt32
    var performerCount: UInt32
    var setIndex: UInt32
    var revision: UInt64
    var pulse: Double
    var progress: Double
    var dragDX: Float
    var dragDY: Float
}

/// Layout shared with `fwx_frame_performer` (12 bytes).
struct FWXFramePerformer {
    var x: Float
    var y: Float
    var colorIndex: UInt16
    var symbol: UInt8
    var flags: UInt8
}

extension BridgeSession {
    var movementID: MovementID { session.show.movements[0].id }

    func evaluator() throws -> SceneEvaluator {
        if let cached = evaluatorCache, cached.revision == session.revision { return cached.evaluator }
        let evaluator = try SceneEvaluator(show: session.show, movementID: movementID, map: try session.timingMap(for: movementID))
        evaluatorCache = (session.revision, evaluator)
        return evaluator
    }

    /// Infrequent data for the prototype: field checkpoints, roster styling, sets and timing.
    func previewInfo() throws -> [String: Any] {
        let show = session.show
        let map = try session.timingMap(for: movementID)
        let evaluator = try self.evaluator()
        let sections = Dictionary(uniqueKeysWithValues: show.sections.map { ($0.id, $0) })
        let sectionIndex = Dictionary(uniqueKeysWithValues: show.sections.enumerated().map { ($1.id, $0) })
        let symbols = PerformerSymbol.allCases
        return [
            "title": show.title,
            "revision": session.revision,
            "undo": session.undoName ?? NSNull(),
            "redo": session.redoName ?? NSNull(),
            "field": [
                "name": show.field.name, "length": show.field.length, "width": show.field.width, "stepSize": show.field.stepSize,
                "sideLabels": show.field.sideLabels,
                "checkpoints": show.field.checkpoints.map { ["axis": $0.axis.rawValue, "position": $0.position, "label": $0.label, "prominence": $0.prominence.rawValue] },
            ],
            "sections": show.sections.map { ["name": $0.name, "prefix": $0.prefix, "colorIndex": $0.colorIndex] },
            "performers": show.performers.map { p -> [String: Any] in
                ["label": p.label, "section": sectionIndex[p.sectionID] ?? 0, "colorIndex": sections[p.sectionID]?.colorIndex ?? 0,
                 "symbol": symbols.firstIndex(of: show.symbol(for: p)) ?? 0]
            },
            "sets": try zip(evaluator.sets, evaluator.pulses).map { set, pulse -> [String: Any] in
                ["label": set.label, "pulse": pulse, "seconds": try map.audioTime(at: set.cursor)]
            },
            "totalPulses": map.totalPulses.doubleValue,
            "durationSeconds": try map.audioTime(at: map.endCursor),
        ]
    }

    /// Writes the evaluated scene at `pulse` into `buffer`; returns the bytes needed.
    func writeFrame(pulse: Double, into buffer: UnsafeMutableRawPointer?, capacity: Int) throws -> Int {
        let evaluator = try self.evaluator()
        let show = session.show
        let count = show.performers.count
        let size = MemoryLayout<FWXFrameHeader>.stride + count * MemoryLayout<FWXFramePerformer>.stride
        guard let buffer, capacity >= size else { return size }
        let scene = evaluator.evaluate(pulse: pulse)
        let sections = Dictionary(uniqueKeysWithValues: show.sections.map { ($0.id, $0.colorIndex) })
        let symbols = PerformerSymbol.allCases
        let drag = preview.dragging ? preview.dragDelta : Point2(0, 0)
        let header = FWXFrameHeader(magic: FWPreview.frameMagic, size: UInt32(size), performerCount: UInt32(count),
                                    setIndex: UInt32(scene.setIndex), revision: UInt64(session.revision),
                                    pulse: scene.pulse, progress: scene.progress, dragDX: Float(drag.x), dragDY: Float(drag.y))
        buffer.storeBytes(of: header, as: FWXFrameHeader.self)
        let rows = (buffer + MemoryLayout<FWXFrameHeader>.stride).bindMemory(to: FWXFramePerformer.self, capacity: count)
        // The evaluator keeps roster order, so row i is performer i.
        for (i, evaluated) in scene.performers.enumerated() where i < count {
            let performer = show.performers[i]
            var flags: UInt8 = 0
            var x = Float.nan, y = Float.nan
            if evaluated.state == .placed {
                flags |= FWPreview.placed
                x = Float(evaluated.x); y = Float(evaluated.y)
            }
            if evaluated.isMoving { flags |= FWPreview.moving }
            if preview.selection.contains(performer.id) { flags |= FWPreview.selected }
            rows[i] = FWXFramePerformer(x: x, y: y, colorIndex: UInt16(clamping: sections[performer.sectionID] ?? 0),
                                        symbol: UInt8(symbols.firstIndex(of: show.symbol(for: performer)) ?? 0), flags: flags)
        }
        return size
    }

    /// Selection and drag on the current set. Returns a change mask.
    func pointer(phase: FWPreview.Phase, at point: Point2, modifiers: UInt32, pickRadius: Double) throws -> UInt32 {
        let sets = session.show.sets(in: movementID)
        guard sets.indices.contains(preview.currentSet) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "No current set.") }
        let setID = sets[preview.currentSet].id
        switch phase {
        case .down:
            let formation = session.show.formation(setID)
            var hit: PerformerID?
            var best = pickRadius
            for performer in session.show.performers {
                guard let position = formation[performer.id].position else { continue }
                let d = (Point2(position.x, position.y) - point).length
                if d <= best { best = d; hit = performer.id }
            }
            let before = preview.selection
            if let hit {
                if modifiers & FWPreview.extendSelection != 0 {
                    if preview.selection.contains(hit) { preview.selection.remove(hit) } else { preview.selection.insert(hit) }
                } else if !preview.selection.contains(hit) {
                    preview.selection = [hit]
                }
                if preview.selection.contains(hit) { preview.dragStart = point }
            } else if modifiers & FWPreview.extendSelection == 0 {
                preview.selection = []
            }
            return before == preview.selection ? 0 : FWPreview.changedSelection
        case .move:
            guard let start = preview.dragStart else { return 0 }
            var delta = point - start
            if modifiers & FWPreview.bypassSnap == 0 {
                let step = session.show.field.stepSize
                delta = Point2((delta.x / step).rounded() * step, (delta.y / step).rounded() * step)
            }
            guard delta != preview.dragDelta || !preview.dragging else { return 0 }
            preview.dragDelta = delta
            preview.dragging = true
            return FWPreview.changedPreview
        case .up:
            defer { preview.dragStart = nil; preview.dragging = false; preview.dragDelta = Point2(0, 0) }
            guard preview.dragging, preview.dragDelta.length > 1e-9 else { return preview.dragging ? FWPreview.changedPreview : 0 }
            let ids = session.show.performers.map(\.id).filter(preview.selection.contains)
            try session.perform(try session.show.makeTranslate(ids, at: setID, by: preview.dragDelta))
            return FWPreview.changedDocument | FWPreview.changedPreview
        case .cancel:
            let wasDragging = preview.dragging
            preview.dragStart = nil; preview.dragging = false; preview.dragDelta = Point2(0, 0)
            return wasDragging ? FWPreview.changedPreview : 0
        }
    }
}

@c(fwx_session_create_fixture)
public func fwx_session_create_fixture(_ performers: Int32, _ sets: Int32, _ outHandle: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let outHandle, performers > 0, sets > 1 else { return FWStatus.invalidArgument }
    do {
        let show = try SampleShow.makeLarge(performers: Int(performers), sets: Int(sets))
        outHandle.pointee = BridgeRegistry.shared.insert(try BridgeSession(show: show))
        return FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

@c(fwx_session_info)
public func fwx_session_info(_ handle: UInt64, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                             _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    withSession(handle, outData, outLength) { try JSONSerialization.data(withJSONObject: try $0.previewInfo(), options: [.sortedKeys]) }
}

@c(fwx_scene_frame)
public func fwx_scene_frame(_ handle: UInt64, _ pulse: Double, _ buffer: UnsafeMutableRawPointer?, _ capacity: Int64,
                            _ outSize: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard pulse.isFinite, capacity >= 0 else { return FWStatus.invalidArgument }
    guard let session = BridgeRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    session.lock.lock(); defer { session.lock.unlock() }
    do {
        let needed = try session.writeFrame(pulse: pulse, into: buffer, capacity: Int(capacity))
        outSize?.pointee = Int64(needed)
        return needed > Int(capacity) || buffer == nil ? FWPreview.bufferTooSmall : FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

@c(fwx_set_current)
public func fwx_set_current(_ handle: UInt64, _ index: Int32, _ outPulse: UnsafeMutablePointer<Double>?) -> Int32 {
    guard let session = BridgeRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    session.lock.lock(); defer { session.lock.unlock() }
    do {
        let evaluator = try session.evaluator()
        guard evaluator.sets.indices.contains(Int(index)) else { return FWStatus.invalidArgument }
        session.preview.currentSet = Int(index)
        outPulse?.pointee = evaluator.pulses[Int(index)]
        return FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

@c(fwx_canvas_pointer)
public func fwx_canvas_pointer(_ handle: UInt64, _ phase: UInt32, _ x: Double, _ y: Double, _ modifiers: UInt32,
                               _ pickRadius: Double, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    guard let phase = FWPreview.Phase(rawValue: phase), x.isFinite, y.isFinite, pickRadius >= 0 else { return FWStatus.invalidArgument }
    guard let session = BridgeRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    session.lock.lock(); defer { session.lock.unlock() }
    do {
        outChanges?.pointee = try session.pointer(phase: phase, at: Point2(x, y), modifiers: modifiers, pickRadius: pickRadius)
        return FWStatus.ok
    } catch {
        outChanges?.pointee = 0
        return FWStatus.commandFailed
    }
}

/// Audio time in seconds → count position, through the timing map.
@c(fwx_locate)
public func fwx_locate(_ handle: UInt64, _ seconds: Double, _ outPulse: UnsafeMutablePointer<Double>?) -> Int32 {
    guard seconds.isFinite, let outPulse else { return FWStatus.invalidArgument }
    guard let session = BridgeRegistry.shared.get(handle) else { return FWStatus.invalidHandle }
    session.lock.lock(); defer { session.lock.unlock() }
    do {
        outPulse.pointee = try session.evaluator().map.locate(audioTime: seconds).pulse
        return FWStatus.ok
    } catch {
        return FWStatus.internalError
    }
}

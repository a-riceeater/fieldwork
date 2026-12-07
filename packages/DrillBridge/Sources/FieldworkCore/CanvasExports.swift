import Foundation
#if canImport(CoreGraphics)
import CoreGraphics // CGPoint and CGRect members on macOS 26 (see CanvasInteraction.swift)
#endif
import DrillTiming
import DrillCore
import FieldworkEditor

// The canvas over ABI v2 (docs/WINDOWS_PLAN.md §5): the frontend forwards input in view points
// (+y down, as Qt delivers it) and draws what `fw_canvas_view` and `fw_canvas_overlay` describe;
// `CanvasInteraction` decides what every gesture does, as on the Mac.

let fwChangedView: UInt32 = 1 << 25
let fwChangedOverlay: UInt32 = 1 << 26
let fwChangedCursor: UInt32 = 1 << 27

enum FWCanvasEvent: UInt32 {
    case pointerDown = 0, pointerDrag = 1, pointerUp = 2, pointerHover = 3, pointerExit = 4
    case wheel = 5, magnify = 6, keyDown = 7, keyUp = 8, cancel = 9
}

enum FWCanvasCommand: UInt32 {
    case fitField = 0, fitSelection = 1, zoomIn = 2, zoomOut = 3, finishCurve = 4, cancelCurve = 5
}

/// Mirrors `fw_canvas_event` (48 bytes).
struct FWCanvasEventRecord {
    var kind: UInt32
    var modifiers: UInt32
    var x: Double
    var y: Double
    var dx: Double
    var dy: Double
    var clicks: Int32
    var key: UInt32
}

/// Mirrors `fw_canvas_view_state` (40 bytes).
struct FWCanvasViewRecord {
    var scale: Double
    var centerX: Double
    var centerY: Double
    var cursor: UInt32
    var flags: UInt32
    var curvePoints: UInt32
    var reserved: UInt32
}

/// Mirrors `fw_overlay_item` (48 bytes).
struct FWOverlayItem {
    var kind: UInt16
    var flags: UInt16
    var stroke: UInt32
    var fill: UInt32
    var width: Float
    var dashOn: Float
    var dashOff: Float
    var x: Float
    var y: Float
    var w: Float
    var h: Float
    var count: UInt32
    var reserved: UInt32 = 0
}

private let modifierShift: UInt32 = 1, modifierCommand: UInt32 = 2, modifierOption: UInt32 = 4, modifierPan: UInt32 = 8
private let modifierRepeat: UInt32 = 16, modifierPrecise: UInt32 = 32

extension BridgeEditor {
    /// The editor's latest snapshot for hit testing; rebuilt only after something changed.
    func refreshCanvas() {
        guard canvasStale else { return }
        canvas.state = editor.canvasState()
        canvasStale = false
    }

    /// Takes the editor's changes, applies canvas requests (Fit Field and so on) and marks the
    /// canvas snapshot stale. Every export reports changes through here.
    func drain() -> UInt32 {
        let changes = editor.takeChanges()
        var mask = UInt32(truncatingIfNeeded: changes.rawValue)
        if !changes.isEmpty {
            canvasStale = true
            // Playback moves only the dots, which the frame carries; the overlay is empty while playing.
            if !changes.isSubset(of: [.playhead]) { mask |= fwChangedOverlay }
        }
        if changes.contains(.canvasRequest), let request = editor.canvasRequest {
            refreshCanvas()
            let before = canvas.transform
            canvas.fit(request.command)
            if canvas.transform != before { mask |= fwChangedView }
        }
        return mask
    }

    func canvasPoint(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: Double(canvas.bounds.height) - y) }

    func handleCanvas(_ event: FWCanvasEventRecord) throws -> (changes: UInt32, handled: Bool) {
        guard let kind = FWCanvasEvent(rawValue: event.kind) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "Unknown canvas event.") }
        refreshCanvas()
        let transform = canvas.transform, cursor = canvas.cursor, preview = canvas.dragPreview?.delta
        var modifiers = CanvasModifiers()
        if event.modifiers & modifierShift != 0 { modifiers.insert(.shift) }
        if event.modifiers & modifierCommand != 0 { modifiers.insert(.command) }
        if event.modifiers & modifierOption != 0 { modifiers.insert(.option) }
        if event.modifiers & modifierPan != 0 { modifiers.insert(.pan) }
        let point = canvasPoint(event.x, event.y)
        var handled = true
        var overlay = true
        switch kind {
        case .pointerDown:
            canvas.pointerDown(at: point, clickCount: Int(max(1, event.clicks)), modifiers: modifiers)
        case .pointerDrag: canvas.pointerDragged(to: point, modifiers: modifiers)
        case .pointerUp: canvas.pointerUp(at: point, clickCount: Int(max(1, event.clicks)), modifiers: modifiers)
        case .pointerHover:
            canvas.pointerMoved(at: point, modifiers: modifiers)
            overlay = canvas.curveToolActive
        case .pointerExit: canvas.pointerExited()
        case .wheel:
            // Qt's wheel delta is positive away from the user, like the Mac's scrollingDeltaY.
            canvas.scroll(dx: event.dx, dy: event.dy, at: point, precise: event.modifiers & modifierPrecise != 0, modifiers: modifiers)
        case .magnify: canvas.magnify(by: event.dx, at: point)
        case .keyDown, .keyUp:
            guard let key = CanvasKey(rawValue: Int(event.key)) else { throw BridgeFailure(status: FWStatus.invalidArgument, message: "Unknown key.") }
            handled = kind == .keyDown ? canvas.keyDown(key, modifiers: modifiers, isRepeat: event.modifiers & modifierRepeat != 0) : canvas.keyUp(key)
        case .cancel: canvas.cancelGesture()
        }
        var mask = drain()
        if overlay { mask |= fwChangedOverlay }
        if canvas.transform != transform { mask |= fwChangedView | fwChangedOverlay }
        if canvas.cursor != cursor { mask |= fwChangedCursor }
        if canvas.dragPreview?.delta != preview { mask |= fwChangedDrag }
        return (mask, handled)
    }

    func canvasCommand(_ command: FWCanvasCommand) -> UInt32 {
        refreshCanvas()
        let transform = canvas.transform
        switch command {
        case .fitField: canvas.fit(.fitField)
        case .fitSelection: canvas.fit(.fitSelection)
        case .zoomIn: canvas.fit(.zoomIn)
        case .zoomOut: canvas.fit(.zoomOut)
        case .finishCurve: canvas.finishCurve()
        case .cancelCurve: canvas.cancelCurve()
        }
        var mask = drain() | fwChangedOverlay
        if canvas.transform != transform { mask |= fwChangedView }
        return mask
    }

    /// The overlay in view points with +y down, in the `fw_overlay_*` layout.
    func encodeOverlay() -> Data {
        refreshCanvas()
        let overlay = canvas.overlay()
        let height = canvas.bounds.height
        var data = Data()
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        append(FWPreview.overlayMagic)
        append(UInt32(0)) // size, patched below
        append(UInt32(overlay.under.count))
        append(UInt32(overlay.over.count))
        func flip(_ p: CGPoint) -> (Float, Float) { (Float(p.x), Float(height - p.y)) }
        for item in overlay.under + overlay.over {
            switch item {
            case .polyline(let points, let color, let width, let dash, let closed, let fill):
                append(FWOverlayItem(kind: 1, flags: closed ? 0x100 : 0, stroke: Self.color(color), fill: Self.color(fill), width: Float(width),
                                     dashOn: Float(dash.first ?? 0), dashOff: Float(dash.count > 1 ? dash[1] : 0),
                                     x: 0, y: 0, w: 0, h: 0, count: UInt32(points.count)))
                for p in points { let (x, y) = flip(p); append(x); append(y) }
            case .circle(let center, let radius, let stroke, let width, let fill):
                let (x, y) = flip(center)
                append(FWOverlayItem(kind: 2, flags: 0, stroke: Self.color(stroke), fill: Self.color(fill), width: Float(width),
                                     dashOn: 0, dashOff: 0, x: x, y: y, w: Float(radius), h: Float(radius), count: 0))
            case .rect(let rect, let stroke, let width, let fill):
                append(FWOverlayItem(kind: 3, flags: 0, stroke: Self.color(stroke), fill: Self.color(fill), width: Float(width), dashOn: 0, dashOff: 0,
                                     x: Float(rect.minX), y: Float(height - rect.maxY), w: Float(rect.width), h: Float(rect.height), count: 0))
            case .text(let text, let origin, let size, let color, let style, let maxWidth):
                let bytes = Array(text.utf8)
                let (x, y) = flip(origin)
                let styleFlag: UInt16 = switch style { case .regular: 0; case .mono: 1; case .italic: 2; case .caption: 3 }
                append(FWOverlayItem(kind: 4, flags: styleFlag, stroke: Self.color(color), fill: 0, width: Float(size), dashOn: 0, dashOff: 0,
                                     x: x, y: y, w: Float(maxWidth), h: 0, count: UInt32(bytes.count)))
                data.append(contentsOf: bytes)
                data.append(contentsOf: [UInt8](repeating: 0, count: (4 - bytes.count % 4) % 4))
            case .symbol(let symbol, let center, let radius, let color):
                let (x, y) = flip(center)
                append(FWOverlayItem(kind: 5, flags: UInt16(PerformerSymbol.allCases.firstIndex(of: symbol) ?? 0), stroke: 0, fill: Self.color(color),
                                     width: 0, dashOn: 0, dashOff: 0, x: x, y: y, w: Float(radius), h: Float(radius), count: 0))
            }
        }
        let size = UInt32(data.count)
        withUnsafeBytes(of: size) { data.replaceSubrange(4..<8, with: $0) }
        return data
    }

    /// role << 24 | section index << 8 | alpha; 0 is no color.
    static func color(_ color: OverlayColor?) -> UInt32 {
        guard let color else { return 0 }
        func pack(_ role: UInt32, _ alpha: Double, _ index: Int = 0) -> UInt32 {
            role << 24 | UInt32(clamping: max(0, index) & 0xFFFF) << 8 | UInt32(max(0, min(255, (alpha * 255).rounded())))
        }
        switch color {
        case .accent(let a): return pack(1, a)
        case .ink(let a): return pack(2, a)
        case .warning(let a): return pack(3, a)
        case .white(let a): return pack(4, a)
        case .black(let a): return pack(5, a)
        case .section(let index, let a): return pack(6, a, index)
        case .gray(let a): return pack(7, a)
        }
    }
}

extension FWPreview {
    static let overlayMagic: UInt32 = 0x314F_5746 // "FWO1"
}

/// Sets the canvas size in view points; the field refits while it follows the layout.
@c(fw_canvas_resize)
public func fw_canvas_resize(_ handle: UInt64, _ width: Double, _ height: Double, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard width.isFinite, height.isFinite, width >= 0, height >= 0 else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.refreshCanvas()
    let before = bridge.canvas.transform
    bridge.canvas.resize(to: CGSize(width: width, height: height))
    outChanges?.pointee = bridge.drain() | (bridge.canvas.transform != before ? fwChangedView | fwChangedOverlay : fwChangedOverlay)
    return FWStatus.ok
}

/// One input event. `out_handled` is 0 for keys the canvas leaves to the window.
@c(fw_canvas_input)
public func fw_canvas_input(_ handle: UInt64, _ eventPointer: UnsafeRawPointer?, _ outChanges: UnsafeMutablePointer<UInt32>?,
                            _ outHandled: UnsafeMutablePointer<Int32>?) -> Int32 {
    outChanges?.pointee = 0
    outHandled?.pointee = 0
    guard let eventPointer else { return FWStatus.invalidArgument }
    let event = eventPointer.loadUnaligned(as: FWCanvasEventRecord.self)
    guard event.x.isFinite, event.y.isFinite, event.dx.isFinite, event.dy.isFinite else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    do {
        let (changes, handled) = try bridge.handleCanvas(event)
        outChanges?.pointee = changes
        outHandled?.pointee = handled ? 1 : 0
        return FWStatus.ok
    } catch let error as BridgeFailure {
        return error.status
    } catch {
        return FWStatus.internalError
    }
}

/// Fit Field, Fit Selection, Zoom In or Out, and the curve tool's Finish and Cancel.
@c(fw_canvas_command)
public func fw_canvas_command(_ handle: UInt64, _ command: UInt32, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard let command = FWCanvasCommand(rawValue: command) else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    outChanges?.pointee = bridge.canvasCommand(command)
    return FWStatus.ok
}

/// The transform, cursor and curve tool state.
@c(fw_canvas_view)
public func fw_canvas_view(_ handle: UInt64, _ out: UnsafeMutableRawPointer?) -> Int32 {
    guard let out else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.refreshCanvas()
    let canvas = bridge.canvas
    var flags: UInt32 = 0
    if canvas.followsFieldFit { flags |= 1 }
    if canvas.showsCurveControls { flags |= 2 }
    if canvas.isDragging { flags |= 4 }
    out.storeBytes(of: FWCanvasViewRecord(scale: Double(canvas.transform.scale), centerX: canvas.transform.center.x, centerY: canvas.transform.center.y,
                                     cursor: UInt32(canvas.cursor.rawValue), flags: flags, curvePoints: UInt32(canvas.curvePoints.count), reserved: 0), as: FWCanvasViewRecord.self)
    return FWStatus.ok
}

/// What screen readers say about the canvas: {"summary": "...", "performers": [{"name", "position",
/// "selected", "x", "y"}]}, with x and y the performer's view point (+y down). Narrator reads each
/// performer as a child of the canvas.
@c(fw_canvas_accessibility)
public func fw_canvas_accessibility(_ handle: UInt64, _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                                    _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let bridge = EditorRegistry.shared.editor(handle) else { return failure(FWStatus.invalidHandle, "Unknown editor.", outData, outLength) }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.refreshCanvas()
    guard let state = bridge.canvas.state else {
        emitJSON(["ok": true, "summary": "", "performers": []], outData, outLength)
        return FWStatus.ok
    }
    let show = bridge.editor.show
    let performers = Dictionary(show.performers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let sections = Dictionary(show.sections.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let height = Double(bridge.canvas.bounds.height)
    let dots: [[String: Any]] = state.dots.map { dot in
        let performer = performers[dot.id]
        let section = performer.flatMap { sections[$0.sectionID] } ?? ""
        let name = [dot.label, performer?.name ?? "", section].filter { !$0.isEmpty }.joined(separator: ", ")
        let view = bridge.canvas.view(dot.point)
        return ["name": name, "position": state.accessibilityPosition(of: dot), "selected": dot.selected,
                "x": Double(view.x), "y": height - Double(view.y)]
    }
    emitJSON(["ok": true, "summary": state.accessibilitySummary, "performers": dots], outData, outLength)
    return FWStatus.ok
}

/// Writes the overlay into a caller-owned buffer; FW_ERR_BUFFER_TOO_SMALL reports the size needed.
@c(fw_canvas_overlay)
public func fw_canvas_overlay(_ handle: UInt64, _ buffer: UnsafeMutableRawPointer?, _ capacity: Int64, _ outSize: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let data = bridge.encodeOverlay()
    outSize?.pointee = Int64(data.count)
    guard let buffer, capacity >= Int64(data.count) else { return FWPreview.bufferTooSmall }
    data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: data.count) }
    return FWStatus.ok
}

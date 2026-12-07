import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics // CGPoint and CGRect members on macOS 26 (see CanvasInteraction.swift)
#endif
import DrillTiming
import DrillCore
import DrillDocument
@testable import FieldworkEditor

/// What both frontends draw and save must not depend on the platform. Mac and Windows CI run these
/// against one committed golden: the saved bytes of each fixture and, at a fixed viewport, every
/// canvas dot and overlay item (view points, +y up) for each set, a selection and frames between sets.
/// Regenerate with `FIELDWORK_UPDATE_GOLDENS=1 swift test --filter CrossPlatformGoldenTests` and
/// review the diff: a change here changes what users see or save on both platforms.
final class CrossPlatformGoldenTests: XCTestCase {
    static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    static let goldenURL = repoRoot.appendingPathComponent("spec/fixtures/editor-canvas.json")
    static let fixtures = ["examples/first-light.fieldwork", "spec/fixtures/paths.fieldwork"]
    static let viewport = CGSize(width: 1200, height: 700)
    /// Rounding when writing, tolerance when comparing (view points; 1/1000 of a pixel).
    static let places = 4.0
    static let tolerance = 1e-3

    func testSavedDocumentsAndCanvasMatchTheGolden() throws {
        let actual = try Self.fixtures.map(Self.record)
        if ProcessInfo.processInfo.environment["FIELDWORK_UPDATE_GOLDENS"] == "1" {
            let golden: [String: Any] = ["viewport": [Self.viewport.width, Self.viewport.height].map(Double.init), "fixtures": actual]
            let data = try JSONSerialization.data(withJSONObject: golden, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: Self.goldenURL)
            return
        }
        let golden = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: Self.goldenURL)) as? [String: Any])
        XCTAssertEqual(golden["viewport"] as? [Double], [Self.viewport.width, Self.viewport.height].map(Double.init))
        let expected = try XCTUnwrap(golden["fixtures"] as? [[String: Any]])
        XCTAssertEqual(expected.count, actual.count)
        for (e, a) in zip(expected, actual) { Self.compare(e, a, at: a["file"] as? String ?? "?") }
    }

    // MARK: Recording

    static func record(_ path: String) throws -> [String: Any] {
        let document = try DocumentFile.open(repoRoot.appendingPathComponent(path))
        // Saving is reproducible (fixed ZIP times, vendored SQLite), so the bytes are the comparison.
        let saved = try DocumentCodec.encode(document)
        let reopened = try DocumentCodec.decode(saved)
        XCTAssertEqual(reopened.show, document.show, "\(path) does not survive a save")

        let editor = EditorController(session: try DocumentSession(show: document.show), assets: document.assets,
                                      preferences: MemoryPreferences())
        editor.showsAllPaths = true
        editor.fieldStyle = .standard
        let canvas = CanvasInteraction()
        canvas.host = editor
        canvas.resize(to: viewport)
        canvas.state = editor.canvasState()
        canvas.fit(.fitField)

        var frames: [[String: Any]] = []
        func capture(_ name: String, at seconds: Double? = nil) {
            canvas.state = editor.canvasState(at: seconds)
            frames.append(frame(name, canvas))
        }
        let sets = editor.setsInMovement
        for set in sets {
            editor.selectSet(set.id)
            editor.selection = []
            capture("set \(set.label)")
        }
        // One performer selected: its path becomes editable and shows its handles.
        if sets.count > 1, let first = editor.show.performers.first {
            editor.selectSet(sets[1].id)
            editor.selection = [first.id]
            capture("set \(sets[1].label), \(first.label) selected")
            editor.selection = []
        }
        // Between sets: the evaluated frame halfway through each move, as playback draws it.
        if let map = editor.map {
            editor.isBetweenSets = true
            for (from, to) in zip(sets, sets.dropFirst()) {
                let start = try map.audioTime(at: from.cursor), end = try map.audioTime(at: to.cursor)
                let middle = (start + end) / 2
                capture("between \(from.label) and \(to.label)", at: middle)
            }
            editor.isBetweenSets = false
        }
        return ["file": path, "documentSHA256": SHA256.hex(saved), "documentBytes": saved.count, "frames": frames]
    }

    static func frame(_ name: String, _ canvas: CanvasInteraction) -> [String: Any] {
        guard let state = canvas.state else { return ["name": name] }
        let dots: [[String: Any]] = state.dots.map { dot in
            let p = canvas.view(dot.point)
            return entry("\(dot.id) \(dot.label) c\(dot.colorIndex) \(dot.symbol) \(dot.selected ? "selected" : "-")", [p.x, p.y])
        }
        let overlay = canvas.overlay()
        return ["name": name, "caption": state.caption, "dots": dots,
                "under": overlay.under.map(item), "over": overlay.over.map(item)]
    }

    static func item(_ item: OverlayItem) -> [String: Any] {
        func color(_ c: OverlayColor?) -> String { c.map { "\($0)" } ?? "-" }
        switch item {
        case let .polyline(points, stroke, width, dash, closed, fill):
            return entry("polyline \(color(stroke)) fill \(color(fill)) \(closed ? "closed" : "open") dash \(dash.count)",
                         [width] + dash + points.flatMap { [$0.x, $0.y] })
        case let .circle(center, radius, stroke, width, fill):
            return entry("circle \(color(stroke)) fill \(color(fill))", [center.x, center.y, radius, width])
        case let .rect(rect, stroke, width, fill):
            return entry("rect \(color(stroke)) fill \(color(fill))", [rect.minX, rect.minY, rect.width, rect.height, width])
        case let .text(text, origin, size, textColor, style, maxWidth):
            return entry("text \(style) \(color(textColor)) \(text)", [origin.x, origin.y, size, maxWidth])
        case let .symbol(symbol, center, radius, symbolColor):
            return entry("symbol \(symbol) \(color(symbolColor))", [center.x, center.y, radius])
        }
    }

    static func entry(_ key: String, _ numbers: [CGFloat]) -> [String: Any] {
        let scale = pow(10, places)
        return ["key": key, "values": numbers.map { (Double($0) * scale).rounded() / scale }]
    }

    // MARK: Comparison

    static func compare(_ expected: [String: Any], _ actual: [String: Any], at fixture: String) {
        XCTAssertEqual(expected["file"] as? String, actual["file"] as? String)
        XCTAssertEqual(expected["documentSHA256"] as? String, actual["documentSHA256"] as? String, "\(fixture): saved bytes differ")
        XCTAssertEqual(expected["documentBytes"] as? Int, actual["documentBytes"] as? Int, "\(fixture): saved size differs")
        let e = expected["frames"] as? [[String: Any]] ?? [], a = actual["frames"] as? [[String: Any]] ?? []
        XCTAssertEqual(e.map { $0["name"] as? String }, a.map { $0["name"] as? String }, "\(fixture): frames differ")
        for (ef, af) in zip(e, a) {
            let at = "\(fixture), \(af["name"] as? String ?? "?")"
            XCTAssertEqual(ef["caption"] as? String, af["caption"] as? String, "\(at): caption")
            for layer in ["dots", "under", "over"] {
                compareItems(ef[layer] as? [[String: Any]] ?? [], af[layer] as? [[String: Any]] ?? [], at: "\(at), \(layer)")
            }
        }
    }

    // Its own name: XCTestCase methods are Objective-C on the Mac, where overloads share a selector.
    static func compareItems(_ expected: [[String: Any]], _ actual: [[String: Any]], at: String) {
        guard expected.count == actual.count else {
            XCTFail("\(at): \(actual.count) items, expected \(expected.count)")
            return
        }
        for (index, (e, a)) in zip(expected, actual).enumerated() {
            let key = a["key"] as? String ?? ""
            guard e["key"] as? String == key else {
                XCTFail("\(at)[\(index)]: \(key), expected \(e["key"] as? String ?? "?")")
                return
            }
            let ev = e["values"] as? [Double] ?? [], av = a["values"] as? [Double] ?? []
            guard ev.count == av.count, zip(ev, av).allSatisfy({ abs($0 - $1) <= tolerance }) else {
                XCTFail("\(at)[\(index)] \(key): \(av), expected \(ev)")
                return
            }
        }
    }
}

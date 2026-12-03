import Foundation
import DrillTiming
import DrillCore

public enum EditorTool: String, CaseIterable, Identifiable, Sendable {
    case select, line, arc, text, curve
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .select: return "Select"
        case .line: return "Line"
        case .curve: return "Curve"
        case .arc: return "Arc"
        case .text: return "Text"
        }
    }
}

/// The shapes Draw Next Set can draw on the field.
public enum DrawTool: String, CaseIterable, Identifiable, Sendable {
    case line, arc, block, circle, text, curve
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

/// A set being drawn as shapes before anyone stands in it. View state only:
/// nothing is saved until Auto Route commits one undoable change.
public struct SetDraft: Equatable, Sendable {
    public var setID: SetID
    public var shapes: [DrawnShape] = []
    public var tool: DrawTool = .line
    /// Sections whose performers fill the shapes; everyone else holds their previous spot.
    public var sections: Set<SectionID>
    public var showsPreviousSet = true
    /// Set once Auto Route has placed performers, so the canvas shows them.
    public var routed = false
    public var routedShapes: [DrawnShape] = []
    public var routedSections: Set<SectionID>?
    public var undoShapes: [[DrawnShape]] = []
    public var redoShapes: [[DrawnShape]] = []

    public init(setID: SetID, sections: Set<SectionID>) {
        self.setID = setID
        self.sections = sections
    }

    public var hasPendingChanges: Bool {
        shapes != routedShapes || (!shapes.isEmpty && sections != routedSections)
    }
}

public enum AxisLock: String, CaseIterable, Identifiable, Sendable {
    case none, horizontal, vertical
    public var id: String { rawValue }
}

public struct EditorAlert: Identifiable, Sendable {
    public let id = UUID()
    public var title: String
    public var message: String
    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }
}

/// A timing edit waiting for the user to choose a resolution.
public struct PendingConflict: Identifiable {
    public let id = UUID()
    public let conflict: TimingEditConflict
    /// Human labels for anchors ("m17 b1 @ 00:44.600").
    public let anchorLabels: [AnchorID: String]
    public let resolve: (TimingResolution) -> Void
}

/// What changed since a frontend last looked, so it refreshes only those parts. The C ABI hands
/// these bits to the Windows adapter as its change mask.
public struct EditorChanges: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    /// The show itself (any commit, undo or redo).
    public static let document = EditorChanges(rawValue: 1 << 0)
    public static let selection = EditorChanges(rawValue: 1 << 1)
    public static let currentSet = EditorChanges(rawValue: 1 << 2)
    public static let tool = EditorChanges(rawValue: 1 << 3)
    /// Playing, rate, whole counts, between sets.
    public static let playback = EditorChanges(rawValue: 1 << 4)
    /// The playhead time alone, every frame while playing.
    public static let playhead = EditorChanges(rawValue: 1 << 5)
    /// Audio asset, status or peaks.
    public static let audio = EditorChanges(rawValue: 1 << 6)
    /// Per-user view preferences (field style, labels, circles, paths).
    public static let view = EditorChanges(rawValue: 1 << 7)
    public static let draft = EditorChanges(rawValue: 1 << 8)
    public static let notes = EditorChanges(rawValue: 1 << 9)
    public static let status = EditorChanges(rawValue: 1 << 10)
    public static let alert = EditorChanges(rawValue: 1 << 11)
    public static let conflict = EditorChanges(rawValue: 1 << 12)
    public static let tour = EditorChanges(rawValue: 1 << 13)
    /// An arrangement started, finished or was cancelled.
    public static let job = EditorChanges(rawValue: 1 << 14)
    /// A one-shot canvas request (fit, zoom) is waiting.
    public static let canvasRequest = EditorChanges(rawValue: 1 << 15)
    /// Sheets and panels the frontend shows (export, add section, settings, focus mode).
    public static let presentation = EditorChanges(rawValue: 1 << 16)

    public static let all = EditorChanges(rawValue: 0x1FFFF)
}

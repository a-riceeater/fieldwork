import Foundation
import DrillTiming
import DrillCore

/// Everything chosen in the New Show flow (the Mac's `NewShowRequest`, without its file URL).
/// "Skip for now" at any step still yields a valid, editable show.
public struct ShowTemplate: Equatable, Sendable {
    public struct Section: Equatable, Sendable {
        public var name: String
        public var prefix: String
        public var count: Int
        public init(name: String, prefix: String, count: Int) {
            self.name = name
            self.prefix = prefix
            self.count = count
        }
    }

    public var title = "Untitled Show"
    public var field: Field.Preset = .highSchoolFootball
    public var sections: [Section] = []
    public var numerator = 4
    public var denominator = 4
    public var bpm = 120.0
    public var measures = 32
    public var setCount = 1
    public var countsPerSet = 16
    public var countingMode: CountingMode = .measures

    public init() {}

    /// The ensemble the New Show flow starts with.
    public static let defaultSections: [Section] = [
        ("Trumpet", 8), ("Mellophone", 6), ("Baritone", 4), ("Tuba", 4), ("Snare Drum", 4), ("Color Guard", 8),
    ].map { name, count in
        Section(name: InstrumentPreset.named(name)?.name ?? name, prefix: InstrumentPreset.named(name)?.prefix ?? String(name.prefix(1)), count: count)
    }

    /// Builds the show through the same commands the editor uses.
    public func build() throws -> Show {
        let session = try DocumentSession(show: try Show.makeNew(title: title.isEmpty ? "Untitled Show" : title, field: .make(field)))
        try session.perform(try session.show.makeConfigureTimeline(movementID: session.show.movements[0].id, meter: Meter(numerator, denominator),
                                                                   bpm: bpm, measures: measures))
        let requests = sections.filter { $0.count > 0 && !$0.name.isEmpty }.enumerated().map { index, draft in
            RosterSectionRequest(name: draft.name, prefix: draft.prefix.isEmpty ? String(draft.name.prefix(1)) : draft.prefix, count: draft.count,
                                 symbol: PerformerSymbol.allCases[index % PerformerSymbol.allCases.count], colorIndex: index)
        }
        if countingMode != .measures { try session.perform(.setCountingMode(countingMode)) }
        if !requests.isEmpty { try session.perform(try session.show.makeRoster(requests)) }
        var last = session.show.sets[0].id
        for _ in 1..<max(1, setCount) {
            let id = SetID()
            try session.perform(try session.show.makeCreateSet(after: last, counts: countsPerSet, newSetID: id))
            last = id
        }
        return session.show
    }
}

import Foundation
import DrillCore

/// Per-user settings storage. `UserDefaults` conforms on the Mac; the Windows app hands the editor
/// an in-memory store it loads from and saves to its own settings file.
public protocol PreferencesStore: AnyObject {
    func bool(forKey key: String) -> Bool
    func double(forKey key: String) -> Double
    func string(forKey key: String) -> String?
    func data(forKey key: String) -> Data?
    func set(_ value: Bool, forKey key: String)
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: PreferencesStore {}

/// Preferences held in memory, for the C ABI and tests. `values` round-trips through JSON.
public final class MemoryPreferences: PreferencesStore {
    public private(set) var values: [String: Any] = [:]

    public init(values: [String: Any] = [:]) { self.values = values }

    public func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    public func double(forKey key: String) -> Double { values[key] as? Double ?? 0 }
    public func string(forKey key: String) -> String? { values[key] as? String }
    public func data(forKey key: String) -> Data? {
        if let data = values[key] as? Data { return data }
        // Data saved through JSON comes back base64-encoded.
        return (values[key] as? String).flatMap { Data(base64Encoded: $0) }
    }
    public func set(_ value: Bool, forKey key: String) { values[key] = value }
    public func set(_ value: Any?, forKey key: String) { values[key] = value }

    /// JSON-safe values: data is base64-encoded.
    public var jsonValues: [String: Any] {
        values.mapValues { ($0 as? Data)?.base64EncodedString() ?? $0 }
    }
}

/// Speaks status changes to assistive technology (VoiceOver, Narrator).
public protocol Announcer: AnyObject {
    func announce(_ text: String)
}

/// The audio clock playback follows. The Mac's `PlaybackTransport` plays the show's audio;
/// `ClockTransport` keeps time without audio.
public protocol AudioTransport: AnyObject {
    var rate: Double { get set }
    /// The playhead in seconds: the audio clock while playing, the last seek otherwise.
    var currentTime: Double { get }
    func play(from seconds: Double)
    func pause()
    func stop()
    func seek(to seconds: Double)
}

/// Playback time from a monotonic clock, for counts-only shows and frontends without audio output.
public final class ClockTransport: AudioTransport {
    private let clock = ContinuousClock()
    private var start: ContinuousClock.Instant?
    private var startSeconds: Double = 0

    public init() {}

    public var rate: Double = 1 {
        didSet {
            guard rate != oldValue, start != nil else { return }
            // Keep the playhead continuous across a rate change.
            let now = currentTime(rate: oldValue)
            startSeconds = now
            start = clock.now
        }
    }

    public var currentTime: Double { currentTime(rate: rate) }

    private func currentTime(rate: Double) -> Double {
        guard let start else { return startSeconds }
        let elapsed = start.duration(to: clock.now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return startSeconds + seconds * rate
    }

    public func play(from seconds: Double) {
        startSeconds = seconds
        start = clock.now
    }

    public func pause() {
        startSeconds = currentTime
        start = nil
    }

    public func stop() { pause() }

    public func seek(to seconds: Double) {
        startSeconds = seconds
        if start != nil { start = clock.now }
    }
}

/// The document window around the editor: crash recovery and dirty state on commit, and asset
/// bytes recorded as they arrive.
public protocol EditorDocumentHost: AnyObject {
    func didCommit(_ event: CommitEvent)
    func recordAsset(path: String, data: Data)
}

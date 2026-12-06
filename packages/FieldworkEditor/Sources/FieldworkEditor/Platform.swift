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

/// Playback time from a frontend's own audio output (the Windows WASAPI stream). Every play, seek,
/// stop or rate change while playing starts a new segment with a new `serial`; the frontend
/// restarts its output at `origin` and reports, per displayed frame, how many source seconds of
/// that segment have been heard. Until the first report the monotonic clock keeps time, so
/// counts-only playback and a missing device need nothing from the frontend.
public final class HostTransport: AudioTransport {
    public private(set) var serial: UInt64 = 0
    public private(set) var isPlaying = false
    /// Source seconds where the current segment starts (negative is pre-roll).
    public private(set) var origin: Double = 0
    private var heard: Double?
    private let fallback = ClockTransport()

    public init() {}

    public var rate: Double = 1 {
        didSet {
            guard rate != oldValue else { return }
            fallback.rate = rate
            if isPlaying { restart(at: currentTime) }
        }
    }

    public var currentTime: Double {
        guard isPlaying else { return origin }
        if let heard { return origin + heard }
        return fallback.currentTime
    }

    /// The frontend's report: source seconds heard since the segment `serial` began.
    /// Reports for an older segment are ignored.
    public func report(serial: UInt64, heard seconds: Double) {
        guard serial == self.serial, isPlaying else { return }
        heard = max(0, seconds)
    }

    public func play(from seconds: Double) {
        isPlaying = true
        restart(at: seconds)
    }

    public func pause() {
        origin = currentTime
        isPlaying = false
        heard = nil
        fallback.pause()
        serial += 1
    }

    public func stop() { pause() }

    public func seek(to seconds: Double) {
        if isPlaying { restart(at: seconds) } else { origin = seconds }
    }

    private func restart(at seconds: Double) {
        origin = seconds
        heard = nil
        fallback.play(from: seconds)
        serial += 1
    }
}

/// The document window around the editor: crash recovery and dirty state on commit, and asset
/// bytes recorded as they arrive.
public protocol EditorDocumentHost: AnyObject {
    func didCommit(_ event: CommitEvent)
    func recordAsset(path: String, data: Data)
}

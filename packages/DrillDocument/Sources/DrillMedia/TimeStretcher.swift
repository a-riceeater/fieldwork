import Foundation

/// Pitch-preserving rate change by waveform-similarity overlap-add (WSOLA), for frontends without a
/// system time-pitch unit (the Windows transport; the Mac uses AVAudioUnitTimePitch).
///
/// Streaming: `render` pulls input frames by absolute index through `source`, so the transport can
/// seek by resetting `position`. Each output step overlap-adds one Hann-windowed input frame whose
/// start is searched near the nominal position for the best match with the natural continuation of
/// the previous frame, which keeps periodic signals phase-continuous without changing pitch.
public final class TimeStretcher {
    /// Reads `count` interleaved frames starting at input frame `start` into `buffer`; frames
    /// outside the media must be zero. `start` may be negative (pre-roll).
    public typealias Source = (_ start: Int, _ count: Int, _ buffer: UnsafeMutablePointer<Float>) -> Void

    public let channels: Int
    public let frameLength: Int
    public let hop: Int
    public let tolerance: Int
    /// Playback rate: 0.5 plays at half speed. Takes effect from the next output step.
    public var rate: Double
    /// Input frame where the next output step nominally starts.
    public private(set) var position: Double

    private let source: Source
    private let window: [Float]
    private var previousStart: Int?
    private var overlap: [Float]
    private var ready: [Float] = []
    private var readyOffset = 0
    private var frame: [Float]
    private var candidate: [Float]
    private var target: [Float]

    /// - Parameters:
    ///   - frameSeconds: analysis frame length; 24 ms keeps clicks single and evenly spaced.
    ///   - toleranceSeconds: how far a frame may shift to stay in phase; 8 ms covers half a period
    ///     down to about 62 Hz, so bass keeps its pitch.
    public init(channels: Int, sampleRate: Int, rate: Double = 1, frameSeconds: Double = 0.024, toleranceSeconds: Double = 0.008,
                source: @escaping Source) {
        precondition(channels > 0 && sampleRate > 0)
        self.channels = channels
        let length = max(64, Int((frameSeconds * Double(sampleRate)).rounded()) & ~1)
        frameLength = length
        hop = length / 2
        tolerance = max(1, Int(toleranceSeconds * Double(sampleRate)))
        self.rate = rate
        position = 0
        self.source = source
        // Periodic Hann: overlapping halves sum to exactly one.
        window = (0..<length).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(length))) }
        overlap = Array(repeating: 0, count: hop * channels)
        frame = Array(repeating: 0, count: length * channels)
        candidate = Array(repeating: 0, count: (hop + 2 * tolerance) * channels)
        target = Array(repeating: 0, count: hop * channels)
    }

    /// Restarts output at `inputFrame` (seek or pre-roll).
    public func reset(to inputFrame: Double) {
        position = inputFrame
        previousStart = nil
        for i in overlap.indices { overlap[i] = 0 }
        ready.removeAll(keepingCapacity: true)
        readyOffset = 0
    }

    /// Writes `frames` interleaved output frames.
    public func render(into output: UnsafeMutablePointer<Float>, frames: Int) {
        var written = 0
        while written < frames {
            if readyOffset >= ready.count { step() }
            let available = (ready.count - readyOffset) / channels
            let n = min(available, frames - written)
            ready.withUnsafeBufferPointer { src in
                (output + written * channels).update(from: src.baseAddress! + readyOffset, count: n * channels)
            }
            readyOffset += n * channels
            written += n
        }
    }

    private func step() {
        let nominal = Int(position.rounded())
        var start = nominal
        if let previous = previousStart, rate != 1 {
            start = nominal + bestOffset(natural: previous + hop, nominal: nominal)
        }
        frame.withUnsafeMutableBufferPointer { source(start, frameLength, $0.baseAddress!) }

        ready.removeAll(keepingCapacity: true)
        readyOffset = 0
        for i in 0..<hop {
            let w = window[i]
            for c in 0..<channels {
                ready.append(overlap[i * channels + c] + frame[i * channels + c] * w)
            }
        }
        for i in 0..<hop {
            let w = window[hop + i]
            for c in 0..<channels {
                overlap[i * channels + c] = frame[(hop + i) * channels + c] * w
            }
        }
        previousStart = start
        position += Double(hop) * rate
    }

    /// Offset in -tolerance...tolerance whose segment best matches the natural continuation, by
    /// normalized cross-correlation of the channel sum: a coarse pass every 4 frames, then ±3.
    private func bestOffset(natural: Int, nominal: Int) -> Int {
        target.withUnsafeMutableBufferPointer { source(natural, hop, $0.baseAddress!) }
        candidate.withUnsafeMutableBufferPointer { source(nominal - tolerance, hop + 2 * tolerance, $0.baseAddress!) }
        func mono(_ buffer: [Float], _ i: Int) -> Float {
            var s: Float = 0
            for c in 0..<channels { s += buffer[i * channels + c] }
            return s
        }
        let t = (0..<hop).map { mono(target, $0) }
        let x = (0..<(hop + 2 * tolerance)).map { mono(candidate, $0) }
        func score(_ offset: Int, stride: Int) -> Float {
            var dot: Float = 0, energy: Float = 1e-9
            var i = 0
            while i < hop {
                let v = x[offset + tolerance + i]
                dot += v * t[i]
                energy += v * v
                i += stride
            }
            return dot / energy.squareRoot()
        }
        var best = 0
        var bestScore = -Float.infinity
        var offset = -tolerance
        while offset <= tolerance {
            let s = score(offset, stride: 2)
            if s > bestScore { bestScore = s; best = offset }
            offset += 4
        }
        let coarse = best
        bestScore = -Float.infinity
        for offset in max(-tolerance, coarse - 3)...min(tolerance, coarse + 3) {
            let s = score(offset, stride: 1)
            if s > bestScore { bestScore = s; best = offset }
        }
        return best
    }
}

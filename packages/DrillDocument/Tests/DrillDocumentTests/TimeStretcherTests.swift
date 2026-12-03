import Foundation
import XCTest
@testable import DrillMedia

/// Objective checks of the WSOLA stretcher: pitch is preserved, time scales by the rate, the
/// envelope of a steady tone stays flat, and clicks stay single and evenly spaced.
final class TimeStretcherTests: XCTestCase {
    let rate48k = 48_000

    func stereo(_ seconds: Double, _ signal: (Double) -> Float) -> [Float] {
        let frames = Int(seconds * Double(rate48k))
        var out = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            let s = signal(Double(i) / Double(rate48k))
            out[i * 2] = s
            out[i * 2 + 1] = s
        }
        return out
    }

    func stretch(_ input: [Float], rate: Double, seconds: Double) -> [Float] {
        let stretcher = TimeStretcher(channels: 2, sampleRate: rate48k, rate: rate) { start, count, buffer in
            for i in 0..<count {
                let frame = start + i
                let inside = frame >= 0 && frame * 2 + 1 < input.count
                buffer[i * 2] = inside ? input[frame * 2] : 0
                buffer[i * 2 + 1] = inside ? input[frame * 2 + 1] : 0
            }
        }
        var output = [Float](repeating: 0, count: Int(seconds * Double(rate48k)) * 2)
        output.withUnsafeMutableBufferPointer { stretcher.render(into: $0.baseAddress!, frames: $0.count / 2) }
        return output
    }

    /// Frequency from rising zero crossings of the left channel over `range` seconds.
    func frequency(_ samples: [Float], from: Double, to: Double) -> Double {
        let a = Int(from * Double(rate48k)), b = Int(to * Double(rate48k))
        var crossings: [Double] = []
        for i in a..<b where samples[i * 2] <= 0 && samples[(i + 1) * 2] > 0 {
            let x0 = Double(samples[i * 2]), x1 = Double(samples[(i + 1) * 2])
            crossings.append(Double(i) + x0 / (x0 - x1))
        }
        guard let first = crossings.first, let last = crossings.last, crossings.count > 1 else { return 0 }
        return Double(crossings.count - 1) / ((last - first) / Double(rate48k))
    }

    func testPitchIsPreservedAndEnvelopeStaysFlat() {
        for (hz, rate) in [(440.0, 0.5), (440, 0.75), (440, 1.5), (80, 0.5), (80, 1.5)] {
            let tone = stereo(12) { Float(0.5 * sin(2 * .pi * hz * $0)) }
            let out = stretch(tone, rate: rate, seconds: 6)
            XCTAssertEqual(frequency(out, from: 1, to: 5), hz, accuracy: hz * 0.005, "pitch of \(hz) Hz at \(rate)×")
            // RMS over 10 ms windows: a phase-coherent stretch of a sine has no dips.
            var levels: [Float] = []
            let window = rate48k / 100
            for w in stride(from: rate48k, to: 5 * rate48k, by: window) {
                var sum: Float = 0
                for i in w..<(w + window) { sum += out[i * 2] * out[i * 2] }
                levels.append((sum / Float(window)).squareRoot())
            }
            XCTAssertGreaterThan(levels.min()! / levels.max()!, hz < 100 ? 0.6 : 0.9, "envelope of \(hz) Hz at \(rate)×")
        }
    }

    func testClicksStaySingleAndScaleWithTheRate() {
        // A 5 ms click every 0.5 s.
        let clicks = stereo(12) { t in
            let phase = t.truncatingRemainder(dividingBy: 0.5)
            return phase < 0.005 ? Float(0.8 * sin(2 * .pi * 1000 * phase)) : 0
        }
        for rate in [0.5, 1.5] {
            let out = stretch(clicks, rate: rate, seconds: 6)
            var onsets: [Double] = []
            var quietUntil = 0
            for i in 0..<(out.count / 2) where i >= quietUntil && abs(out[i * 2]) > 0.2 {
                onsets.append(Double(i) / Double(rate48k))
                quietUntil = i + rate48k / 20
            }
            let spacing = zip(onsets.dropFirst(), onsets).map { $0 - $1 }
            let expected = 0.5 / rate
            XCTAssertEqual(onsets.count, Int(6 / expected) + 1, accuracy: 1, "click count at \(rate)×")
            for gap in spacing { XCTAssertEqual(gap, expected, accuracy: 0.025, "click spacing at \(rate)×") }
        }
    }

    func testCostPerSecondOfOutput() {
        let music = stereo(40) { t in Float(0.3 * sin(2 * .pi * 220 * t) + 0.2 * sin(2 * .pi * 331 * t) + 0.1 * sin(2 * .pi * 1250 * t)) }
        for rate in [0.5, 1.5] {
            let start = Date()
            _ = stretch(music, rate: rate, seconds: 20)
            let perSecond = Date().timeIntervalSince(start) / 20
            print(String(format: "TimeStretcher %.2f×: %.2f ms of CPU per second of output", rate, perSecond * 1000))
        }
    }
}

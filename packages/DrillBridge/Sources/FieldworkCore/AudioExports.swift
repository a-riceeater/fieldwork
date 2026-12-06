import Foundation
import DrillCore
import DrillMedia
import FieldworkEditor

// Audio surface for frontends that play the show's audio themselves (docs/WINDOWS_PLAN.md §9).
// The editor's `HostTransport` stays the clock's owner: the frontend reads the segment to play
// with fw_editor_transport, plays it, and reports what has been heard with fw_editor_clock before
// each fw_editor_tick. Audio the core cannot decode (MP3) is decoded by the frontend and reported
// back so the waveform and status come from the same code as on the Mac.

/// Mirrors `fw_transport_state` (40 bytes).
struct FWTransportRecord {
    var serial: UInt64
    var originSeconds: Double
    var rate: Double
    var playing: Int32
    var needsDecode: Int32
    var audioGeneration: Int64
}

@c(fw_editor_transport)
public func fw_editor_transport(_ handle: UInt64, _ out: UnsafeMutableRawPointer?) -> Int32 {
    guard let out else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let t = bridge.transport
    out.storeBytes(of: FWTransportRecord(serial: t.serial, originSeconds: t.origin, rate: t.rate, playing: t.isPlaying ? 1 : 0,
                                         needsDecode: bridge.hostDecode == nil ? 0 : 1,
                                         audioGeneration: Int64(bridge.editor.audioGeneration)),
                   as: FWTransportRecord.self)
    return FWStatus.ok
}

/// Source seconds heard since segment `serial` began; read by the next fw_editor_tick.
@c(fw_editor_clock)
public func fw_editor_clock(_ handle: UInt64, _ serial: UInt64, _ heardSeconds: Double) -> Int32 {
    guard heardSeconds.isFinite else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    bridge.transport.report(serial: serial, heard: heardSeconds)
    return FWStatus.ok
}

/// The current movement's embedded audio file and its generation (empty when there is none).
@c(fw_editor_audio)
public func fw_editor_audio(_ handle: UInt64, _ outGeneration: UnsafeMutablePointer<Int64>?,
                            _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let editor = bridge.editor
    outGeneration?.pointee = Int64(editor.audioGeneration)
    let data = editor.audioAsset.flatMap { editor.assets[$0.archivePath] } ?? Data()
    emit(data, outData, outLength)
    return FWStatus.ok
}

/// The frontend decoded audio the core could not: mono samples for the waveform, and the format.
@c(fw_editor_audio_decoded)
public func fw_editor_audio_decoded(_ handle: UInt64, _ generation: Int64, _ mono: UnsafePointer<Float>?, _ frames: Int64,
                                    _ sampleRate: Double, _ channels: Int32, _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard frames >= 0, sampleRate > 0, channels > 0, frames == 0 || mono != nil else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let samples = frames == 0 ? [] : Array(UnsafeBufferPointer(start: mono, count: Int(frames)))
    bridge.hostDecoded(generation: Int(generation), mono: samples, sampleRate: sampleRate, channels: Int(channels))
    outChanges?.pointee = bridge.drain()
    return FWStatus.ok
}

/// The frontend could not decode or play the audio; `message` explains why, in plain language.
@c(fw_editor_audio_failed)
public func fw_editor_audio_failed(_ handle: UInt64, _ generation: Int64, _ message: UnsafePointer<UInt8>?, _ length: Int64,
                                   _ outChanges: UnsafeMutablePointer<UInt32>?) -> Int32 {
    outChanges?.pointee = 0
    guard let data = bytes(message, length), let text = String(data: data, encoding: .utf8) else { return FWStatus.invalidArgument }
    guard let bridge = EditorRegistry.shared.editor(handle) else { return FWStatus.invalidHandle }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    if bridge.hostDecode != nil {
        bridge.hostDecodeFailed(generation: Int(generation), message: text)
    } else if Int(generation) == bridge.editor.audioGeneration {
        bridge.editor.audioFailed(text)
    }
    outChanges?.pointee = bridge.drain()
    return FWStatus.ok
}

/// Embeds audio the frontend decoded (MP3) with the format it found; WAV can go through
/// fw_editor_import_audio. `extension` is the container, e.g. "mp3".
@c(fw_editor_import_decoded_audio)
public func fw_editor_import_decoded_audio(_ handle: UInt64, _ audio: UnsafePointer<UInt8>?, _ length: Int64,
                                           _ name: UnsafePointer<UInt8>?, _ nameLength: Int64,
                                           _ sampleRate: Double, _ frameCount: Int64, _ channels: Int32,
                                           _ outChanges: UnsafeMutablePointer<UInt32>?,
                                           _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    guard let data = bytes(audio, length), !data.isEmpty, let nameData = bytes(name, nameLength),
          let filename = String(data: nameData, encoding: .utf8), sampleRate > 0, frameCount > 0, channels > 0,
          let container = AudioSniffer.detect(data) else {
        outChanges?.pointee = 0
        return failure(FWStatus.invalidArgument, "Missing or unrecognized audio.", outData, outLength)
    }
    return withEditor(handle, outChanges, outData, outLength) { bridge in
        let revision = bridge.editor.revision
        bridge.editor.importAudio(data, fileExtension: container.rawValue, originalFilename: filename,
                                  sampleRate: sampleRate, frameCount: frameCount, channelCount: Int(channels))
        return ["imported": bridge.editor.revision != revision]
    }
}

// MARK: Time stretching

/// A `TimeStretcher` over caller-owned interleaved PCM, for the frontend's audio thread.
final class BridgeStretcher {
    let stretcher: TimeStretcher

    init(samples: UnsafePointer<Float>, frames: Int, channels: Int, sampleRate: Int) {
        stretcher = TimeStretcher(channels: channels, sampleRate: sampleRate) { start, count, buffer in
            buffer.initialize(repeating: 0, count: count * channels)
            let from = max(start, 0), to = min(start + count, frames)
            guard from < to else { return }
            (buffer + (from - start) * channels).update(from: samples + from * channels, count: (to - from) * channels)
        }
    }
}

/// Creates a stretcher reading `frames` interleaved frames at `samples`, which must outlive it.
@c(fw_stretcher_create)
public func fw_stretcher_create(_ samples: UnsafePointer<Float>?, _ frames: Int64, _ channels: Int32, _ sampleRate: Int32,
                                _ outStretcher: UnsafeMutablePointer<UInt64>?) -> Int32 {
    guard let samples, let outStretcher, frames >= 0, channels > 0, sampleRate > 0 else { return FWStatus.invalidArgument }
    let object = BridgeStretcher(samples: samples, frames: Int(frames), channels: Int(channels), sampleRate: Int(sampleRate))
    outStretcher.pointee = UInt64(UInt(bitPattern: Unmanaged.passRetained(object).toOpaque()))
    return FWStatus.ok
}

private func stretcher(_ handle: UInt64) -> TimeStretcher? {
    guard let pointer = UnsafeRawPointer(bitPattern: UInt(handle)) else { return nil }
    return Unmanaged<BridgeStretcher>.fromOpaque(pointer).takeUnretainedValue().stretcher
}

/// Restarts output at input frame `frame` (may be negative: pre-roll) with `rate`.
@c(fw_stretcher_reset)
public func fw_stretcher_reset(_ handle: UInt64, _ frame: Double, _ rate: Double) -> Int32 {
    guard let s = stretcher(handle), frame.isFinite, rate > 0 else { return FWStatus.invalidArgument }
    s.reset(to: frame)
    s.rate = rate
    return FWStatus.ok
}

/// Writes `frames` interleaved output frames.
@c(fw_stretcher_render)
public func fw_stretcher_render(_ handle: UInt64, _ out: UnsafeMutablePointer<Float>?, _ frames: Int32) -> Int32 {
    guard let s = stretcher(handle), let out, frames >= 0 else { return FWStatus.invalidArgument }
    s.render(into: out, frames: Int(frames))
    return FWStatus.ok
}

@c(fw_stretcher_destroy)
public func fw_stretcher_destroy(_ handle: UInt64) {
    guard let pointer = UnsafeRawPointer(bitPattern: UInt(handle)) else { return }
    Unmanaged<BridgeStretcher>.fromOpaque(pointer).release()
}

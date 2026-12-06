#pragma once
// Decodes WAV, MP3 and other formats Windows supports to interleaved 32-bit float PCM through the
// Media Foundation Source Reader, resampled to the output device rate (docs/WINDOWS_PLAN.md §9).
// No Qt here.

#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <vector>

namespace fw::audio {

struct DecodedAudio {
    std::vector<float> samples; // interleaved
    uint32_t sampleRate = 0;
    uint32_t channels = 0;
    /// The file's own format, before resampling or channel mixing.
    uint32_t nativeSampleRate = 0, nativeChannels = 0;
    uint64_t frames() const { return channels ? samples.size() / channels : 0; }
    double seconds() const { return sampleRate ? double(frames()) / sampleRate : 0; }
};

/// Starts Media Foundation for the lifetime of the object.
class MediaFoundation {
public:
    MediaFoundation();
    ~MediaFoundation();
    MediaFoundation(const MediaFoundation &) = delete;
    MediaFoundation &operator=(const MediaFoundation &) = delete;
};

/// Throws std::runtime_error with the HRESULT on failure.
DecodedAudio decodeFile(const std::wstring &path, uint32_t sampleRate, uint32_t channels);

/// Decodes a file held in memory (the show's embedded audio). `sampleRate` or `channels` 0 keep
/// the file's own. MP3 encoder delay and padding from a LAME/Xing header are removed, so the
/// samples line up with the Mac's AVFoundation decode.
DecodedAudio decodeMemory(std::span<const std::byte> bytes, uint32_t sampleRate = 0, uint32_t channels = 0);

/// Encoder delay and padding, in samples at the file's rate, from an MP3's LAME tag, and the
/// samples per frame (the tag's own frame decodes as that much silence).
struct Gapless {
    uint32_t delay = 0, padding = 0, frameSamples = 1152;
};
std::optional<Gapless> mp3Gapless(std::span<const std::byte> bytes);
/// Drops the delay and padding (converted to `audio`'s rate) that Media Foundation leaves in.
void trimGapless(DecodedAudio &audio, Gapless gapless);

/// Mono mix of `audio`, for waveform peaks.
std::vector<float> monoMix(const DecodedAudio &audio);

/// Writes `audio` as a 16-bit PCM WAV or, for a .mp3 path, a 128 kbps MP3 through the Windows MP3
/// encoder. Used to make test fixtures.
void encodeFile(const std::wstring &path, const DecodedAudio &audio);

} // namespace fw::audio

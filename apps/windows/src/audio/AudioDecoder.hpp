#pragma once
// Decodes WAV, MP3 and other formats Windows supports to interleaved 32-bit float PCM through the
// Media Foundation Source Reader, resampled to the output device rate (docs/WINDOWS_PLAN.md §9).
// No Qt here.

#include <cstdint>
#include <string>
#include <vector>

namespace fw::audio {

struct DecodedAudio {
    std::vector<float> samples; // interleaved
    uint32_t sampleRate = 0;
    uint32_t channels = 0;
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

/// Writes `audio` as a 16-bit PCM WAV or, for a .mp3 path, a 128 kbps MP3 through the Windows MP3
/// encoder. Used to make test fixtures.
void encodeFile(const std::wstring &path, const DecodedAudio &audio);

} // namespace fw::audio

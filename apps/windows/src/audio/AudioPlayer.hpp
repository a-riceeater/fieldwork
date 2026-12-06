#pragma once
// Plays the show's decoded audio through WASAPI and reports how much of the current segment has
// been heard, which the shared editor uses as its clock (docs/WINDOWS_PLAN.md §9). Each segment
// starts at a source time (negative: silence first) and rate; 0.5× and 0.75× go through the
// core's pitch-preserving stretcher. Segment changes happen with the audio thread stopped, so the
// render callback needs no locks. No Qt here.

#include "WasapiOutput.hpp"

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace fw::audio {

class AudioPlayer {
public:
    AudioPlayer();
    ~AudioPlayer();
    AudioPlayer(const AudioPlayer &) = delete;
    AudioPlayer &operator=(const AudioPlayer &) = delete;

    /// Opens the default output device; on failure returns false and says why.
    bool open(std::string *error);
    bool isOpen() const { return open_; }
    /// The format `load` expects: the device's mix rate, stereo.
    uint32_t sampleRate() const { return output_.sampleRate(); }
    uint32_t channels() const { return output_.channels(); }

    /// Replaces the audio (interleaved at `sampleRate()` and `channels()`); stops playback.
    void load(std::vector<float> samples);
    void unload();
    bool hasAudio() const { return !samples_.empty(); }

    /// Plays from `origin` source seconds at `rate`.
    void play(double origin, double rate);
    void stop();
    bool playing() const { return playing_; }

    /// Source seconds heard since `play`: the device position extrapolated to now on QPC, less
    /// the user's output latency calibration, times the rate.
    double heardSeconds(double calibration) const;

private:
    void fill(float *out, uint32_t frames);

    WasapiOutput output_;
    bool open_ = false, playing_ = false;
    std::vector<float> samples_;
    uint64_t stretcher_ = 0;
    int64_t cursor_ = 0; // next source frame at rate 1
    double rate_ = 1;
};

} // namespace fw::audio

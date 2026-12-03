#pragma once
// Shared-mode, event-driven WASAPI output whose sample clock is the transport's master clock
// (docs/WINDOWS_PLAN.md §9). The position comes from IAudioClock::GetPosition with its QPC
// timestamp, so callers can extrapolate smoothly between device updates. No Qt here.

#include <atomic>
#include <cstdint>
#include <functional>
#include <thread>

struct IAudioClient;
struct IAudioClock;
struct IAudioRenderClient;

namespace fw::audio {

class WasapiOutput {
public:
    /// Fills `frames` interleaved float frames; runs on the audio thread.
    using Fill = std::function<void(float *out, uint32_t frames)>;

    WasapiOutput();
    ~WasapiOutput();
    WasapiOutput(const WasapiOutput &) = delete;
    WasapiOutput &operator=(const WasapiOutput &) = delete;

    /// Opens the default render device; throws std::runtime_error on failure.
    void open();
    uint32_t sampleRate() const { return sampleRate_; }
    uint32_t channels() const { return channels_; }
    /// Stream latency plus one device period: how long a written frame takes to be heard.
    double latencySeconds() const { return latency_; }
    double periodSeconds() const { return period_; }

    void start(Fill fill);
    void stop();

    struct Position {
        double seconds = 0;   // frames presented since start, in seconds
        int64_t qpc100ns = 0; // QPC time of that position, 100 ns units
        bool valid = false;
    };
    /// The device's presented position, correlated with QPC.
    Position position() const;
    /// Now on the QPC clock, 100 ns units.
    static int64_t nowQpc100ns();
    uint64_t framesWritten() const { return written_.load(); }

private:
    void run();

    IAudioClient *client_ = nullptr;
    IAudioRenderClient *render_ = nullptr;
    IAudioClock *clock_ = nullptr;
    void *event_ = nullptr;
    uint64_t clockFrequency_ = 0;
    uint32_t sampleRate_ = 0, channels_ = 0, bufferFrames_ = 0;
    double latency_ = 0, period_ = 0;
    Fill fill_;
    std::thread thread_;
    std::atomic<bool> running_{false};
    std::atomic<uint64_t> written_{0};
};

} // namespace fw::audio

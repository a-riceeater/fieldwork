// W0 audio clock probe (docs/WINDOWS_PLAN.md §9, §18). Makes WAV and MP3 click-track fixtures,
// decodes them through Media Foundation, plays them through WASAPI (silently unless --audible)
// and measures what the transport depends on:
//   - decode time and onset offset (MP3 encoder delay) per format
//   - the extrapolated transport time against the device sample clock (residual, monotonicity)
//   - device clock against QPC (informational drift in ppm)
//   - pre-roll (negative start) and seek accuracy
//   fw_audio_probe [--seconds N] [--audible] [--dir DIR]

#include "AudioDecoder.hpp"
#include "WasapiOutput.hpp"

#include <objbase.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <thread>

using namespace fw::audio;

namespace {

constexpr double clickBpm = 120;

/// A click every beat (1 kHz burst, 20 ms), louder on the downbeat, over a quiet pad.
DecodedAudio makeClickTrack(uint32_t rate, double seconds) {
    DecodedAudio a;
    a.sampleRate = rate;
    a.channels = 2;
    const uint64_t frames = uint64_t(seconds * rate);
    a.samples.resize(frames * 2);
    const double beat = 60.0 / clickBpm;
    for (uint64_t i = 0; i < frames; ++i) {
        const double t = double(i) / rate;
        const double phase = std::fmod(t, beat);
        const int beatIndex = int(t / beat);
        double s = 0.02 * std::sin(2 * 3.14159265358979 * 110 * t);
        if (phase < 0.02) s += (beatIndex % 4 == 0 ? 0.8 : 0.5) * std::sin(2 * 3.14159265358979 * 1000 * phase) * (1 - phase / 0.02);
        a.samples[i * 2] = a.samples[i * 2 + 1] = float(s);
    }
    return a;
}

/// Seconds from the start to the first sample above the click threshold.
double firstOnset(const DecodedAudio &a) {
    for (uint64_t i = 0; i < a.frames(); ++i)
        if (std::abs(a.samples[i * a.channels]) > 0.25f) return double(i) / a.sampleRate;
    return -1;
}

struct Transport {
    const DecodedAudio *audio = nullptr;
    std::atomic<int64_t> nextFrame{0}; // source frame of the next frame written (negative = pre-roll)
    float gain = 0;
    double startSeconds = 0;           // transport time of device position 0

    void fill(float *out, uint32_t frames) {
        int64_t frame = nextFrame.load();
        for (uint32_t i = 0; i < frames; ++i, ++frame) {
            float l = 0, r = 0;
            if (frame >= 0 && uint64_t(frame) < audio->frames()) {
                l = audio->samples[size_t(frame) * 2] * gain;
                r = audio->samples[size_t(frame) * 2 + 1] * gain;
            }
            out[i * 2] = l;
            out[i * 2 + 1] = r;
        }
        nextFrame = frame;
    }
};

struct PlayResult {
    double maxResidualMs = 0, meanResidualMs = 0;
    double driftPpm = 0;
    bool monotonic = true;
    double firstReportedSeconds = 0;
    int samples = 0;
};

/// Plays from `start` for `seconds`, sampling the transport time every 10 ms.
PlayResult play(WasapiOutput &output, Transport &transport, double start, double seconds) {
    transport.startSeconds = start;
    transport.nextFrame = int64_t(std::llround(start * output.sampleRate()));
    output.start([&transport](float *out, uint32_t frames) { transport.fill(out, frames); });

    PlayResult result;
    WasapiOutput::Position anchor;
    double lastReported = -1e9, sumResidual = 0;
    int64_t firstQpc = 0;
    double firstDevice = 0;
    double lastDeviceMinusWall = 0;
    bool haveFirst = false;
    const auto end = std::chrono::steady_clock::now() + std::chrono::duration<double>(seconds);
    while (std::chrono::steady_clock::now() < end) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
        const int64_t now = WasapiOutput::nowQpc100ns();
        // What a frame would show: the last device position extrapolated to now on QPC.
        double reported = lastReported;
        if (anchor.valid) reported = start + anchor.seconds + (now - anchor.qpc100ns) / 1e7;
        const auto fresh = output.position();
        if (!fresh.valid || fresh.seconds <= 0) continue;
        const double truth = start + fresh.seconds + (now - fresh.qpc100ns) / 1e7;
        if (anchor.valid) {
            const double residual = std::abs(reported - truth) * 1000;
            result.maxResidualMs = std::max(result.maxResidualMs, residual);
            sumResidual += residual;
            ++result.samples;
            if (truth < lastReported - 1e-6) result.monotonic = false;
            lastReported = std::max(lastReported, truth);
        } else {
            result.firstReportedSeconds = truth;
            lastReported = truth;
        }
        anchor = fresh;
        if (!haveFirst) {
            firstQpc = fresh.qpc100ns;
            firstDevice = fresh.seconds;
            haveFirst = true;
        }
        const double wall = (fresh.qpc100ns - firstQpc) / 1e7;
        lastDeviceMinusWall = (fresh.seconds - firstDevice) - wall;
        if (wall > 1) result.driftPpm = lastDeviceMinusWall / wall * 1e6;
    }
    output.stop();
    result.meanResidualMs = result.samples ? sumResidual / result.samples : 0;
    return result;
}

} // namespace

int main(int argc, char **argv) {
    double seconds = 180;
    bool audible = false;
    std::filesystem::path dir = std::filesystem::temp_directory_path() / "fieldwork-audio-probe";
    for (int i = 1; i < argc; ++i) {
        if (!std::strcmp(argv[i], "--seconds") && i + 1 < argc) seconds = std::atof(argv[++i]);
        else if (!std::strcmp(argv[i], "--audible")) audible = true;
        else if (!std::strcmp(argv[i], "--dir") && i + 1 < argc) dir = argv[++i];
    }
    std::filesystem::create_directories(dir);
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    try {
        MediaFoundation mf;
        WasapiOutput output;
        output.open();
        std::printf("device: %u Hz, period %.2f ms, latency %.2f ms\n", output.sampleRate(), output.periodSeconds() * 1000,
                    output.latencySeconds() * 1000);

        // Fixtures at 44.1 kHz so decoding also exercises resampling to the device rate.
        const double length = std::max(seconds, 20.0) + 10;
        const auto source = makeClickTrack(44100, length);
        DecodedAudio decoded[2];
        const wchar_t *names[2] = {L"click.wav", L"click.mp3"};
        for (int f = 0; f < 2; ++f) {
            const auto path = (dir / names[f]).wstring();
            encodeFile(path, source);
            const auto t0 = std::chrono::steady_clock::now();
            decoded[f] = decodeFile(path, output.sampleRate(), 2);
            const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
            std::printf("%ls: decoded %.3f s in %.0f ms (%u Hz), length error %+.2f ms, first onset %+.2f ms\n", names[f],
                        decoded[f].seconds(), ms, decoded[f].sampleRate, (decoded[f].seconds() - length) * 1000,
                        firstOnset(decoded[f]) * 1000);
        }

        Transport transport;
        transport.audio = &decoded[0];
        transport.gain = audible ? 0.5f : 0.0f;

        const auto main = play(output, transport, 0.0, seconds);
        std::printf("play %.0f s: residual mean %.3f ms, max %.3f ms over %d samples; monotonic %s; device vs QPC %+.1f ppm\n",
                    seconds, main.meanResidualMs, main.maxResidualMs, main.samples, main.monotonic ? "yes" : "NO", main.driftPpm);

        const auto preroll = play(output, transport, -1.0, 2.0);
        std::printf("pre-roll from -1.000 s: first reported %+.3f s, residual max %.3f ms\n", preroll.firstReportedSeconds,
                    preroll.maxResidualMs);

        const auto seek = play(output, transport, 60.0, 1.0);
        std::printf("seek to 60.000 s: first reported %.3f s, residual max %.3f ms\n", seek.firstReportedSeconds, seek.maxResidualMs);

        const bool pass = main.maxResidualMs < 1.0 && main.monotonic && preroll.firstReportedSeconds < 0 &&
                          std::abs(seek.firstReportedSeconds - 60) < 0.25;
        std::printf("audio clock gate: %s\n", pass ? "PASS" : "FAIL");
        CoUninitialize();
        return pass ? EXIT_SUCCESS : EXIT_FAILURE;
    } catch (const std::exception &error) {
        std::fprintf(stderr, "FAIL: %s\n", error.what());
        return EXIT_FAILURE;
    }
}

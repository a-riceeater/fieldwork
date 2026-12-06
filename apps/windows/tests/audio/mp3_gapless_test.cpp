// MP3 encoder delay (docs/WINDOWS_PLAN.md §9). click-lame.mp3 is 2.000 s at 44.1 kHz with one
// 10 ms click starting at exactly 0.500 s, encoded by LAME (through ffmpeg) with its gapless tag.
// After trimming, the decode must be as long as the source and the click must land on its sample,
// as AVFoundation decodes it on the Mac.
//   fw_mp3_gapless_test FIXTURE_DIR

#include "AudioDecoder.hpp"

#include <objbase.h>

#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <numbers>
#include <vector>

using namespace fw::audio;

namespace {

/// Lag of `signal` against the reference click, by cross-correlation over ±3000 samples.
int clickLag(const std::vector<float> &signal, uint32_t rate) {
    const int start = int(0.5 * rate), length = int(0.01 * rate);
    std::vector<double> click(static_cast<size_t>(length));
    for (int i = 0; i < length; ++i) {
        const double t = double(i) / rate;
        click[size_t(i)] = 0.8 * std::sin(2 * std::numbers::pi * 1000 * t) * (0.5 - 0.5 * std::cos(2 * std::numbers::pi * t / 0.01));
    }
    int best = 0;
    double bestScore = -1e300;
    for (int lag = -3000; lag <= 3000; ++lag) {
        double score = 0;
        for (int i = 0; i < length; ++i) {
            const long j = long(start) + lag + i;
            if (j >= 0 && size_t(j) < signal.size()) score += signal[size_t(j)] * click[size_t(i)];
        }
        if (score > bestScore) { bestScore = score; best = lag; }
    }
    return best;
}

} // namespace

int main(int argc, char **argv) {
    if (argc < 2) { std::fprintf(stderr, "usage: fw_mp3_gapless_test FIXTURE_DIR\n"); return 2; }
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    MediaFoundation mf;
    const std::string path = std::string(argv[1]) + "/click-lame.mp3";
    std::ifstream in(path, std::ios::binary);
    const std::vector<char> raw{std::istreambuf_iterator<char>(in), {}};
    if (raw.empty()) { std::fprintf(stderr, "missing %s\n", path.c_str()); return 2; }
    const auto bytes = std::as_bytes(std::span(raw.data(), raw.size()));

    const auto gapless = mp3Gapless(bytes);
    if (!gapless) { std::printf("FAIL: no LAME tag found\n"); return 1; }
    std::printf("LAME delay %u, padding %u\n", gapless->delay, gapless->padding);

    const DecodedAudio audio = decodeMemory(bytes);
    const int lag = clickLag(monoMix(audio), audio.sampleRate);
    const long extra = long(audio.frames()) - long(2 * audio.sampleRate);
    std::printf("trimmed: %llu frames at %u Hz (%+ld against 2.000 s), click lag %+d samples\n",
                static_cast<unsigned long long>(audio.frames()), audio.sampleRate, extra, lag);

    // Also at the device rate the player asks for: the trim scales with the resampler.
    const DecodedAudio resampled = decodeMemory(bytes, 48000, 2);
    const int lag48 = clickLag(monoMix(resampled), 48000);
    const long extra48 = long(resampled.frames()) - 96000;
    std::printf("at 48 kHz: %+ld frames, click lag %+d samples\n", extra48, lag48);

    const bool ok = std::abs(lag) <= 1 && std::abs(extra) <= 1 && std::abs(lag48) <= 2 && std::abs(extra48) <= 2;
    std::printf(ok ? "PASS\n" : "FAIL\n");
    return ok ? 0 : 1;
}

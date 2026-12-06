#include "AudioPlayer.hpp"

#include <fieldwork_core.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <stdexcept>

namespace fw::audio {

AudioPlayer::AudioPlayer() = default;

AudioPlayer::~AudioPlayer() { unload(); }

bool AudioPlayer::open(std::string *error) {
    try {
        output_.open();
        open_ = true;
    } catch (const std::exception &e) {
        if (error) *error = e.what();
        open_ = false;
    }
    return open_;
}

void AudioPlayer::load(std::vector<float> samples) {
    unload();
    samples_ = std::move(samples);
    if (samples_.empty() || !open_) return;
    const int64_t frames = int64_t(samples_.size() / channels());
    if (fw_stretcher_create(samples_.data(), frames, int32_t(channels()), int32_t(sampleRate()), &stretcher_) != 0) stretcher_ = 0;
}

void AudioPlayer::unload() {
    stop();
    if (stretcher_) fw_stretcher_destroy(stretcher_);
    stretcher_ = 0;
    samples_.clear();
    samples_.shrink_to_fit();
}

void AudioPlayer::play(double origin, double rate) {
    stop();
    if (!open_ || samples_.empty()) return;
    rate_ = rate;
    cursor_ = std::llround(origin * sampleRate());
    if (stretcher_) fw_stretcher_reset(stretcher_, double(cursor_), rate);
    try {
        output_.start([this](float *out, uint32_t frames) { fill(out, frames); });
        playing_ = true;
    } catch (const std::exception &) {
        playing_ = false;
    }
}

void AudioPlayer::stop() {
    if (!playing_) return;
    output_.stop();
    playing_ = false;
}

double AudioPlayer::heardSeconds(double calibration) const {
    if (!playing_) return 0;
    const auto p = output_.position();
    if (!p.valid) return 0;
    const double played = p.seconds + double(WasapiOutput::nowQpc100ns() - p.qpc100ns) / 1e7;
    return std::max(0.0, played - calibration) * rate_;
}

void AudioPlayer::fill(float *out, uint32_t frames) {
    const uint32_t c = channels();
    if (std::abs(rate_ - 1) > 1e-9 && stretcher_) {
        fw_stretcher_render(stretcher_, out, int32_t(frames));
        return;
    }
    // Rate 1: the samples themselves, silence before the start (pre-roll) and after the end.
    const int64_t total = int64_t(samples_.size() / c);
    std::memset(out, 0, size_t(frames) * c * sizeof(float));
    const int64_t from = std::max<int64_t>(cursor_, 0), to = std::min<int64_t>(cursor_ + frames, total);
    if (from < to) std::memcpy(out + (from - cursor_) * c, samples_.data() + from * c, size_t(to - from) * c * sizeof(float));
    cursor_ += frames;
}

} // namespace fw::audio

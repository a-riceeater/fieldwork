#include "AudioDecoder.hpp"

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <shlwapi.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <stdexcept>

using Microsoft::WRL::ComPtr;

namespace fw::audio {

namespace {

void check(HRESULT hr, const char *what) {
    if (FAILED(hr)) {
        char message[160];
        std::snprintf(message, sizeof message, "%s failed (HRESULT 0x%08lx)", what, static_cast<unsigned long>(hr));
        throw std::runtime_error(message);
    }
}

ComPtr<IMFMediaType> pcmType(GUID subtype, uint32_t sampleRate, uint32_t channels, uint32_t bits) {
    ComPtr<IMFMediaType> type;
    check(MFCreateMediaType(&type), "MFCreateMediaType");
    const uint32_t block = channels * bits / 8;
    type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    type->SetGUID(MF_MT_SUBTYPE, subtype);
    type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, channels);
    type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, sampleRate);
    type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, bits);
    type->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, block);
    type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, block * sampleRate);
    type->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
    return type;
}

} // namespace

MediaFoundation::MediaFoundation() { check(MFStartup(MF_VERSION, MFSTARTUP_LITE), "MFStartup"); }
MediaFoundation::~MediaFoundation() { MFShutdown(); }

namespace {

/// Reads every sample as interleaved float; `sampleRate` or `channels` 0 keep the file's own.
DecodedAudio read(IMFSourceReader *reader, uint32_t sampleRate, uint32_t channels) {
    const DWORD stream = DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
    reader->SetStreamSelection(DWORD(MF_SOURCE_READER_ALL_STREAMS), FALSE);
    reader->SetStreamSelection(stream, TRUE);
    ComPtr<IMFMediaType> native;
    check(reader->GetNativeMediaType(stream, 0, &native), "GetNativeMediaType");
    UINT32 nativeRate = 0, nativeChannels = 0;
    native->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &nativeRate);
    native->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &nativeChannels);
    if (nativeRate == 0 || nativeChannels == 0) throw std::runtime_error("The audio stream has no sample rate or channels.");
    if (sampleRate == 0) sampleRate = nativeRate;
    if (channels == 0) channels = nativeChannels;
    check(reader->SetCurrentMediaType(stream, nullptr, pcmType(MFAudioFormat_Float, sampleRate, channels, 32).Get()),
          "SetCurrentMediaType(float)");

    DecodedAudio audio;
    audio.sampleRate = sampleRate;
    audio.channels = channels;
    audio.nativeSampleRate = nativeRate;
    audio.nativeChannels = nativeChannels;
    PROPVARIANT duration;
    PropVariantInit(&duration);
    if (SUCCEEDED(reader->GetPresentationAttribute(DWORD(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &duration)))
        audio.samples.reserve(size_t(duration.uhVal.QuadPart / 1e7 * sampleRate * channels) + 4096);
    PropVariantClear(&duration);

    for (;;) {
        DWORD flags = 0;
        ComPtr<IMFSample> sample;
        check(reader->ReadSample(stream, 0, nullptr, &flags, nullptr, &sample), "ReadSample");
        if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
        if (!sample) continue;
        ComPtr<IMFMediaBuffer> buffer;
        check(sample->ConvertToContiguousBuffer(&buffer), "ConvertToContiguousBuffer");
        BYTE *data = nullptr;
        DWORD length = 0;
        check(buffer->Lock(&data, nullptr, &length), "IMFMediaBuffer::Lock");
        const auto *floats = reinterpret_cast<const float *>(data);
        audio.samples.insert(audio.samples.end(), floats, floats + length / sizeof(float));
        buffer->Unlock();
    }
    return audio;
}

ComPtr<IMFAttributes> readerAttributes() {
    ComPtr<IMFAttributes> attributes;
    check(MFCreateAttributes(&attributes, 1), "MFCreateAttributes");
    // Lets the reader insert the resampler and channel mixer for the requested output type.
    attributes->SetUINT32(MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, TRUE);
    return attributes;
}

} // namespace

DecodedAudio decodeFile(const std::wstring &path, uint32_t sampleRate, uint32_t channels) {
    ComPtr<IMFSourceReader> reader;
    check(MFCreateSourceReaderFromURL(path.c_str(), readerAttributes().Get(), &reader), "MFCreateSourceReaderFromURL");
    return read(reader.Get(), sampleRate, channels);
}

DecodedAudio decodeMemory(std::span<const std::byte> bytes, uint32_t sampleRate, uint32_t channels) {
    if (bytes.empty() || bytes.size() > UINT_MAX) throw std::runtime_error("The audio file is empty or too large.");
    ComPtr<IStream> memory;
    memory.Attach(SHCreateMemStream(reinterpret_cast<const BYTE *>(bytes.data()), UINT(bytes.size())));
    if (!memory) throw std::runtime_error("Out of memory reading the audio.");
    ComPtr<IMFByteStream> stream;
    check(MFCreateMFByteStreamOnStream(memory.Get(), &stream), "MFCreateMFByteStreamOnStream");
    ComPtr<IMFSourceReader> reader;
    check(MFCreateSourceReaderFromByteStream(stream.Get(), readerAttributes().Get(), &reader), "MFCreateSourceReaderFromByteStream");
    DecodedAudio audio = read(reader.Get(), sampleRate, channels);
    if (const auto gapless = mp3Gapless(bytes)) trimGapless(audio, *gapless);
    return audio;
}

std::optional<Gapless> mp3Gapless(std::span<const std::byte> bytes) {
    const auto *b = reinterpret_cast<const uint8_t *>(bytes.data());
    const size_t n = bytes.size();
    size_t at = 0;
    // Skip an ID3v2 tag (syncsafe size, plus a footer when flagged).
    if (n >= 10 && b[0] == 'I' && b[1] == 'D' && b[2] == '3') {
        at = 10 + ((size_t(b[6] & 0x7F) << 21) | (size_t(b[7] & 0x7F) << 14) | (size_t(b[8] & 0x7F) << 7) | size_t(b[9] & 0x7F));
        if (b[5] & 0x10) at += 10;
    }
    if (at + 4 > n || b[at] != 0xFF || (b[at + 1] & 0xE0) != 0xE0) return std::nullopt;
    const int version = (b[at + 1] >> 3) & 3; // 3 MPEG-1, 2 MPEG-2, 0 MPEG-2.5
    const int layer = (b[at + 1] >> 1) & 3;   // 1 Layer III
    if (layer != 1 || version == 1) return std::nullopt;
    const bool mono = (b[at + 3] >> 6) == 3;
    const size_t sideInfo = version == 3 ? (mono ? 17 : 32) : (mono ? 9 : 17);
    size_t tag = at + 4 + sideInfo;
    if (tag + 8 > n) return std::nullopt;
    if (std::memcmp(b + tag, "Xing", 4) != 0 && std::memcmp(b + tag, "Info", 4) != 0) return std::nullopt;
    const uint32_t flags = (uint32_t(b[tag + 4]) << 24) | (uint32_t(b[tag + 5]) << 16) | (uint32_t(b[tag + 6]) << 8) | b[tag + 7];
    size_t lame = tag + 8;
    if (flags & 1) lame += 4;   // frames
    if (flags & 2) lame += 4;   // bytes
    if (flags & 4) lame += 100; // table of contents
    if (flags & 8) lame += 4;   // quality
    if (lame + 24 > n) return std::nullopt;
    const char *encoder = reinterpret_cast<const char *>(b + lame);
    if (std::memcmp(encoder, "LAME", 4) != 0 && std::memcmp(encoder, "Lavf", 4) != 0 && std::memcmp(encoder, "Lavc", 4) != 0)
        return std::nullopt;
    const uint8_t *d = b + lame + 21;
    Gapless g;
    g.frameSamples = version == 3 ? 1152 : 576;
    g.delay = (uint32_t(d[0]) << 4) | (d[1] >> 4);
    g.padding = (uint32_t(d[1] & 0x0F) << 8) | d[2];
    return g;
}

void trimGapless(DecodedAudio &audio, Gapless gapless) {
    if (!audio.channels || !audio.nativeSampleRate) return;
    // Measured in mp3_gapless_test: Media Foundation decodes the Xing/Info frame as a frame of
    // silence and removes 528 of the decoder's 529 samples of delay, so the music starts one frame
    // plus the encoder delay plus one sample in, and the last (padding - 529) samples are padding.
    constexpr int64_t decoderDelay = 529;
    const double scale = double(audio.sampleRate) / audio.nativeSampleRate;
    const uint64_t frames = audio.frames();
    const uint64_t head = std::min<uint64_t>(frames, uint64_t(std::llround((gapless.frameSamples + gapless.delay + 1) * scale)));
    const uint64_t tail = std::min<uint64_t>(frames - head, uint64_t(std::llround(std::max<int64_t>(0, int64_t(gapless.padding) - decoderDelay) * scale)));
    audio.samples.erase(audio.samples.end() - ptrdiff_t(tail * audio.channels), audio.samples.end());
    audio.samples.erase(audio.samples.begin(), audio.samples.begin() + ptrdiff_t(head * audio.channels));
}

std::vector<float> monoMix(const DecodedAudio &audio) {
    std::vector<float> mono(audio.frames());
    if (!audio.channels) return mono;
    const float scale = 1.0f / float(audio.channels);
    for (size_t i = 0; i < mono.size(); ++i) {
        float sum = 0;
        for (uint32_t c = 0; c < audio.channels; ++c) sum += audio.samples[i * audio.channels + c];
        mono[i] = sum * scale;
    }
    return mono;
}

void encodeFile(const std::wstring &path, const DecodedAudio &audio) {
    const bool mp3 = path.size() > 4 && _wcsicmp(path.c_str() + path.size() - 4, L".mp3") == 0;
    ComPtr<IMFSinkWriter> writer;
    check(MFCreateSinkWriterFromURL(path.c_str(), nullptr, nullptr, &writer), "MFCreateSinkWriterFromURL");
    ComPtr<IMFMediaType> output = pcmType(MFAudioFormat_PCM, audio.sampleRate, audio.channels, 16);
    if (mp3) {
        check(MFCreateMediaType(&output), "MFCreateMediaType");
        output->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
        output->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_MP3);
        output->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, audio.channels);
        output->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, audio.sampleRate);
        output->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 128000 / 8);
    }
    DWORD stream = 0;
    check(writer->AddStream(output.Get(), &stream), "AddStream");
    check(writer->SetInputMediaType(stream, pcmType(MFAudioFormat_PCM, audio.sampleRate, audio.channels, 16).Get(), nullptr),
          "SetInputMediaType");
    check(writer->BeginWriting(), "BeginWriting");

    const uint64_t chunk = audio.sampleRate / 10;
    for (uint64_t frame = 0; frame < audio.frames(); frame += chunk) {
        const uint64_t n = std::min<uint64_t>(chunk, audio.frames() - frame);
        ComPtr<IMFMediaBuffer> buffer;
        check(MFCreateMemoryBuffer(DWORD(n * audio.channels * 2), &buffer), "MFCreateMemoryBuffer");
        BYTE *data = nullptr;
        buffer->Lock(&data, nullptr, nullptr);
        auto *pcm = reinterpret_cast<int16_t *>(data);
        for (uint64_t i = 0; i < n * audio.channels; ++i)
            pcm[i] = int16_t(std::lround(std::clamp(audio.samples[frame * audio.channels + i], -1.0f, 1.0f) * 32767));
        buffer->Unlock();
        buffer->SetCurrentLength(DWORD(n * audio.channels * 2));
        ComPtr<IMFSample> sample;
        check(MFCreateSample(&sample), "MFCreateSample");
        sample->AddBuffer(buffer.Get());
        sample->SetSampleTime(LONGLONG(frame * 10'000'000 / audio.sampleRate));
        sample->SetSampleDuration(LONGLONG(n * 10'000'000 / audio.sampleRate));
        check(writer->WriteSample(stream, sample.Get()), "WriteSample");
    }
    check(writer->Finalize(), "Finalize");
}

} // namespace fw::audio

#include "AudioDecoder.hpp"

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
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

DecodedAudio decodeFile(const std::wstring &path, uint32_t sampleRate, uint32_t channels) {
    ComPtr<IMFAttributes> attributes;
    check(MFCreateAttributes(&attributes, 1), "MFCreateAttributes");
    // Lets the reader insert the resampler and channel mixer for the requested output type.
    attributes->SetUINT32(MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, TRUE);
    ComPtr<IMFSourceReader> reader;
    check(MFCreateSourceReaderFromURL(path.c_str(), attributes.Get(), &reader), "MFCreateSourceReaderFromURL");
    const DWORD stream = DWORD(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
    reader->SetStreamSelection(DWORD(MF_SOURCE_READER_ALL_STREAMS), FALSE);
    reader->SetStreamSelection(stream, TRUE);
    check(reader->SetCurrentMediaType(stream, nullptr, pcmType(MFAudioFormat_Float, sampleRate, channels, 32).Get()),
          "SetCurrentMediaType(float)");

    DecodedAudio audio;
    audio.sampleRate = sampleRate;
    audio.channels = channels;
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

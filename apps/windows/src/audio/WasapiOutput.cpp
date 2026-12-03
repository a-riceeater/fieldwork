#include "WasapiOutput.hpp"

#include <audioclient.h>
#include <avrt.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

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

} // namespace

WasapiOutput::WasapiOutput() = default;

WasapiOutput::~WasapiOutput() {
    stop();
    if (clock_) clock_->Release();
    if (render_) render_->Release();
    if (client_) client_->Release();
    if (event_) CloseHandle(event_);
}

int64_t WasapiOutput::nowQpc100ns() {
    static const int64_t frequency = [] {
        LARGE_INTEGER f;
        QueryPerformanceFrequency(&f);
        return f.QuadPart;
    }();
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return int64_t(double(now.QuadPart) * 1e7 / double(frequency));
}

void WasapiOutput::open() {
    ComPtr<IMMDeviceEnumerator> enumerator;
    check(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&enumerator)), "MMDeviceEnumerator");
    ComPtr<IMMDevice> device;
    check(enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device), "GetDefaultAudioEndpoint");
    check(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void **>(&client_)), "IAudioClient");

    WAVEFORMATEX *mix = nullptr;
    check(client_->GetMixFormat(&mix), "GetMixFormat");
    sampleRate_ = mix->nSamplesPerSec;
    CoTaskMemFree(mix);
    channels_ = 2;

    // Float stereo at the mix rate; the engine converts channels if the device has more.
    WAVEFORMATEXTENSIBLE format{};
    format.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
    format.Format.nChannels = WORD(channels_);
    format.Format.nSamplesPerSec = sampleRate_;
    format.Format.wBitsPerSample = 32;
    format.Format.nBlockAlign = WORD(channels_ * 4);
    format.Format.nAvgBytesPerSec = sampleRate_ * format.Format.nBlockAlign;
    format.Format.cbSize = sizeof(WAVEFORMATEXTENSIBLE) - sizeof(WAVEFORMATEX);
    format.Samples.wValidBitsPerSample = 32;
    format.dwChannelMask = SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
    format.SubFormat = KSDATAFORMAT_SUBTYPE_IEEE_FLOAT;

    REFERENCE_TIME defaultPeriod = 0, minimumPeriod = 0;
    check(client_->GetDevicePeriod(&defaultPeriod, &minimumPeriod), "GetDevicePeriod");
    const DWORD flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
    check(client_->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, defaultPeriod * 2, 0, &format.Format, nullptr), "IAudioClient::Initialize");
    event_ = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    check(client_->SetEventHandle(event_), "SetEventHandle");
    check(client_->GetBufferSize(&bufferFrames_), "GetBufferSize");
    check(client_->GetService(IID_PPV_ARGS(&render_)), "IAudioRenderClient");
    check(client_->GetService(IID_PPV_ARGS(&clock_)), "IAudioClock");
    check(clock_->GetFrequency(&clockFrequency_), "IAudioClock::GetFrequency");
    REFERENCE_TIME streamLatency = 0;
    client_->GetStreamLatency(&streamLatency);
    period_ = defaultPeriod / 1e7;
    latency_ = streamLatency / 1e7 + period_;
}

void WasapiOutput::start(Fill fill) {
    stop();
    fill_ = std::move(fill);
    written_ = 0;
    // Prime the whole buffer so the stream starts without a gap.
    BYTE *data = nullptr;
    check(render_->GetBuffer(bufferFrames_, &data), "GetBuffer");
    fill_(reinterpret_cast<float *>(data), bufferFrames_);
    render_->ReleaseBuffer(bufferFrames_, 0);
    written_ += bufferFrames_;
    running_ = true;
    check(client_->Start(), "IAudioClient::Start");
    thread_ = std::thread([this] { run(); });
}

void WasapiOutput::stop() {
    if (!running_.exchange(false)) return;
    SetEvent(event_);
    if (thread_.joinable()) thread_.join();
    client_->Stop();
    client_->Reset();
}

void WasapiOutput::run() {
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    DWORD taskIndex = 0;
    HANDLE task = AvSetMmThreadCharacteristicsW(L"Pro Audio", &taskIndex);
    while (running_) {
        if (WaitForSingleObject(event_, 200) != WAIT_OBJECT_0 || !running_) continue;
        UINT32 padding = 0;
        if (FAILED(client_->GetCurrentPadding(&padding))) break;
        const UINT32 frames = bufferFrames_ - padding;
        if (frames == 0) continue;
        BYTE *data = nullptr;
        if (FAILED(render_->GetBuffer(frames, &data))) break;
        fill_(reinterpret_cast<float *>(data), frames);
        render_->ReleaseBuffer(frames, 0);
        written_ += frames;
    }
    if (task) AvRevertMmThreadCharacteristics(task);
    CoUninitialize();
}

WasapiOutput::Position WasapiOutput::position() const {
    Position p;
    UINT64 position = 0, qpc = 0;
    if (!clock_ || FAILED(clock_->GetPosition(&position, &qpc))) return p;
    p.seconds = double(position) / double(clockFrequency_);
    p.qpc100ns = int64_t(qpc);
    p.valid = true;
    return p;
}

} // namespace fw::audio

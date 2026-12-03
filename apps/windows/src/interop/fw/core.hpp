#pragma once
// RAII wrappers over the FieldworkCore C ABI (packages/DrillBridge/include/fieldwork_core.h).
// No Qt here: this layer converts handles, buffers and status codes into C++ types and exceptions
// and nothing else. Behavior lives in Swift.

#include <fieldwork_core.h>

#include <cstddef>
#include <cstdint>
#include <span>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace fw {

/// A non-OK status from the core, with the JSON error message when the call returned one.
class Error : public std::runtime_error {
public:
    Error(int32_t status, const std::string &message);
    int32_t status() const noexcept { return status_; }

private:
    int32_t status_;
};

/// A buffer owned by the core; released with fw_buffer_free exactly once.
class Buffer {
public:
    Buffer() = default;
    Buffer(const Buffer &) = delete;
    Buffer &operator=(const Buffer &) = delete;
    Buffer(Buffer &&other) noexcept;
    Buffer &operator=(Buffer &&other) noexcept;
    ~Buffer();

    uint8_t **data_out() noexcept { return &data_; }
    int64_t *length_out() noexcept { return &length_; }
    std::span<const std::byte> bytes() const noexcept;
    std::string_view text() const noexcept;
    std::string str() const { return std::string(text()); }

private:
    void reset() noexcept;
    uint8_t *data_ = nullptr;
    int64_t length_ = 0;
};

/// Rows of one binary scene frame, valid until the next frame is written into the same storage.
struct FrameView {
    const fwx_frame_header *header = nullptr;
    std::span<const fwx_frame_performer> performers;
};

/// One core session. Move-only; destroying it destroys the session.
class Session {
public:
    static Session create(std::string_view title);
    static Session open(std::span<const std::byte> document, std::string *openResultJson = nullptr);
    /// W0 profiling fixture (performers × sets).
    static Session fixture(int32_t performers, int32_t sets);

    Session(const Session &) = delete;
    Session &operator=(const Session &) = delete;
    Session(Session &&other) noexcept;
    Session &operator=(Session &&other) noexcept;
    ~Session();

    uint64_t handle() const noexcept { return handle_; }

    std::string dispatch(std::string_view commandJson);
    std::string snapshot();
    std::string evaluateJson(double pulse);
    std::vector<std::byte> encode();

    // W0 preview surface (unstable).
    std::string info();
    /// Writes a frame into `storage`, growing it when needed, and returns a view of it.
    FrameView frame(double pulse, std::vector<std::byte> &storage);
    double setCurrent(int32_t index);
    uint32_t pointer(uint32_t phase, double x, double y, uint32_t modifiers, double pickRadius);
    double locate(double seconds);
    /// Min/max pairs of the movement audio's waveform over its whole length; empty without audio.
    std::vector<float> waveform(int32_t buckets);

private:
    explicit Session(uint64_t handle) noexcept : handle_(handle) {}
    uint64_t handle_ = 0;
};

/// Throws when the loaded DLL does not speak ABI version 1.
void requireAbi();

} // namespace fw

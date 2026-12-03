#include "core.hpp"

#include <utility>

namespace fw {

namespace {

const uint8_t *utf8(std::string_view text) { return reinterpret_cast<const uint8_t *>(text.data()); }

/// Extracts "error" from {"ok":false,"status":N,"error":"..."} without a JSON dependency.
std::string errorMessage(std::string_view json) {
    const auto key = json.find("\"error\":\"");
    if (key == std::string_view::npos) return std::string(json);
    std::string message;
    for (size_t i = key + 9; i < json.size() && json[i] != '"'; ++i) {
        if (json[i] == '\\' && i + 1 < json.size()) ++i;
        message.push_back(json[i]);
    }
    return message;
}

void check(int32_t status, const Buffer *buffer = nullptr) {
    if (status == FW_OK) return;
    throw Error(status, buffer ? errorMessage(buffer->text()) : std::string("FieldworkCore call failed"));
}

} // namespace

Error::Error(int32_t status, const std::string &message)
    : std::runtime_error("FieldworkCore status " + std::to_string(status) + ": " + message), status_(status) {}

Buffer::Buffer(Buffer &&other) noexcept
    : data_(std::exchange(other.data_, nullptr)), length_(std::exchange(other.length_, 0)) {}

Buffer &Buffer::operator=(Buffer &&other) noexcept {
    if (this != &other) {
        reset();
        data_ = std::exchange(other.data_, nullptr);
        length_ = std::exchange(other.length_, 0);
    }
    return *this;
}

Buffer::~Buffer() { reset(); }

void Buffer::reset() noexcept {
    if (data_) fw_buffer_free(data_, length_);
    data_ = nullptr;
    length_ = 0;
}

std::span<const std::byte> Buffer::bytes() const noexcept {
    return {reinterpret_cast<const std::byte *>(data_), static_cast<size_t>(length_)};
}

std::string_view Buffer::text() const noexcept {
    return {reinterpret_cast<const char *>(data_), static_cast<size_t>(length_)};
}

void requireAbi() {
    if (fw_abi_version() != 1) throw Error(FW_ERR_INTERNAL, "FieldworkCore.dll speaks ABI " + std::to_string(fw_abi_version()) + ", expected 1");
}

Session Session::create(std::string_view title) {
    uint64_t handle = 0;
    check(fw_session_create(utf8(title), static_cast<int64_t>(title.size()), &handle));
    return Session(handle);
}

Session Session::open(std::span<const std::byte> document, std::string *openResultJson) {
    uint64_t handle = 0;
    Buffer result;
    const auto status = fw_session_open(reinterpret_cast<const uint8_t *>(document.data()), static_cast<int64_t>(document.size()),
                                        &handle, result.data_out(), result.length_out());
    check(status, &result);
    if (openResultJson) *openResultJson = result.str();
    return Session(handle);
}

Session Session::fixture(int32_t performers, int32_t sets) {
    uint64_t handle = 0;
    check(fwx_session_create_fixture(performers, sets, &handle));
    return Session(handle);
}

Session::Session(Session &&other) noexcept : handle_(std::exchange(other.handle_, 0)) {}

Session &Session::operator=(Session &&other) noexcept {
    if (this != &other) {
        if (handle_) fw_session_destroy(handle_);
        handle_ = std::exchange(other.handle_, 0);
    }
    return *this;
}

Session::~Session() {
    if (handle_) fw_session_destroy(handle_);
}

std::string Session::dispatch(std::string_view commandJson) {
    Buffer result;
    check(fw_dispatch_command(handle_, utf8(commandJson), static_cast<int64_t>(commandJson.size()), result.data_out(), result.length_out()), &result);
    return result.str();
}

std::string Session::snapshot() {
    Buffer result;
    check(fw_get_snapshot(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

std::string Session::evaluateJson(double pulse) {
    Buffer result;
    check(fw_evaluate_scene(handle_, pulse, result.data_out(), result.length_out()), &result);
    return result.str();
}

std::vector<std::byte> Session::encode() {
    Buffer result;
    check(fw_encode_document(handle_, result.data_out(), result.length_out()), &result);
    const auto bytes = result.bytes();
    return {bytes.begin(), bytes.end()};
}

std::string Session::info() {
    Buffer result;
    check(fwx_session_info(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

FrameView Session::frame(double pulse, std::vector<std::byte> &storage) {
    int64_t size = 0;
    auto status = fwx_scene_frame(handle_, pulse, storage.data(), static_cast<int64_t>(storage.size()), &size);
    if (status == FWX_ERR_BUFFER_TOO_SMALL) {
        storage.resize(static_cast<size_t>(size));
        status = fwx_scene_frame(handle_, pulse, storage.data(), static_cast<int64_t>(storage.size()), &size);
    }
    check(status);
    FrameView view;
    view.header = reinterpret_cast<const fwx_frame_header *>(storage.data());
    if (view.header->magic != FWX_FRAME_MAGIC) throw Error(FW_ERR_INTERNAL, "Malformed scene frame");
    view.performers = {reinterpret_cast<const fwx_frame_performer *>(storage.data() + sizeof(fwx_frame_header)), view.header->performer_count};
    return view;
}

double Session::setCurrent(int32_t index) {
    double pulse = 0;
    check(fwx_set_current(handle_, index, &pulse));
    return pulse;
}

uint32_t Session::pointer(uint32_t phase, double x, double y, uint32_t modifiers, double pickRadius) {
    uint32_t changes = 0;
    check(fwx_canvas_pointer(handle_, phase, x, y, modifiers, pickRadius, &changes));
    return changes;
}

double Session::locate(double seconds) {
    double pulse = 0;
    check(fwx_locate(handle_, seconds, &pulse));
    return pulse;
}

std::vector<float> Session::waveform(int32_t buckets) {
    std::vector<float> values(static_cast<size_t>(buckets) * 2);
    int32_t pairs = 0;
    check(fwx_waveform(handle_, buckets, values.data(), &pairs));
    values.resize(static_cast<size_t>(pairs) * 2);
    return values;
}

static_assert(sizeof(fwx_frame_header) == 48, "fwx_frame_header must match the Swift layout");
static_assert(sizeof(fwx_frame_performer) == 12, "fwx_frame_performer must match the Swift layout");

} // namespace fw

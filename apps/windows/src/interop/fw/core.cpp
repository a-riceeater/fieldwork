#include "core.hpp"

#include <cstdlib>
#include <utility>

namespace fw {

namespace {

const uint8_t *utf8(std::string_view text) { return reinterpret_cast<const uint8_t *>(text.data()); }

void appendUtf8(std::string &out, uint32_t code) {
    if (code < 0x80) {
        out.push_back(char(code));
    } else if (code < 0x800) {
        out.push_back(char(0xC0 | (code >> 6)));
        out.push_back(char(0x80 | (code & 0x3F)));
    } else if (code < 0x10000) {
        out.push_back(char(0xE0 | (code >> 12)));
        out.push_back(char(0x80 | ((code >> 6) & 0x3F)));
        out.push_back(char(0x80 | (code & 0x3F)));
    } else {
        out.push_back(char(0xF0 | (code >> 18)));
        out.push_back(char(0x80 | ((code >> 12) & 0x3F)));
        out.push_back(char(0x80 | ((code >> 6) & 0x3F)));
        out.push_back(char(0x80 | (code & 0x3F)));
    }
}

/// Extracts "error" from {"ok":false,"status":N,"error":"..."} without a JSON dependency, decoding
/// its escapes (the converter's explanations have line breaks and curly quotes).
std::string errorMessage(std::string_view json) {
    const auto key = json.find("\"error\":\"");
    if (key == std::string_view::npos) return std::string(json);
    std::string message;
    const auto hex = [&](size_t at) -> uint32_t {
        if (at + 4 > json.size()) return 0xFFFD;
        const std::string digits(json.substr(at, 4));
        return uint32_t(std::strtoul(digits.c_str(), nullptr, 16));
    };
    for (size_t i = key + 9; i < json.size() && json[i] != '"'; ++i) {
        if (json[i] != '\\' || i + 1 >= json.size()) {
            message.push_back(json[i]);
            continue;
        }
        switch (json[++i]) {
        case 'n': message.push_back('\n'); break;
        case 't': message.push_back('\t'); break;
        case 'r': break;
        case 'u': {
            uint32_t code = hex(i + 1);
            i += 4;
            if (code >= 0xD800 && code < 0xDC00 && i + 6 < json.size() && json[i + 1] == '\\' && json[i + 2] == 'u') {
                const uint32_t low = hex(i + 3);
                code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
                i += 6;
            }
            appendUtf8(message, code);
            break;
        }
        default: message.push_back(json[i]); // quote, backslash, slash
        }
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
    if (fw_abi_version() != 2) throw Error(FW_ERR_INTERNAL, "FieldworkCore.dll speaks ABI " + std::to_string(fw_abi_version()) + ", expected 2");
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

// MARK: ABI v2

namespace {

FrameView frameView(const std::vector<std::byte> &storage) {
    FrameView view;
    view.header = reinterpret_cast<const fw_frame_header *>(storage.data());
    if (view.header->magic != FW_FRAME_MAGIC) throw Error(FW_ERR_INTERNAL, "Malformed scene frame");
    view.performers = {reinterpret_cast<const fw_frame_performer *>(storage.data() + sizeof(fw_frame_header)), view.header->performer_count};
    return view;
}

const uint8_t *raw(std::span<const std::byte> bytes) { return reinterpret_cast<const uint8_t *>(bytes.data()); }

} // namespace

Job::Job(Job &&other) noexcept : handle_(std::exchange(other.handle_, 0)) {}

Job &Job::operator=(Job &&other) noexcept {
    if (this != &other) {
        if (handle_) fw_job_destroy(handle_);
        handle_ = std::exchange(other.handle_, 0);
    }
    return *this;
}

Job::~Job() {
    if (handle_) fw_job_destroy(handle_);
}

void Job::run() const { check(fw_job_run(handle_)); }

void Job::cancel() const noexcept { fw_job_cancel(handle_); }

Editor Editor::open(std::span<const std::byte> document, std::string_view optionsJson, std::string *openResultJson) {
    uint64_t handle = 0;
    Buffer result;
    check(fw_editor_create(raw(document), static_cast<int64_t>(document.size()), utf8(optionsJson), static_cast<int64_t>(optionsJson.size()),
                           &handle, result.data_out(), result.length_out()),
          &result);
    if (openResultJson) *openResultJson = result.str();
    return Editor(handle);
}

Editor Editor::fixture(int32_t performers, int32_t sets) {
    uint64_t handle = 0;
    check(fwx_editor_create_fixture(performers, sets, &handle));
    return Editor(handle);
}

Editor::Editor(Editor &&other) noexcept : handle_(std::exchange(other.handle_, 0)) {}

Editor &Editor::operator=(Editor &&other) noexcept {
    if (this != &other) {
        if (handle_) fw_editor_destroy(handle_);
        handle_ = std::exchange(other.handle_, 0);
    }
    return *this;
}

Editor::~Editor() {
    if (handle_) fw_editor_destroy(handle_);
}

IntentResult Editor::intent(std::string_view json, uint32_t *changes) {
    IntentResult out;
    Buffer result;
    const auto status = fw_editor_intent(handle_, utf8(json), static_cast<int64_t>(json.size()), &out.changes, result.data_out(), result.length_out());
    if (changes) *changes = out.changes;
    check(status, &result);
    out.json = result.str();
    return out;
}

std::string Editor::state(uint32_t parts) {
    Buffer result;
    check(fw_editor_state(handle_, parts, result.data_out(), result.length_out()), &result);
    return result.str();
}

uint32_t Editor::tick(double *seconds) {
    uint32_t changes = 0;
    double now = 0;
    check(fw_editor_tick(handle_, &now, &changes));
    if (seconds) *seconds = now;
    return changes;
}

std::vector<std::byte> Editor::encode(bool markSaved) {
    Buffer result;
    check(fw_editor_encode(handle_, markSaved ? 1 : 0, result.data_out(), result.length_out()), &result);
    const auto bytes = result.bytes();
    return {bytes.begin(), bytes.end()};
}

IntentResult Editor::importAudio(std::span<const std::byte> audio, std::string_view filename) {
    IntentResult out;
    Buffer result;
    check(fw_editor_import_audio(handle_, raw(audio), static_cast<int64_t>(audio.size()), utf8(filename), static_cast<int64_t>(filename.size()),
                                 &out.changes, result.data_out(), result.length_out()),
          &result);
    out.json = result.str();
    return out;
}

std::vector<float> Editor::waveform(int32_t buckets) {
    std::vector<float> values(static_cast<size_t>(buckets) * 2);
    int32_t pairs = 0;
    check(fw_editor_waveform(handle_, buckets, values.data(), &pairs));
    values.resize(static_cast<size_t>(pairs) * 2);
    return values;
}

fw_transport_state Editor::transport() const {
    fw_transport_state state{};
    check(fw_editor_transport(handle_, &state));
    return state;
}

void Editor::clock(uint64_t serial, double heardSeconds) const { check(fw_editor_clock(handle_, serial, heardSeconds)); }

std::vector<std::byte> Editor::audio(int64_t *generation) const {
    Buffer result;
    int64_t current = 0;
    check(fw_editor_audio(handle_, &current, result.data_out(), result.length_out()));
    if (generation) *generation = current;
    const auto bytes = result.bytes();
    return {bytes.begin(), bytes.end()};
}

uint32_t Editor::audioDecoded(int64_t generation, std::span<const float> mono, double sampleRate, int32_t channels) {
    uint32_t changes = 0;
    check(fw_editor_audio_decoded(handle_, generation, mono.data(), static_cast<int64_t>(mono.size()), sampleRate, channels, &changes));
    return changes;
}

uint32_t Editor::audioFailed(int64_t generation, std::string_view message) {
    uint32_t changes = 0;
    check(fw_editor_audio_failed(handle_, generation, utf8(message), static_cast<int64_t>(message.size()), &changes));
    return changes;
}

std::vector<std::byte> Editor::coordinatePdf(std::string_view optionsJson, uint32_t *changes) {
    Buffer result;
    uint32_t bits = 0;
    const int32_t status = fw_editor_coordinate_pdf(handle_, utf8(optionsJson), static_cast<int64_t>(optionsJson.size()), &bits,
                                                    result.data_out(), result.length_out());
    if (changes) *changes = bits;
    check(status, &result);
    const auto bytes = result.bytes();
    return {bytes.begin(), bytes.end()};
}

std::string Editor::canvasAccessibility() {
    Buffer result;
    check(fw_canvas_accessibility(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

std::string Editor::announcements() {
    Buffer result;
    check(fw_editor_announcements(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

IntentResult Editor::importDecodedAudio(std::span<const std::byte> audio, std::string_view filename, double sampleRate, int64_t frames,
                                        int32_t channels) {
    IntentResult out;
    Buffer result;
    check(fw_editor_import_decoded_audio(handle_, raw(audio), static_cast<int64_t>(audio.size()), utf8(filename),
                                         static_cast<int64_t>(filename.size()), sampleRate, frames, channels, &out.changes,
                                         result.data_out(), result.length_out()),
          &result);
    out.json = result.str();
    return out;
}

FrameView Editor::frame(uint32_t timeMode, double time, std::vector<std::byte> &storage) {
    int64_t size = 0;
    auto status = fw_canvas_frame(handle_, timeMode, time, storage.data(), static_cast<int64_t>(storage.size()), &size);
    if (status == FW_ERR_BUFFER_TOO_SMALL) {
        storage.resize(static_cast<size_t>(size));
        status = fw_canvas_frame(handle_, timeMode, time, storage.data(), static_cast<int64_t>(storage.size()), &size);
    }
    check(status);
    return frameView(storage);
}

uint32_t Editor::canvasInput(const fw_canvas_event &event, bool *handled) {
    uint32_t changes = 0;
    int32_t taken = 0;
    check(fw_canvas_input(handle_, &event, &changes, &taken));
    if (handled) *handled = taken != 0;
    return changes;
}

uint32_t Editor::canvasResize(double width, double height) {
    uint32_t changes = 0;
    check(fw_canvas_resize(handle_, width, height, &changes));
    return changes;
}

uint32_t Editor::canvasCommand(uint32_t command) {
    uint32_t changes = 0;
    check(fw_canvas_command(handle_, command, &changes));
    return changes;
}

fw_canvas_view_state Editor::canvasView() const {
    fw_canvas_view_state view{};
    check(fw_canvas_view(handle_, &view));
    return view;
}

void Editor::canvasOverlay(std::vector<std::byte> &storage) const {
    int64_t size = 0;
    auto status = fw_canvas_overlay(handle_, storage.data(), static_cast<int64_t>(storage.size()), &size);
    if (status == FW_ERR_BUFFER_TOO_SMALL) {
        storage.resize(static_cast<size_t>(size));
        status = fw_canvas_overlay(handle_, storage.data(), static_cast<int64_t>(storage.size()), &size);
    }
    check(status);
    storage.resize(static_cast<size_t>(size));
}

Job Editor::takeJob() {
    uint64_t job = 0;
    check(fw_job_take(handle_, &job));
    return Job(job);
}

uint32_t Editor::commit(const Job &job) {
    uint32_t changes = 0;
    check(fw_job_commit(handle_, job.handle(), &changes));
    return changes;
}

OpenJob::OpenJob(std::span<const std::byte> document, std::string_view optionsJson) {
    check(fw_open_create(raw(document), static_cast<int64_t>(document.size()), utf8(optionsJson), static_cast<int64_t>(optionsJson.size()), &handle_));
}

OpenJob::OpenJob(OpenJob &&other) noexcept : handle_(std::exchange(other.handle_, 0)) {}

OpenJob &OpenJob::operator=(OpenJob &&other) noexcept {
    if (this != &other) {
        if (handle_) fw_open_destroy(handle_);
        handle_ = std::exchange(other.handle_, 0);
    }
    return *this;
}

OpenJob::~OpenJob() {
    if (handle_) fw_open_destroy(handle_);
}

void OpenJob::run() const { check(fw_open_run(handle_)); }

OpenJob::Progress OpenJob::progress() const {
    Progress out;
    int32_t done = 0;
    check(fw_open_progress(handle_, &out.stage, &out.fraction, &done));
    out.done = done != 0;
    return out;
}

Editor OpenJob::finish(std::string *resultJson) {
    uint64_t editor = 0;
    Buffer result;
    check(fw_open_finish(handle_, &editor, result.data_out(), result.length_out()), &result);
    if (resultJson) *resultJson = result.str();
    return Editor(editor);
}

std::string ImportJob::check(std::string_view choicesJson) {
    Buffer result;
    fw::check(fw_import_check(utf8(choicesJson), static_cast<int64_t>(choicesJson.size()), result.data_out(), result.length_out()), &result);
    return result.str();
}

ImportJob::ImportJob(std::string_view sourcePath, std::string_view choicesJson) {
    fw::check(fw_import_create(utf8(sourcePath), static_cast<int64_t>(sourcePath.size()), utf8(choicesJson),
                               static_cast<int64_t>(choicesJson.size()), &handle_));
}

ImportJob::ImportJob(ImportJob &&other) noexcept : handle_(std::exchange(other.handle_, 0)) {}

ImportJob &ImportJob::operator=(ImportJob &&other) noexcept {
    if (this != &other) {
        if (handle_) fw_import_destroy(handle_);
        handle_ = std::exchange(other.handle_, 0);
    }
    return *this;
}

ImportJob::~ImportJob() {
    if (handle_) fw_import_destroy(handle_);
}

void ImportJob::run() const { fw::check(fw_import_run(handle_)); }
void ImportJob::cancel() const { fw::check(fw_import_cancel(handle_)); }

std::string ImportJob::progress() const {
    Buffer result;
    fw::check(fw_import_progress(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

std::string ImportJob::finish() const {
    Buffer result;
    fw::check(fw_import_finish(handle_, result.data_out(), result.length_out()), &result);
    return result.str();
}

void ImportJob::realign(double offset) const {
    Buffer result;
    fw::check(fw_import_realign(handle_, offset, result.data_out(), result.length_out()), &result);
}

std::string catalog() {
    Buffer result;
    check(fw_catalog(result.data_out(), result.length_out()), &result);
    return result.str();
}

std::string inspectRecovery(std::string_view directory) {
    Buffer result;
    check(fw_recovery_inspect(utf8(directory), static_cast<int64_t>(directory.size()), result.data_out(), result.length_out()), &result);
    return result.str();
}

Editor restoreRecovery(std::string_view directory, std::string_view optionsJson, std::string *resultJson) {
    uint64_t editor = 0;
    Buffer result;
    check(fw_recovery_restore(utf8(directory), static_cast<int64_t>(directory.size()), utf8(optionsJson), static_cast<int64_t>(optionsJson.size()),
                              &editor, result.data_out(), result.length_out()),
          &result);
    if (resultJson) *resultJson = result.str();
    return Editor(editor);
}

static_assert(sizeof(fw_frame_header) == 48, "fw_frame_header must match the Swift layout");
static_assert(sizeof(fw_frame_performer) == 12, "fw_frame_performer must match the Swift layout");

} // namespace fw

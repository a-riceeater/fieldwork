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
    const fw_frame_header *header = nullptr;
    std::span<const fw_frame_performer> performers;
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

/// What an intent, tick, pointer event or job commit changed (FW_CHANGED_* bits) and its JSON result.
struct IntentResult {
    uint32_t changes = 0;
    std::string json;
};

/// An arrangement calculation taken from an editor. `run` blocks and may be called on any thread;
/// commit it back with Editor::commit on the editor's thread. Move-only; destroying it releases it.
class Job {
public:
    Job() = default;
    explicit Job(uint64_t handle) noexcept : handle_(handle) {}
    Job(const Job &) = delete;
    Job &operator=(const Job &) = delete;
    Job(Job &&other) noexcept;
    Job &operator=(Job &&other) noexcept;
    ~Job();

    explicit operator bool() const noexcept { return handle_ != 0; }
    uint64_t handle() const noexcept { return handle_; }
    void run() const;
    void cancel() const noexcept;

private:
    uint64_t handle_ = 0;
};

/// One ABI v2 editor: the shared editor controller behind a handle. Owned by the GUI thread.
class Editor {
public:
    /// Opens .fieldwork bytes, or a new show when `document` is empty. `optionsJson` may carry
    /// {"title":...,"preferences":{...}}; `openResultJson` receives {"ok":true,"readOnly":...}.
    static Editor open(std::span<const std::byte> document, std::string_view optionsJson = {}, std::string *openResultJson = nullptr);
    /// W0 profiling show (performers × sets).
    static Editor fixture(int32_t performers, int32_t sets);

    Editor(const Editor &) = delete;
    Editor &operator=(const Editor &) = delete;
    Editor(Editor &&other) noexcept;
    Editor &operator=(Editor &&other) noexcept;
    ~Editor();

    uint64_t handle() const noexcept { return handle_; }

    /// Throws fw::Error for malformed intents; the changes are still reported through `changes`.
    IntentResult intent(std::string_view json, uint32_t *changes = nullptr);
    std::string state(uint32_t parts);
    uint32_t tick(double *seconds = nullptr);
    std::vector<std::byte> encode(bool markSaved);
    IntentResult importAudio(std::span<const std::byte> audio, std::string_view filename);
    std::vector<float> waveform(int32_t buckets);

    /// The playback segment to play and the audio generation (see fw_transport_state).
    fw_transport_state transport() const;
    /// Source seconds heard since segment `serial` began.
    void clock(uint64_t serial, double heardSeconds) const;
    /// The movement's embedded audio file (empty when none); `generation` receives its generation.
    std::vector<std::byte> audio(int64_t *generation) const;
    uint32_t audioDecoded(int64_t generation, std::span<const float> mono, double sampleRate, int32_t channels);
    uint32_t audioFailed(int64_t generation, std::string_view message);
    /// Coordinate sheet PDF bytes; throws fw::Error with the core's message.
    std::vector<std::byte> coordinatePdf(std::string_view optionsJson, uint32_t *changes = nullptr);
    /// {"summary","performers":[{"name","position","selected","x","y"}]} for screen readers.
    std::string canvasAccessibility();
    /// {"announcements":[...]}: what the editor asked screen readers to say since the last call.
    std::string announcements();
    IntentResult importDecodedAudio(std::span<const std::byte> audio, std::string_view filename, double sampleRate, int64_t frames,
                                    int32_t channels);

    /// Writes a frame into `storage`, growing it when needed, and returns a view of it.
    FrameView frame(uint32_t timeMode, double time, std::vector<std::byte> &storage);
    /// Canvas input in view points (+y down); returns FW_CHANGED_* bits. `handled` is false for
    /// keys the canvas leaves to the window.
    uint32_t canvasInput(const fw_canvas_event &event, bool *handled = nullptr);
    uint32_t canvasResize(double width, double height);
    uint32_t canvasCommand(uint32_t command);
    fw_canvas_view_state canvasView() const;
    /// The overlay bytes (fw_overlay_header, then items); reuses `storage`.
    void canvasOverlay(std::vector<std::byte> &storage) const;

    /// The next arrangement job the editor started, or an empty Job.
    Job takeJob();
    uint32_t commit(const Job &job);

private:
    friend class OpenJob;
    friend Editor restoreRecovery(std::string_view, std::string_view, std::string *);
    explicit Editor(uint64_t handle) noexcept : handle_(handle) {}
    uint64_t handle_ = 0;
};

/// Opening a show off the GUI thread: construct on the GUI thread, `run` on a worker, poll
/// `progress` from the GUI thread, then `finish` there. Move-only.
class OpenJob {
public:
    struct Progress {
        int32_t stage = FW_OPEN_VERIFYING;
        double fraction = 0;
        bool done = false;
    };

    OpenJob(std::span<const std::byte> document, std::string_view optionsJson);
    OpenJob(const OpenJob &) = delete;
    OpenJob &operator=(const OpenJob &) = delete;
    OpenJob(OpenJob &&other) noexcept;
    OpenJob &operator=(OpenJob &&other) noexcept;
    ~OpenJob();

    void run() const;
    Progress progress() const;
    /// The editor, or fw::Error with the core's message. `resultJson` gets {"ok":true,"readOnly":...}.
    Editor finish(std::string *resultJson = nullptr);

private:
    uint64_t handle_ = 0;
};

/// Importing a `.3du` drill with the bundled converter: construct and poll on the GUI thread; `run`
/// and `realign` block, so call them on a worker. Move-only; destroying it cancels a running import.
class ImportJob {
public:
    /// {"ok":true} or {"ok":true,"missing":"Choose where to save the show."}.
    static std::string check(std::string_view choicesJson);

    ImportJob(std::string_view sourcePath, std::string_view choicesJson);
    ImportJob(const ImportJob &) = delete;
    ImportJob &operator=(const ImportJob &) = delete;
    ImportJob(ImportJob &&other) noexcept;
    ImportJob &operator=(ImportJob &&other) noexcept;
    ~ImportJob();

    void run() const;
    void cancel() const;
    /// {"ok":true,"step":"Converting the drill…","done":false}
    std::string progress() const;
    /// {"ok":true,"report":{...}} or {"ok":true,"cancelled":true}; fw::Error explains a failure.
    std::string finish() const;
    void realign(double offset) const;

private:
    uint64_t handle_ = 0;
};

/// Field and instrument presets for the New Show flow (JSON).
std::string catalog();

/// {"empty":true} or {"title","file","changes","partial"} for a leftover journal directory.
std::string inspectRecovery(std::string_view directory);
/// An unsaved editor holding the recovered show.
Editor restoreRecovery(std::string_view directory, std::string_view optionsJson, std::string *resultJson = nullptr);

/// Throws when the loaded DLL does not speak ABI version 2.
void requireAbi();

} // namespace fw

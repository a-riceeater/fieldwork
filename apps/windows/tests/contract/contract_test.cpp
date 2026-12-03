// Contract test for the C++ wrappers over FieldworkCore (W0: "Swift DLL from C++").
// Runs without Qt. Exits non-zero on the first failed expectation; prints frame timings.

#include "fw/core.hpp"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <span>
#include <thread>
#include <string>
#include <vector>

namespace {

int failures = 0;

void expect(bool condition, const char *what) {
    if (!condition) {
        std::fprintf(stderr, "FAIL: %s\n", what);
        ++failures;
    }
}

bool contains(const std::string &text, const char *needle) { return text.find(needle) != std::string::npos; }

void abiAndCommands() {
    fw::requireAbi();
    auto session = fw::Session::create("Contract");
    session.dispatch(R"({"type":"addSection","name":"Trumpet","prefix":"T","count":4})");
    session.dispatch(R"({"type":"placeLine","set":0,"x0":-6,"y0":0,"x1":6,"y1":0})");
    session.dispatch(R"({"type":"addSet","after":0,"counts":16})");
    const auto result = session.dispatch(R"({"type":"movePerformer","set":1,"performer":"T1","x":-6,"y":8})");
    expect(contains(result, "\"ok\":true"), "movePerformer succeeds");
    expect(contains(session.evaluateJson(8), "\"y\":4"), "T1 is halfway at count 8");

    try {
        session.dispatch(R"({"type":"nonsense"})");
        expect(false, "unknown command throws");
    } catch (const fw::Error &error) {
        expect(error.status() == FW_ERR_INVALID_ARGUMENT, "unknown command is an invalid argument");
        expect(contains(error.what(), "Unknown command type"), "error message comes from the core");
    }

    // Round trip through the document format.
    const auto bytes = session.encode();
    expect(bytes.size() > 4 && bytes[0] == std::byte{'P'} && bytes[1] == std::byte{'K'}, "encode returns a ZIP container");
    auto reopened = fw::Session::open(bytes);
    expect(contains(reopened.snapshot(), "\"title\":\"Contract\""), "reopened document keeps its title");

    // Moving a session transfers ownership exactly once.
    auto moved = std::move(reopened);
    expect(moved.handle() != 0 && reopened.handle() == 0, "move leaves the source empty");
}

void dragThroughTheBridge() {
    auto session = fw::Session::fixture(10, 3);
    session.setCurrent(1);
    std::vector<std::byte> storage;
    auto frame = session.frame(8, storage);
    const auto &first = frame.performers[0];
    expect(first.flags & FWX_PERFORMER_PLACED, "first performer is placed");
    const double x = first.x, y = first.y;
    const auto revision = frame.header->revision;

    expect(session.pointer(FWX_POINTER_DOWN, x, y, 0, 0.5) == FWX_CHANGED_SELECTION, "pointer down selects");
    expect(session.pointer(FWX_POINTER_MOVE, x + 3, y, 0, 0.5) == FWX_CHANGED_PREVIEW, "pointer move previews");
    frame = session.frame(8, storage);
    expect(frame.header->drag_dx > 2 && frame.header->revision == revision, "drag previews without committing");
    expect(frame.performers[0].flags & FWX_PERFORMER_SELECTED, "frame marks the selection");
    expect(session.pointer(FWX_POINTER_UP, x + 3, y, 0, 0.5) == (FWX_CHANGED_DOCUMENT | FWX_CHANGED_PREVIEW), "pointer up commits");
    frame = session.frame(8, storage);
    expect(frame.header->revision == revision + 1, "one revision per drag");
    expect(std::abs(frame.performers[0].x - (x + 5 * 0.5715)) < 1e-3, "drag snaps to whole steps");
    session.dispatch(R"({"type":"undo"})");
    frame = session.frame(8, storage);
    expect(std::abs(frame.performers[0].x - x) < 1e-4, "undo restores the position");
}

void editorIntentsAndState() {
    std::string opened;
    auto editor = fw::Editor::open({}, R"({"title":"Editor Contract"})", &opened);
    expect(contains(opened, "\"readOnly\":null"), "a new show is editable");
    expect(contains(editor.state(FW_PART_DOCUMENT), "\"title\":\"Editor Contract\""), "document part has the title");

    uint32_t changes = 0;
    editor.intent(R"({"type":"addSection","name":"Trumpet","prefix":"T","count":4,"symbol":"circle"})", &changes);
    expect(changes & FW_CHANGED_DOCUMENT, "adding a section changes the document");
    editor.intent(R"({"type":"addSet","counts":8})", &changes);
    expect((changes & FW_CHANGED_DOCUMENT) && (changes & FW_CHANGED_CURRENT_SET), "add set changes the document and the current set");
    expect(contains(editor.state(FW_PART_INSPECTOR), "\"currentSet\":1"), "the new set is current");
    expect(contains(editor.state(FW_PART_TOOLBAR), "\"canUndo\":true"), "the edit can be undone");

    editor.intent(R"({"type":"preference","key":"alwaysShowLabels","value":true})", &changes);
    expect(contains(editor.state(FW_PART_PREFERENCES), "\"FieldworkAlwaysShowLabels\":true"), "preferences reach the frontend to persist");

    try {
        editor.intent(R"({"type":"nonsense"})", &changes);
        expect(false, "unknown intent throws");
    } catch (const fw::Error &error) {
        expect(error.status() == FW_ERR_INVALID_ARGUMENT, "unknown intent is an invalid argument");
    }

    const auto bytes = editor.encode(true);
    expect(contains(editor.state(FW_PART_STATUS), "\"dirty\":false"), "encoding for save marks the editor clean");
    auto reopened = fw::Editor::open(bytes);
    expect(contains(reopened.state(FW_PART_DOCUMENT), "\"Trumpet\""), "reopened editor keeps the roster");
    expect(!reopened.takeJob(), "no job is pending");
}

void editorDragAndFrames() {
    auto editor = fw::Editor::fixture(10, 3);
    editor.intent(R"({"type":"selectSet","index":1})");
    std::vector<std::byte> storage;
    auto frame = editor.frame(FW_FRAME_EDITOR, 0, storage);
    expect(frame.header->set_index == 1 && frame.header->performer_count == 10, "frame shows the current set");
    const double x = frame.performers[0].x, y = frame.performers[0].y;
    const auto revision = frame.header->revision;

    // Canvas input arrives in view points (+y down); the core owns the transform.
    expect(editor.canvasResize(1000, 600) & FW_CHANGED_CANVAS_VIEW, "the first size fits the field");
    const auto view = editor.canvasView();
    expect(view.scale > 0 && (view.flags & FW_VIEW_FOLLOWS_FIT), "the view follows the field fit");
    auto event = [&](uint32_t kind, double wx, double wy, uint32_t modifiers = 0) {
        fw_canvas_event e{};
        e.kind = kind;
        e.modifiers = modifiers;
        e.x = 500 + (wx - view.center_x) * view.scale;
        e.y = 300 - (wy - view.center_y) * view.scale;
        e.clicks = 1;
        return editor.canvasInput(e);
    };
    expect(event(FW_CANVAS_POINTER_DOWN, x, y) & FW_CHANGED_SELECTION, "pointer down selects");
    expect(event(FW_CANVAS_POINTER_DRAG, x + 3, y) & FW_CHANGED_DRAG, "pointer drag previews");
    frame = editor.frame(FW_FRAME_EDITOR, 0, storage);
    expect(frame.header->drag_dx > 2 && frame.header->revision == revision, "drag previews without committing");
    expect(event(FW_CANVAS_POINTER_UP, x + 3, y) & FW_CHANGED_DOCUMENT, "pointer up commits");
    frame = editor.frame(FW_FRAME_EDITOR, 0, storage);
    expect(frame.header->revision == revision + 1, "one revision per drag");
    expect(std::abs(frame.performers[0].x - (x + 3)) < 0.3, "the drag lands near the pointer, snapped");

    // A press off the performers draws a selection box in the overlay.
    event(FW_CANVAS_POINTER_DOWN, view.center_x - 200, view.center_y + 200);
    expect(event(FW_CANVAS_POINTER_DRAG, view.center_x - 190, view.center_y + 190) & FW_CHANGED_OVERLAY, "box drag redraws the overlay");
    std::vector<std::byte> overlay;
    editor.canvasOverlay(overlay);
    fw_overlay_header header{};
    std::memcpy(&header, overlay.data(), sizeof header);
    expect(header.magic == FW_OVERLAY_MAGIC && header.size == overlay.size() && header.over_count >= 1, "overlay has the box");
    event(FW_CANVAS_CANCEL, 0, 0);
    expect(editor.canvasCommand(FW_CANVAS_ZOOM_IN) & FW_CHANGED_CANVAS_VIEW, "zoom in moves the view");
    expect(!(editor.canvasView().flags & FW_VIEW_FOLLOWS_FIT), "a zoomed view stops following the fit");
    editor.intent(R"({"type":"undo"})");
    frame = editor.frame(FW_FRAME_EDITOR, 0, storage);
    expect(std::abs(frame.performers[0].x - x) < 1e-4, "undo restores the position");

    editor.intent(R"({"type":"play"})");
    double seconds = -1;
    editor.tick(&seconds);
    expect(seconds >= 0, "ticks report the playhead");
    editor.intent(R"({"type":"pause"})");
}

std::string jsonPath(const std::filesystem::path &path) {
    std::string out;
    for (char c : path.generic_string()) out += c == '"' ? std::string("\\\"") : std::string(1, c);
    return out;
}

void documentsAndRecovery() {
    // A new show from the New Show flow's choices, opened on a worker with progress.
    fw::OpenJob job({}, R"({"newShow":{"title":"Opener","sections":[{"name":"Trumpet","prefix":"T","count":4}],"setCount":2}})");
    std::thread worker([&job] { job.run(); });
    worker.join();
    expect(job.progress().done, "the open job finishes");
    auto created = job.finish();
    expect(contains(created.state(FW_PART_DOCUMENT), "\"title\":\"Opener\""), "the new show has its title");

    // Unsaved changes survive a crash through the journal.
    const auto root = std::filesystem::temp_directory_path() / "fw-contract-recovery";
    std::filesystem::remove_all(root);
    const auto journal = root / "a";
    {
        auto editor = fw::Editor::open(created.encode(false), "{\"recoveryDirectory\":\"" + jsonPath(journal) + "\"}");
        editor.intent(R"({"type":"renameShow","title":"Unsaved"})");
        const auto info = fw::inspectRecovery(journal.generic_string());
        expect(contains(info, "\"changes\":1"), "the journal holds the unsaved change");
        std::string restored;
        auto recovered = fw::restoreRecovery(journal.generic_string(), "{\"recoveryDirectory\":\"" + jsonPath(root / "b") + "\"}", &restored);
        expect(contains(recovered.state(FW_PART_STATUS), "\"title\":\"Unsaved\""), "recovery restores the change");
        expect(contains(recovered.state(FW_PART_STATUS), "\"dirty\":true"), "a recovered show is unsaved");
    } // clean close
    expect(contains(fw::inspectRecovery(journal.generic_string()), "\"empty\":true"), "a clean close discards the journal");
    std::filesystem::remove_all(root);

    try {
        auto bad = fw::OpenJob(std::as_bytes(std::span("junk", 4)), {});
        bad.run();
        bad.finish();
        expect(false, "opening junk throws");
    } catch (const fw::Error &error) {
        expect(error.status() == FW_ERR_DECODE_FAILED, "junk is a decode failure");
    }
}

void frameTimings() {
    auto session = fw::Session::fixture(350, 150);
    std::vector<std::byte> storage;
    session.frame(0, storage); // warm-up builds the cached evaluator
    std::vector<double> micros;
    const int frames = 600;
    for (int i = 0; i < frames; ++i) {
        const auto start = std::chrono::steady_clock::now();
        const auto frame = session.frame(i * 2.0 + 0.37, storage);
        micros.push_back(std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count());
        if (frame.header->performer_count != 350) expect(false, "frame has 350 performers");
    }
    std::sort(micros.begin(), micros.end());
    std::printf("350x150 frame through C++: median %.1f us, p99 %.1f us, max %.1f us (%zu bytes)\n",
                micros[frames / 2], micros[frames * 99 / 100], micros.back(), storage.size());
    expect(micros[frames * 99 / 100] < 2000, "p99 frame under 2 ms");
}

} // namespace

int main() {
    try {
        abiAndCommands();
        dragThroughTheBridge();
        editorIntentsAndState();
        editorDragAndFrames();
        documentsAndRecovery();
        frameTimings();
    } catch (const std::exception &error) {
        std::fprintf(stderr, "FAIL: unexpected exception: %s\n", error.what());
        return EXIT_FAILURE;
    }
    if (failures) return EXIT_FAILURE;
    std::puts("contract: all expectations passed");
    return EXIT_SUCCESS;
}

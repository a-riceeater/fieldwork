/*
 * fieldwork_core.h — C ABI of the portable Fieldwork core (ABI version 2).
 *
 * Exported by FieldworkCore.dll (Windows) built from packages/DrillBridge.
 *
 * Contract
 *  - Only fixed-width primitives, byte buffers and opaque 64-bit session handles
 *    cross the boundary. No Swift objects, strings or collections are exposed.
 *  - Text and structured data are UTF-8 JSON byte buffers (not NUL-terminated).
 *  - Every buffer returned through (out_data, out_length) is owned by the core.
 *    Release it exactly once with fw_buffer_free(data, length). Never free it
 *    with another allocator. A NULL out_data pointer skips the buffer.
 *  - Every function returns an explicit status; on failure the returned buffer
 *    (when requested) holds {"ok":false,"status":N,"error":"..."}. Swift errors
 *    never unwind across the boundary.
 *  - Threading: calls on one session are serialized internally by a lock and
 *    may come from any thread. An editor (ABI v2) belongs to one thread, the
 *    frontend's GUI thread; only fw_job_run and fw_job_cancel run elsewhere.
 *    The core never calls back into the frontend.
 *  - A failed command leaves the session (and any document) unchanged.
 */
#ifndef FIELDWORK_CORE_H
#define FIELDWORK_CORE_H

#include <stdint.h>

#ifdef _WIN32
#define FW_API __declspec(dllimport)
#else
#define FW_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

enum {
    FW_OK = 0,
    FW_ERR_INVALID_ARGUMENT = 1,
    FW_ERR_INVALID_HANDLE = 2,
    FW_ERR_COMMAND_FAILED = 3,
    FW_ERR_DECODE_FAILED = 4,
    FW_ERR_INTERNAL = 5
};

/* Returns the ABI version. Callers must check it before any other call. */
FW_API uint32_t fw_abi_version(void);

/* Creates a new show (one movement, 4/4 counts-only timeline, empty preset). */
FW_API int32_t fw_session_create(const uint8_t *title_utf8, int64_t title_length, uint64_t *out_handle);

/* Opens a .fieldwork document from bytes. The bytes are copied; nothing is written. */
FW_API int32_t fw_session_open(const uint8_t *document, int64_t length, uint64_t *out_handle,
                               uint8_t **out_data, int64_t *out_length);

FW_API void fw_session_destroy(uint64_t handle);

/*
 * Applies one JSON command as one undoable transaction, for example
 *   {"type":"addSection","name":"Trumpet","prefix":"T","count":8}
 *   {"type":"placeLine","set":0,"x0":-10,"y0":0,"x1":10,"y1":0}
 *   {"type":"addSet","after":0,"counts":16}
 *   {"type":"movePerformer","set":1,"performer":"T1","x":2.5,"y":-4}
 *   {"type":"undo"}
 * Coordinates are meters from field center (+x audience right, +y back sideline).
 */
FW_API int32_t fw_dispatch_command(uint64_t handle, const uint8_t *json, int64_t length,
                                   uint8_t **out_data, int64_t *out_length);

/* JSON summary: title, revision, dirty flag, field, performers and sets. */
FW_API int32_t fw_get_snapshot(uint64_t handle, uint8_t **out_data, int64_t *out_length);

/* Evaluated positions at a count position (0 = movement start), as JSON. */
FW_API int32_t fw_evaluate_scene(uint64_t handle, double pulse, uint8_t **out_data, int64_t *out_length);

/* Encodes the session as .fieldwork bytes (ZIP container). */
FW_API int32_t fw_encode_document(uint64_t handle, uint8_t **out_data, int64_t *out_length);

FW_API void fw_buffer_free(uint8_t *data, int64_t length);

/* ===================================================================================== *
 * ABI v2 — the editor (docs/WINDOWS_PLAN.md §5). One editor is the shared FieldworkEditor
 * controller, the same editing code the Mac app runs. The frontend sends intents, applies
 * the returned change masks by re-reading only the state parts they name, and draws frames.
 * ===================================================================================== */

#define FW_ERR_BUFFER_TOO_SMALL 6

/* Change bits returned by intents, ticks, pointer events and job commits. */
enum {
    FW_CHANGED_DOCUMENT = 1 << 0,
    FW_CHANGED_SELECTION = 1 << 1,
    FW_CHANGED_CURRENT_SET = 1 << 2,
    FW_CHANGED_TOOL = 1 << 3,
    FW_CHANGED_PLAYBACK = 1 << 4,
    FW_CHANGED_PLAYHEAD = 1 << 5,
    FW_CHANGED_AUDIO = 1 << 6,
    FW_CHANGED_VIEW = 1 << 7,
    FW_CHANGED_DRAFT = 1 << 8,
    FW_CHANGED_NOTES = 1 << 9,
    FW_CHANGED_STATUS = 1 << 10,
    FW_CHANGED_ALERT = 1 << 11,
    FW_CHANGED_CONFLICT = 1 << 12,
    FW_CHANGED_TOUR = 1 << 13,
    FW_CHANGED_JOB = 1 << 14,          /* an arrangement job started or ended: call fw_job_take */
    FW_CHANGED_CANVAS_REQUEST = 1 << 15,
    FW_CHANGED_PRESENTATION = 1 << 16,
    FW_CHANGED_DRAG = 1 << 24,         /* transient drag preview; redraw only */
    FW_CHANGED_CANVAS_VIEW = 1 << 25,  /* the transform moved: re-read fw_canvas_view */
    FW_CHANGED_OVERLAY = 1 << 26,      /* re-read fw_canvas_overlay */
    FW_CHANGED_CURSOR = 1 << 27        /* re-read the cursor from fw_canvas_view */
};

/* State parts for fw_editor_state; the JSON object has one key per requested part. */
enum {
    FW_PART_DOCUMENT = 1,     /* "document": field, roster, sets (with "detail"), timing marks, audio, warnings */
    FW_PART_INSPECTOR = 2,    /* "inspector": current set, selection indices, editable, unplaced, draft */
    FW_PART_STATUS = 4,       /* "status": message, audio status, arranging, dirty */
    FW_PART_TOOLBAR = 8,      /* "toolbar": tool, snap, axis lock, view preferences, undo/redo names */
    FW_PART_ALERTS = 16,      /* "alerts": alert, timing conflict with option labels, draft exit */
    FW_PART_TOUR = 32,        /* "tour": active step */
    FW_PART_PLAYBACK = 64,    /* "playback": playing, seconds, pulse, rate */
    FW_PART_PREFERENCES = 128, /* "preferences": per-user values for the frontend to persist */
    FW_PART_CONTEXT = 256      /* "context": inspector contexts: note, performer, group, forms, path, timing, issues */
};

/* Frame time modes for fw_canvas_frame. */
enum { FW_FRAME_EDITOR = 0, FW_FRAME_PULSE = 1, FW_FRAME_SECONDS = 2 };

/*
 * Canvas input (the shared CanvasInteraction): events in view points, +y down, origin top left.
 * Modifiers are semantic: SHIFT and COMMAND (Ctrl) extend the selection, OPTION (Alt) bypasses
 * snapping and nudges finely, PAN makes a press pan (the middle button). REPEAT marks an
 * auto-repeated key; PRECISE a pixel-precise scroll (a touchpad) that pans instead of zooming.
 */
enum {
    FW_CANVAS_POINTER_DOWN = 0, FW_CANVAS_POINTER_DRAG = 1, FW_CANVAS_POINTER_UP = 2, FW_CANVAS_POINTER_HOVER = 3,
    FW_CANVAS_POINTER_EXIT = 4, FW_CANVAS_WHEEL = 5, FW_CANVAS_MAGNIFY = 6, FW_CANVAS_KEY_DOWN = 7, FW_CANVAS_KEY_UP = 8,
    FW_CANVAS_CANCEL = 9
};
enum { FW_MOD_SHIFT = 1, FW_MOD_COMMAND = 2, FW_MOD_OPTION = 4, FW_MOD_PAN = 8, FW_MOD_REPEAT = 16, FW_MOD_PRECISE = 32 };
enum {
    FW_KEY_LEFT = 0, FW_KEY_RIGHT = 1, FW_KEY_UP = 2, FW_KEY_DOWN = 3, FW_KEY_ESCAPE = 4, FW_KEY_DELETE = 5,
    FW_KEY_RETURN = 6, FW_KEY_SPACE = 7,
    /* Single-key tool shortcuts (V, L, A, T, C) with no modifiers while the canvas has focus. */
    FW_KEY_TOOL_SELECT = 8, FW_KEY_TOOL_LINE = 9, FW_KEY_TOOL_ARC = 10, FW_KEY_TOOL_TEXT = 11, FW_KEY_TOOL_CURVE = 12
};
enum {
    FW_CANVAS_FIT_FIELD = 0, FW_CANVAS_FIT_SELECTION = 1, FW_CANVAS_ZOOM_IN = 2, FW_CANVAS_ZOOM_OUT = 3,
    FW_CANVAS_FINISH_CURVE = 4, FW_CANVAS_CANCEL_CURVE = 5
};
enum { FW_CURSOR_ARROW = 0, FW_CURSOR_CROSSHAIR = 1, FW_CURSOR_POINTING_HAND = 2, FW_CURSOR_OPEN_HAND = 3, FW_CURSOR_CLOSED_HAND = 4 };
enum { FW_VIEW_FOLLOWS_FIT = 1, FW_VIEW_CURVE_CONTROLS = 2, FW_VIEW_DRAGGING = 4 };

typedef struct fw_canvas_event {
    uint32_t kind;      /* FW_CANVAS_* */
    uint32_t modifiers; /* FW_MOD_* */
    double x, y;        /* view points */
    double dx, dy;      /* wheel: points (precise) or notches, +dy away from the user; magnify: dx */
    int32_t clicks;     /* 1 for a single click, 2 for a double click */
    uint32_t key;       /* FW_KEY_* for key events */
} fw_canvas_event;

typedef struct fw_canvas_view_state {
    double scale;              /* view points per meter */
    double center_x, center_y; /* field point at the view's center, meters, +y toward the back sideline */
    uint32_t cursor;           /* FW_CURSOR_* */
    uint32_t flags;            /* FW_VIEW_* */
    uint32_t curve_points;     /* points placed with the curve tool */
    uint32_t reserved;
} fw_canvas_view_state;

/*
 * The overlay: everything drawn besides the field and the dots, in view points (+y down).
 * Header {magic, size, under_count, over_count}, then items; `under_count` items draw beneath the
 * dots, the rest above. Polylines are followed by `count` x,y float pairs; text by `count` UTF-8
 * bytes padded to 4. Colors pack role << 24 | section << 8 | alpha (0 = none); text flags hold
 * the style; a polyline's 0x100 flag closes it. Circle and symbol radius is `w`. Text: size in `width`,
 * (x, y) the bottom left of a line box ceil(1.25 size) tall, `w` a width to condense it into (0: none).
 */
#define FW_OVERLAY_MAGIC 0x314F5746u /* "FWO1" little-endian */
enum { FW_OVERLAY_POLYLINE = 1, FW_OVERLAY_CIRCLE = 2, FW_OVERLAY_RECT = 3, FW_OVERLAY_TEXT = 4, FW_OVERLAY_SYMBOL = 5 };
enum { FW_COLOR_ACCENT = 1, FW_COLOR_INK = 2, FW_COLOR_WARNING = 3, FW_COLOR_WHITE = 4, FW_COLOR_BLACK = 5, FW_COLOR_SECTION = 6, FW_COLOR_GRAY = 7 };
enum { FW_TEXT_REGULAR = 0, FW_TEXT_MONO = 1, FW_TEXT_ITALIC = 2, FW_TEXT_CAPTION = 3 };

typedef struct fw_overlay_header {
    uint32_t magic, size, under_count, over_count;
} fw_overlay_header;

typedef struct fw_overlay_item {
    uint16_t kind, flags;
    uint32_t stroke, fill;
    float width, dash_on, dash_off;
    float x, y, w, h;
    uint32_t count, reserved;
} fw_overlay_item;

#define FW_FRAME_MAGIC 0x31465746u /* "FWF1" little-endian */
enum { FW_PERFORMER_PLACED = 1, FW_PERFORMER_MOVING = 2, FW_PERFORMER_SELECTED = 4 };

typedef struct fw_frame_header {
    uint32_t magic;           /* FW_FRAME_MAGIC */
    uint32_t size;            /* bytes written, header included */
    uint32_t performer_count; /* rows that follow, in roster order */
    uint32_t set_index;       /* last set at or before the pulse */
    uint64_t revision;        /* document revision the frame was evaluated from */
    double pulse;
    double progress;          /* through the current move, 0...1 */
    float drag_dx, drag_dy;   /* preview offset of selected performers while dragging, meters */
} fw_frame_header;            /* 48 bytes */

typedef struct fw_frame_performer {
    float x, y;               /* meters from field center; NaN unless placed */
    uint16_t color_index;     /* section palette index */
    uint8_t symbol;           /* 0 circle, 1 cross, 2 square, 3 triangle, 4 diamond, 5 slash */
    uint8_t flags;            /* FW_PERFORMER_* */
} fw_frame_performer;         /* 12 bytes */

/*
 * Opens `document` (.fieldwork bytes; length 0 creates a new show). `options` is optional JSON:
 *   {"title":"New Show","preferences":{...values from FW_PART_PREFERENCES...}}
 * The result buffer holds {"ok":true,"readOnly":null|"reason"}.
 */
FW_API int32_t fw_editor_create(const uint8_t *document, int64_t length, const uint8_t *options, int64_t options_length,
                                uint64_t *out_editor, uint8_t **out_data, int64_t *out_length);
FW_API void fw_editor_destroy(uint64_t editor);

/*
 * Applies one JSON intent, for example
 *   {"type":"selectSet","index":3}   {"type":"addSet","counts":16}   {"type":"undo"}
 *   {"type":"select","performers":[0,4],"additive":false}   {"type":"nudge","dx":1,"dy":0}
 *   {"type":"tool","tool":"line"}   {"type":"preference","key":"alwaysShowLabels","value":true}
 *   {"type":"play"}   {"type":"seek","seconds":12.5}   {"type":"placeSelection","shape":"arc"}
 * Sets, performers and sections are indices. Refusals the editor reports itself (read-only,
 * timing conflicts) arrive through FW_PART_STATUS and FW_PART_ALERTS with FW_OK; malformed
 * intents return FW_ERR_INVALID_ARGUMENT. `out_changes` receives FW_CHANGED_* bits either way.
 */
FW_API int32_t fw_editor_intent(uint64_t editor, const uint8_t *json, int64_t length, uint32_t *out_changes,
                                uint8_t **out_data, int64_t *out_length);
/* JSON of the FW_PART_* parts in `parts`. */
FW_API int32_t fw_editor_state(uint64_t editor, uint32_t parts, uint8_t **out_data, int64_t *out_length);
/* Samples the playback clock; call once per displayed frame while playing. */
FW_API int32_t fw_editor_tick(uint64_t editor, double *out_seconds, uint32_t *out_changes);
/* .fieldwork bytes of the show; a non-zero `mark_saved` marks the editor clean. */
FW_API int32_t fw_editor_encode(uint64_t editor, int32_t mark_saved, uint8_t **out_data, int64_t *out_length);
/* Embeds audio in the current movement (WAV in this build). */
FW_API int32_t fw_editor_import_audio(uint64_t editor, const uint8_t *audio, int64_t length, const uint8_t *name_utf8,
                                      int64_t name_length, uint32_t *out_changes, uint8_t **out_data, int64_t *out_length);
/* `buckets` min/max pairs of the movement audio's waveform; `out_count` receives the pairs written. */
FW_API int32_t fw_editor_waveform(uint64_t editor, int32_t buckets, float *out, int32_t *out_count);

/*
 * Audio the frontend plays itself (docs/WINDOWS_PLAN.md §9). The editor owns the clock: every play,
 * seek, stop or rate change while playing starts a segment with a new `serial`. The frontend plays
 * from `origin_seconds` at `rate` and, before each fw_editor_tick, reports with fw_editor_clock how
 * many source seconds of that segment have been heard. Without reports a monotonic clock keeps time.
 */
typedef struct fw_transport_state {
    uint64_t serial;
    double origin_seconds;    /* negative is pre-roll */
    double rate;
    int32_t playing;
    int32_t needs_decode;     /* the core cannot decode this audio: report fw_editor_audio_decoded */
    int64_t audio_generation; /* changes whenever the movement's audio is replaced or reloaded */
} fw_transport_state;         /* 40 bytes */

FW_API int32_t fw_editor_transport(uint64_t editor, fw_transport_state *out_state);
FW_API int32_t fw_editor_clock(uint64_t editor, uint64_t serial, double heard_seconds);
/* The movement's embedded audio file (length 0 when none) and its generation. */
FW_API int32_t fw_editor_audio(uint64_t editor, int64_t *out_generation, uint8_t **out_data, int64_t *out_length);
/* For needs_decode audio: mono samples for the waveform and the decoded format. */
FW_API int32_t fw_editor_audio_decoded(uint64_t editor, int64_t generation, const float *mono, int64_t frames,
                                       double sample_rate, int32_t channels, uint32_t *out_changes);
/* The audio could not be decoded or played; `message` is shown as the audio status. */
FW_API int32_t fw_editor_audio_failed(uint64_t editor, int64_t generation, const uint8_t *message_utf8, int64_t length,
                                      uint32_t *out_changes);
/* Embeds audio the frontend decoded (MP3) with its format. */
FW_API int32_t fw_editor_import_decoded_audio(uint64_t editor, const uint8_t *audio, int64_t length, const uint8_t *name_utf8,
                                              int64_t name_length, double sample_rate, int64_t frame_count, int32_t channels,
                                              uint32_t *out_changes, uint8_t **out_data, int64_t *out_length);

/* PDF bytes of the coordinate sheets; `options` JSON: {"rounding":0.25,"includeNames":false,
 * "includeSetCharts":true}. With a selection only the selected performers are exported. */
FW_API int32_t fw_editor_coordinate_pdf(uint64_t editor, const uint8_t *options, int64_t length, uint32_t *out_changes,
                                        uint8_t **out_data, int64_t *out_length);

/* Import Drill (.3du) through the bundled converter. Choices are JSON (native paths; numbers as typed
 * text); fw_import_check returns {"ok":true,"missing":...?}. Create, poll progress ({"step","done"})
 * and finish on the GUI thread; run and realign block, so call them on a worker. Finish returns
 * {"ok":true,"report":{...}} or {"ok":true,"cancelled":true}, or fails with a plain explanation. */
FW_API int32_t fw_import_check(const uint8_t *choices, int64_t length, uint8_t **out_data, int64_t *out_length);
FW_API int32_t fw_import_create(const uint8_t *source, int64_t source_length, const uint8_t *choices, int64_t choices_length,
                                uint64_t *out_import);
FW_API int32_t fw_import_run(uint64_t import);
FW_API int32_t fw_import_progress(uint64_t import, uint8_t **out_data, int64_t *out_length);
FW_API int32_t fw_import_cancel(uint64_t import);
FW_API int32_t fw_import_finish(uint64_t import, uint8_t **out_data, int64_t *out_length);
FW_API int32_t fw_import_realign(uint64_t import, double offset, uint8_t **out_data, int64_t *out_length);
FW_API void fw_import_destroy(uint64_t import);

/* Pitch-preserving rate change (WSOLA) over caller-owned interleaved PCM that outlives the stretcher.
 * Render from one thread at a time. */
FW_API int32_t fw_stretcher_create(const float *samples, int64_t frames, int32_t channels, int32_t sample_rate,
                                   uint64_t *out_stretcher);
FW_API int32_t fw_stretcher_reset(uint64_t stretcher, double frame, double rate);
FW_API int32_t fw_stretcher_render(uint64_t stretcher, float *out, int32_t frames);
FW_API void fw_stretcher_destroy(uint64_t stretcher);

/* Writes a frame into a caller-owned buffer; FW_ERR_BUFFER_TOO_SMALL reports the size needed. */
FW_API int32_t fw_canvas_frame(uint64_t editor, uint32_t time_mode, double time, void *buffer, int64_t capacity,
                               int64_t *out_size);
/* The canvas size in view points; the field refits while it follows the layout. */
FW_API int32_t fw_canvas_resize(uint64_t editor, double width, double height, uint32_t *out_changes);
/* One input event. `out_handled` is 0 for a key the canvas leaves to the window. */
FW_API int32_t fw_canvas_input(uint64_t editor, const fw_canvas_event *event, uint32_t *out_changes, int32_t *out_handled);
/* FW_CANVAS_FIT_FIELD ... FW_CANVAS_CANCEL_CURVE. */
FW_API int32_t fw_canvas_command(uint64_t editor, uint32_t command, uint32_t *out_changes);
FW_API int32_t fw_canvas_view(uint64_t editor, fw_canvas_view_state *out_view);
/* Writes the overlay into a caller-owned buffer; FW_ERR_BUFFER_TOO_SMALL reports the size needed. */
FW_API int32_t fw_canvas_overlay(uint64_t editor, void *buffer, int64_t capacity, int64_t *out_size);
/* Takes the editor's screen reader announcements since the last call: {"announcements":["..."]}. */
FW_API int32_t fw_editor_announcements(uint64_t editor, uint8_t **out_data, int64_t *out_length);
/* What screen readers say about the canvas: {"summary","performers":[{"name","position","selected","x","y"}]},
 * x and y in view points (+y down). Re-read after FW_CHANGED_OVERLAY or FW_CHANGED_VIEW. */
FW_API int32_t fw_canvas_accessibility(uint64_t editor, uint8_t **out_data, int64_t *out_length);

/*
 * Arrangement jobs. After FW_CHANGED_JOB, fw_job_take returns the next job (0 when none).
 * Run it with fw_job_run on a worker thread, then pass it to fw_job_commit on the editor's
 * thread; the result applies only if the editor has not moved on. Destroy every taken job.
 */
FW_API int32_t fw_job_take(uint64_t editor, uint64_t *out_job);
FW_API int32_t fw_job_run(uint64_t job);
FW_API int32_t fw_job_cancel(uint64_t job);
FW_API int32_t fw_job_commit(uint64_t editor, uint64_t job, uint32_t *out_changes);
FW_API void fw_job_destroy(uint64_t job);

/*
 * Documents. fw_editor_create and the functions below take JSON options:
 *   "preferences":        per-user values from FW_PART_PREFERENCES
 *   "recoveryDirectory":  a directory for this editor's crash-recovery journal (created; every
 *                         commit is appended; a clean fw_editor_destroy deletes its contents)
 *   "file":               the document's path, recorded beside the journal
 * and, with no document bytes, one of
 *   "newShow": {"title","field":"highSchoolFootball|collegeFootball|proFootball|indoorFloor",
 *               "sections":[{"name","prefix","count"}],"numerator","denominator","bpm","measures",
 *               "countingMode":"measures|counts","setCount","countsPerSet"}
 *   "sample": true
 *   "title": "..." (an empty new show)
 * The intent {"type":"documentFile","path":"..."} records a new path after Save As.
 * Inspector intents address forms by their index in the context part's "forms" rows:
 *   editNote/noteDraft {"text"}, deleteNote, closeNote, editCircle, resizeCircle/spaceCircle {"form","steps"},
 *   moveCircle {"form","x","y"}, arcBulge {"form","bulge"}, reverseForm/detachForm {"form"},
 *   setTempoRange {"first","last","bpm"}, jumpToIssue {"index"}, draftEveryone, draftPreviousSet {"on"}.
 * fw_editor_encode checks its bytes decode, refuses read-only shows, and with mark_saved restarts
 * the journal from them.
 */

/* Opening on a worker with progress: create on the GUI thread, run on a worker, poll progress,
   then finish on the GUI thread, which owns the editor from then on. Destroy every open job. */
enum { FW_OPEN_READING = 0, FW_OPEN_VERIFYING = 1, FW_OPEN_LOADING_DRILL = 2, FW_OPEN_RECOVERY = 3, FW_OPEN_PREPARING = 4 };
FW_API int32_t fw_open_create(const uint8_t *document, int64_t length, const uint8_t *options, int64_t options_length, uint64_t *out_open);
FW_API int32_t fw_open_run(uint64_t open);
FW_API int32_t fw_open_progress(uint64_t open, int32_t *out_stage, double *out_fraction, int32_t *out_done);
FW_API int32_t fw_open_finish(uint64_t open, uint64_t *out_editor, uint8_t **out_data, int64_t *out_length);
FW_API void fw_open_destroy(uint64_t open);

/* {"fields":[{"id","name","length","width","checkpoints"}],"families":[{"name","instruments":[{"name","prefix"}]}],
    "defaultSections":[{"name","prefix","count"}]} for the New Show flow. */
FW_API int32_t fw_catalog(uint8_t **out_data, int64_t *out_length);

/* Crash recovery. `directory` is a journal left by a session that did not close cleanly.
   inspect: {"empty":true} or {"title","file","changes","partial"}. restore: an unsaved editor with
   the recovered show (options as above, with a new "recoveryDirectory"); delete the old directory
   once it is restored or discarded. */
FW_API int32_t fw_recovery_inspect(const uint8_t *directory_utf8, int64_t length, uint8_t **out_data, int64_t *out_length);
FW_API int32_t fw_recovery_restore(const uint8_t *directory_utf8, int64_t length, const uint8_t *options, int64_t options_length,
                                   uint64_t *out_editor, uint8_t **out_data, int64_t *out_length);

/*
 * W0 PREVIEW — UNSTABLE. Experimental functions for the Qt prototypes (docs/WINDOWS_PLAN.md
 * §5, §18). They measure binary frames, cached evaluation and dragging through the bridge, and
 * will be replaced by the ABI v2 editor surface. Do not build product code on them.
 */
#define FWX_ERR_BUFFER_TOO_SMALL FW_ERR_BUFFER_TOO_SMALL
#define FWX_FRAME_MAGIC FW_FRAME_MAGIC

enum { FWX_POINTER_DOWN = 0, FWX_POINTER_MOVE = 1, FWX_POINTER_UP = 2, FWX_POINTER_CANCEL = 3 };
enum { FWX_MOD_EXTEND_SELECTION = 1, FWX_MOD_BYPASS_SNAP = 2 };
enum { FWX_CHANGED_DOCUMENT = 1, FWX_CHANGED_SELECTION = 2, FWX_CHANGED_PREVIEW = 4 };
enum { FWX_PERFORMER_PLACED = 1, FWX_PERFORMER_MOVING = 2, FWX_PERFORMER_SELECTED = 4 };

typedef fw_frame_header fwx_frame_header;

typedef fw_frame_performer fwx_frame_performer;

/* An ABI v2 editor on the profiling show (SampleShow.makeLarge). */
FW_API int32_t fwx_editor_create_fixture(int32_t performers, int32_t sets, uint64_t *out_editor);
/* Creates the profiling show (SampleShow.makeLarge). */
FW_API int32_t fwx_session_create_fixture(int32_t performers, int32_t sets, uint64_t *out_handle);
/* JSON: field checkpoints, sections, performer labels/colors/symbols, sets with pulse and seconds. */
FW_API int32_t fwx_session_info(uint64_t handle, uint8_t **out_data, int64_t *out_length);
/* Writes a frame into a caller-owned buffer. FWX_ERR_BUFFER_TOO_SMALL reports the size needed. */
FW_API int32_t fwx_scene_frame(uint64_t handle, double pulse, void *buffer, int64_t capacity, int64_t *out_size);
/* Makes a set current for pointer editing; returns its pulse. */
FW_API int32_t fwx_set_current(uint64_t handle, int32_t index, double *out_pulse);
/* Pointer at world coordinates (meters) on the current set; returns FWX_CHANGED_* bits. */
FW_API int32_t fwx_canvas_pointer(uint64_t handle, uint32_t phase, double x, double y, uint32_t modifiers,
                                  double pick_radius, uint32_t *out_changes);

/* Writes `buckets` min/max pairs (2 * buckets floats) of the movement audio's waveform into `out`;
   `out_count` receives the pairs written (0 without decodable audio). */
FW_API int32_t fwx_waveform(uint64_t handle, int32_t buckets, float *out, int32_t *out_count);

/* Audio time (seconds) to count position through the timing map. */
FW_API int32_t fwx_locate(uint64_t handle, double seconds, double *out_pulse);

#ifdef __cplusplus
}
#endif

#endif /* FIELDWORK_CORE_H */

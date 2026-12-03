/*
 * fieldwork_core.h — C ABI of the portable Fieldwork core (ABI version 1).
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
 *    may come from any thread. There are no callbacks in ABI version 1.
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

/*
 * W0 PREVIEW — UNSTABLE. Experimental functions for the Qt prototypes (docs/WINDOWS_PLAN.md
 * §5, §18). They measure binary frames, cached evaluation and dragging through the bridge, and
 * will be replaced by the ABI v2 editor surface. Do not build product code on them.
 */
#define FWX_ERR_BUFFER_TOO_SMALL 6
#define FWX_FRAME_MAGIC 0x31465746u /* "FWF1" little-endian */

enum { FWX_POINTER_DOWN = 0, FWX_POINTER_MOVE = 1, FWX_POINTER_UP = 2, FWX_POINTER_CANCEL = 3 };
enum { FWX_MOD_EXTEND_SELECTION = 1, FWX_MOD_BYPASS_SNAP = 2 };
enum { FWX_CHANGED_DOCUMENT = 1, FWX_CHANGED_SELECTION = 2, FWX_CHANGED_PREVIEW = 4 };
enum { FWX_PERFORMER_PLACED = 1, FWX_PERFORMER_MOVING = 2, FWX_PERFORMER_SELECTED = 4 };

typedef struct fwx_frame_header {
    uint32_t magic;           /* FWX_FRAME_MAGIC */
    uint32_t size;            /* bytes written, header included */
    uint32_t performer_count; /* rows that follow, in roster order */
    uint32_t set_index;       /* last set at or before the pulse */
    uint64_t revision;        /* document revision the frame was evaluated from */
    double pulse;
    double progress;          /* through the current move, 0...1 */
    float drag_dx, drag_dy;   /* preview offset of selected performers while dragging, meters */
} fwx_frame_header;           /* 48 bytes */

typedef struct fwx_frame_performer {
    float x, y;               /* meters from field center; NaN unless placed */
    uint16_t color_index;     /* section palette index */
    uint8_t symbol;           /* 0 circle, 1 cross, 2 square, 3 triangle, 4 diamond, 5 slash */
    uint8_t flags;            /* FWX_PERFORMER_* */
} fwx_frame_performer;        /* 12 bytes */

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

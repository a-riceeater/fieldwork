# Windows frontend: architecture and implementation plan

Decided December 2, 2026. This replaces the earlier WinUI 3/C# proposal. The Windows app is a
**Qt 6 Quick/QML frontend with a thin C++ adapter**, driving the **same portable Swift engine** as
the Mac app through a **versioned C ABI**. Feature-by-feature status lives in [PARITY.md](PARITY.md).

Nothing in this plan is implemented yet unless [PROGRESS.md](PROGRESS.md) says so. Facts about
Qt, Windows and Swift are cited at the end; the ones marked *verify in W0* must be confirmed by a
working prototype before production code depends on them.

## 1. Decisions

| Area | Decision |
|---|---|
| Mac frontend | Unchanged: SwiftUI/AppKit, Core Graphics canvas, AVFoundation. Not rewritten in Qt. |
| Windows UI | Qt 6 Qt Quick/QML with Qt Quick Controls and a custom Fieldwork style. No Qt Widgets. |
| Windows integration layer | C++20, CMake, MSVC. Thin: translates, renders and hosts; owns no editor behavior. |
| Shared behavior | New portable Swift package `FieldworkEditor` (editor controller, canvas interaction, canvas scene, timeline layout), used by both frontends. |
| Swift ↔ C++ | Versioned C ABI from the `FieldworkCore` DLL (ABI v2). No Swift/C++ direct interop in the frontend. |
| Field and timeline drawing | Custom `QQuickItem`s that build Qt Quick scene-graph nodes from binary buffers produced by `FieldworkEditor`. |
| Graphics backend | Qt RHI with Direct3D 11 by default (Direct3D 12 allowed by environment for testing). |
| Audio | Dedicated C++ adapter: Media Foundation decoding and WASAPI shared-mode output whose device clock is the master clock. Qt Multimedia is not used unless W0 measurements show it meets §9. W0 measured the WASAPI clock within 0.04 ms over 3 minutes. |
| Rate change | Pitch-preserving rate from an original WSOLA stretcher in Swift `DrillMedia`; W0 showed its quality and cost are acceptable. |
| Qt version | Qt 6.12 (newest release line; 6.12.1 at the time of writing), pinned exactly. Only LGPLv3 modules ship. |
| Font | Inter, bundled with its SIL OFL notice; tabular figures through OpenType `tnum`. |
| Window chrome | Native Windows decorations. Menu bar and toolbar live in the client area. |
| Packaging | Qt CMake deployment (`windeployqt` underneath), CPack ZIP and installer, x64 first. Signing through a free open-source program where possible. |
| Rust | Only the existing `.3du` converter, and possibly a shared 3D renderer after an M5 prototype. |
| Linux | Not a goal now. The Qt frontend stays free of unnecessary Windows assumptions so it can follow later. |

### Why Qt Quick rather than WinUI 3

- Fieldwork's Windows identity is a dense professional editor, not a Fluent app. Qt Quick
  Controls' templates let us build one style once and use it everywhere, instead of fighting a
  platform design language.
- The scene graph gives a GPU-batched custom canvas with explicit GUI and render threads, which
  fits the shared binary scene buffers.
- C++ and CMake sit next to the C ABI and native audio without a managed runtime.
- Qt's essential modules are LGPLv3, compatible with shipping the Apache-2.0 app as long as Qt is
  dynamically linked and replaceable (§3).
- A later Linux frontend reuses nearly everything.

Rejected again: Electron, Tauri, embedded web views, Swift/WinRT GUIs (binding maturity), Rust
GUI toolkits (no polished native editor toolkit), and rewriting any Swift logic in C++, Rust or QML.

## 2. Architecture

```text
macOS                               Windows
SwiftUI / AppKit                    Qt Quick / QML  (presentation only)
Core Graphics renderer              Qt scene graph renderer (C++)
       │                            C++ adapter: QObject models, RAII, audio, platform
       │                                   │
       │                            C ABI v2 (FieldworkCore.dll)
       └──────────────┬────────────────────┘
               FieldworkEditor (portable Swift)
               EditorController · CanvasInteraction · CanvasScene · TimelineLayout
                              │
               DrillCore · DrillTiming · DrillDocument · DrillMedia · DrillExport · DrillConvert
```

| Layer | Owns | Must not |
|---|---|---|
| Swift core packages | Model, commands, undo, timing, geometry, assignment, analysis, documents, PDF, media math | Import any UI framework |
| `FieldworkEditor` | Editor state, selection, tools, drafts, arrangement jobs, timing conflicts, playback state machine, canvas input semantics, scene and timeline geometry, readout text, tour hooks | Import AppKit, SwiftUI, Qt or Win32; read the clock or audio device directly (uses protocols) |
| `FieldworkCore` (C ABI) | Handles, buffers, status codes, jobs | Let a Swift error, a C++ exception or a Swift object cross the boundary |
| C++ adapter | Qt models over editor state, scene-graph nodes, audio, files, settings, accessibility | Decide editor behavior, compute geometry or timing, or cache document truth |
| QML | Layout, controls, visual states, bindings, animation of chrome | Contain geometry, document manipulation or editor rules in JavaScript |
| Mac app | SwiftUI panels, a thin `EditorModel` wrapper, Core Graphics drawing of `CanvasScene` | Re-implement behavior that `FieldworkEditor` provides |

**Rule:** a behavior is implemented once, at the lowest layer that can own it (§20).

## 3. Qt version and licensing

### Version

- Use the newest stable Qt release line, currently **6.12** (released September 2026; Qt's 5-year
  LTS cadence is every fourth minor after 6.8). Pin the exact patch release in
  `apps/windows/qt-version.txt`, used by local bootstrap and CI.
- Open-source users get the first patch releases of an LTS line; later LTS patches are
  commercial-only. Plan to move to each new minor release (about every six months) rather than
  depending on commercial-only LTS patches. Each move gets a short checklist: build, contract
  tests, renderer golden images, deployment smoke test.
- Toolchain: MSVC v143 or newer (`msvc2022_64` Qt binaries), CMake ≥ 3.27, Ninja. Qt binaries
  come from the official online installer or `aqtinstall` (same official archives, scriptable
  for CI).

### Licensing

Fieldwork is Apache-2.0. Apache-2.0 code may call an LGPLv3 library, provided users can replace
that library. Distributing a binary that links GPLv3-only Qt modules would instead require the
combined work to be offered under GPLv3. **Only LGPLv3 Qt modules ship.**

| Module | Open-source license | Use |
|---|---|---|
| Qt Core, Gui, Qml, Quick, Quick Controls, Quick Layouts, Quick Dialogs, Svg | LGPLv3 / GPLv2 | Yes |
| Qt Shader Tools runtime library | LGPLv3 / GPLv2 | Only if needed at runtime (not planned) |
| `qsb` shader compiler | `GPL-3.0-only WITH Qt-GPL-exception-1.0` (confirmed in W0 from the 6.12.1 SBOM) | Build time only; its output is not linked GPL code |
| Qt Multimedia | LGPLv3 / GPLv2; prebuilt FFmpeg is LGPLv2.1+ and must be shipped | Not planned (§9) |
| Qt Quick 3D, Qt Graphs, Qt Quick Timeline, Qt Canvas Painter, Qt Virtual Keyboard, Qt PDF | GPLv3 only | **Not allowed** in the shipped Windows app |
| Qt Quick Shapes | LGPLv3 / GPLv2 (confirmed in W0; a separate `Qt6QuickShapes.dll`) | Interface icons (`Icon.qml`); the canvas keeps its own stroke geometry |

Obligations for every Windows release:

1. Link Qt dynamically. Ship Qt DLLs unmodified, beside the executable, so users can replace them.
2. Ship the LGPLv3 and GPLv3 texts, Qt's third-party attributions for the shipped modules, and a
   written offer or link to the exact Qt source used.
3. Never restrict reverse engineering for debugging Qt modifications; the Apache-2.0 license
   does not.
4. A CMake check fails the build if a target links a Qt module outside the allowlist.
5. `THIRD_PARTY_NOTICES.md` and the installer's notices list Qt, Inter, the Swift runtime, the
   MSVC runtime, SQLite and the converter.

## 4. Shared editor extraction (`FieldworkEditor`)

This is the most important change. It turns Mac-only behavior into shared behavior, and it lands
before any production Windows screen.

| Component | Taken from | Contents |
|---|---|---|
| `EditorController` | `EditorModel.swift` | Selection, focused note, tools, snap/axis/spacing, Draw Next Set drafts with their own undo, arrangement jobs with revision checks, timing edits and conflicts, set navigation, split at playhead, notes, roster and symbol edits, audio import intents, playback state machine (play/pause/seek/whole counts/snap to arrival), readouts (`moveCountLabel`, fit reports), status and alerts, tour events |
| `CanvasInteraction` | `FieldCanvasView.swift` input code | Pointer/key/wheel state machine over semantic events: hit testing (dots, form handles, outlines, path handles and legs, notes), box select, drag preview with one commit, snap with bypass, axis lock, pan/zoom/fit, line/arc/curve/text tools, curve point editing, waypoint insert/move/delete, leg curving, note dragging, Escape and Delete semantics, cursor requests |
| `CanvasScene` | `FieldCanvasView.swift` drawing code, `CanvasState.swift` | Typed display list in draw order, split into layers (§7), with style keys resolved from shared tokens and per-layer revision hashes |
| `TimelineLayout` | `TimelineView.swift`, `TimelinePanel.swift` | Viewport (visible start, seconds per point, fit, zoom about a point, playhead follow), ruler tick generation, set and anchor lanes, waveform column mapping, hit testing, anchor drag preview |
| Platform protocols | — | `PlaybackClock`, `AudioTransport`, `PreferencesStore`, `AssetStore`, `Announcer` (accessibility), `Clock` for no-audio playback |

Steps, each one a separate reviewed change with the Mac suite green:

1. Create the package with tests on Mac and Windows; move pure helpers first (`CanvasTransform`,
   `FieldStyle`, label placement, `moveCountLabel`, ruler formatting).
2. Move `EditorModel` logic behind `EditorController`; `EditorModel` becomes an
   `ObservableObject` that forwards and republishes. No behavior change.
3. Extract `CanvasInteraction`; `FieldCanvasView` translates `NSEvent`s into shared events.
4. Extract `CanvasScene`; replace Core Graphics drawing with a renderer of the display list.
   Verify with Mac bitmap regression tests (existing label, clipping and style tests plus new
   per-style golden images at fixed zoom levels).
5. Extract `TimelineLayout` the same way.
6. Platform protocols for transport, clock, preferences and announcements.

Semantic modifiers make input portable: the frontend maps physical keys to `extendSelection`,
`bypassSnap`, `fine`, `coarse` and `panGesture`, so Option on the Mac and Alt on Windows mean the
same thing without the shared code knowing either key.

## 5. C ABI v2

The existing ABI v1 (`fieldwork_core.h`: sessions, JSON commands, JSON scenes) stays for tools
and tests. ABI v2 adds an editor-level surface. Exact signatures are written in W2; the shape is:

```c
uint32_t fw_abi_version(void);                       /* 2 */
int32_t  fw_editor_create(const uint8_t *document, int64_t length, fw_editor_config const *config,
                          uint64_t *out_editor, uint8_t **out_json, int64_t *out_length);
void     fw_editor_destroy(uint64_t editor);
int32_t  fw_editor_intent(uint64_t editor, const uint8_t *json, int64_t length,
                          fw_changes *out_changes, uint8_t **out_json, int64_t *out_length);
int32_t  fw_editor_state(uint64_t editor, uint32_t parts, uint8_t **out_json, int64_t *out_length);
int32_t  fw_canvas_pointer(uint64_t editor, fw_pointer_event const *event, fw_changes *out_changes);
int32_t  fw_canvas_key(uint64_t editor, fw_key_event const *event, fw_changes *out_changes);
int32_t  fw_canvas_frame(uint64_t editor, fw_viewport const *viewport, double seconds,
                         fw_frame_buffer *buffer);
int32_t  fw_timeline_pointer(uint64_t editor, fw_pointer_event const *event, fw_changes *out_changes);
int32_t  fw_timeline_frame(uint64_t editor, fw_timeline_viewport const *viewport, fw_frame_buffer *buffer);
int32_t  fw_job_begin(uint64_t editor, const uint8_t *json, int64_t length, uint64_t *out_job);
int32_t  fw_job_run(uint64_t job);                   /* blocking; call on a worker thread */
int32_t  fw_job_progress(uint64_t job, double *out_fraction);
void     fw_job_cancel(uint64_t job);
int32_t  fw_job_commit(uint64_t editor, uint64_t job, fw_changes *out_changes, uint8_t **out_json, int64_t *out_length);
void     fw_job_destroy(uint64_t job);
void     fw_buffer_free(uint8_t *data, int64_t length);
```

Rules:

- **JSON** for infrequent data: intents, inspector and navigator state, preferences, document
  operations, alerts, conflicts, import reports, tour steps. State is requested by part
  (`navigator`, `inspector`, `timeline`, `status`, `toolbar`, `alerts`, `tour`) and only when its
  revision changed.
- **Binary** for per-frame data: `fw_frame_buffer` is caller-owned and reused. The core writes a
  header (magic, ABI version, layer count, revisions, byte sizes) followed by tightly packed
  arrays of C structs with fixed-width fields, little-endian, 4-byte alignment. If the buffer is
  too small the call fails with the required size and the caller grows it once. Nothing is
  allocated per frame on either side.
- **Change masks** (`fw_changes`): document, selection, current set, tool, playback, timeline,
  canvas layers (bit per layer), status, alert, tour. The adapter refreshes only those parts.
- **Errors:** every function returns a status; failures carry `{"ok":false,"status":N,"error":...}`.
  A Swift `throw` never unwinds through C; C++ wrappers translate statuses to `std::expected`-style
  results and never throw across the boundary.
- **Threading:** one editor is used from the GUI thread. Jobs run on worker threads against an
  immutable snapshot and never hold the editor lock; `fw_job_commit` applies a result only if the
  document revision, current set, selection and editability match its start, exactly like
  `EditorModel.buildArrangement` today. No callbacks into C++ in v2.
- **Attributes:** use Swift's `@c` (SE-0495, Swift 6.3+) instead of `@_cdecl`.
- **Versioning:** `fw_abi_version` is checked at startup; struct layouts carry a size field so
  minor additions append fields. Breaking changes bump the major ABI.

Contract tests (C++, in `apps/windows/tests/contract`): `static_assert` struct sizes and offsets
against the header, buffer ownership and double free, invalid and stale handles, error payloads,
ABI version mismatch, job cancel/commit races, and the editor acceptance flow (§15). The C#
`BridgeSmoke` test stays until the C++ suite covers ABI v1, then it is removed.

## 6. C++ adapter and QML

- `fw::Editor` (RAII owner of the editor handle), `fw::Job`, `fw::FrameBuffer`: no Qt types.
- `EditorBridge : QObject`: one per document window, the only object that calls `fw_editor_*`.
  Applies change masks, refetches JSON parts, and emits narrow signals.
- Registered QML types (`QML_ELEMENT`, `Q_PROPERTY`, `Q_INVOKABLE`): `SetListModel`,
  `RosterModel` (sections with performers), `IssueListModel`, `InspectorModel` (a typed property
  list per inspector kind), `ToolbarState`, `StatusState`, `TransportState`, `TourState`,
  `PreferencesModel`, `DocumentState`, `FieldCanvasItem`, `TimelineItem`, `WaveformItem`.
- Models expose what the editor computed. Sorting, filtering, labels and enablement come from
  Swift; QML only binds.
- QML is compiled with `qt_add_qml_module` and the QML compilers (`qmlcachegen`/`qmlsc`) for
  startup speed and type checking; `qmllint` runs in CI.

## 7. Field renderer

`FieldCanvasItem : QQuickItem` with `ItemHasContents`. Never one QML item per performer.

```text
FieldCanvasItem
├── FieldLayer        static: surround, turf/paper/schematic fill, stripes, grid, yard lines, hashes
├── FieldTextLayer    static: yard numbers and captions (glyph atlas)
├── FormsLayer        retained form outlines, drawn shapes, previous-set ghost
├── PathsLayer        path polylines and arcs, count ticks, hold markers, warning dashes
├── PerformerLayer    dots and symbols (one batched geometry node)
├── LabelLayer        performer labels (atlas quads)
├── NotesLayer        note boxes and text
└── OverlayLayer      selection rings, handles, box select, drag and tool previews, curve points
```

- **Data flow.** On the GUI thread, `updatePolish()` asks `fw_canvas_frame` for the current
  viewport and time into one of two buffers, then calls `update()`. `updatePaintNode()` runs on
  the render thread while the GUI thread is blocked, swaps buffers and rebuilds only layers whose
  revision changed. Swift is never called from the render thread.
- **Geometry.** Each layer is one or a few `QSGGeometryNode`s with custom `QSGMaterial`s:
  - *Dots and symbols:* one quad per performer; the fragment shader draws circle, filled,
    cross, slash and other symbols as signed-distance shapes with analytic antialiasing, so
    edges are crisp at any DPI without MSAA.
  - *Strokes:* each segment is a quad carrying its endpoints; the shader computes distance to the
    segment for antialiased width, round joins and caps, and dash phase from cumulative length.
    Arcs arrive pre-flattened from `CanvasScene` with a tolerance tied to zoom.
  - *Text:* labels and yard numbers come from a glyph atlas rasterized once per font size and
    device pixel ratio (`QRawFont`/`QPainter` into a texture), drawn as textured quads.
- **Static layers** are rebuilt only when their hash changes (field, style, appearance, zoom
  bucket, DPI). Pan is a transform node change, not a rebuild.
- **Shaders** are Vulkan-style GLSL compiled to `.qsb` with `qt_add_shaders`, so they run on
  Direct3D 11/12, Vulkan, Metal and OpenGL through RHI. Scene-graph materials must be compiled
  with `BATCHABLE`; without it Direct3D 11 pipeline creation fails ("No rewriter-inserted
  attribute"). Uniforms are one std140 block (`qt_Matrix`, `qt_Opacity`, `dpr`, `ink`).
- **DPI and devices.** All buffers are in device-independent units; materials receive the device
  pixel ratio for AA width. Fractional scaling, per-monitor DPI changes, window resizing, refresh
  rate changes and device loss (`sceneGraphInvalidated`, `QQuickWindow::sceneGraphError`) are
  covered by tests in W0 and W6.
- **Playback.** While playing, the item requests one frame per vsync from the threaded render
  loop and samples the audio clock in `updatePolish()`; the clock never advances from the frame
  count.
- **Budgets** (measured, not assumed): 350 performers × 150 sets with labels at 60 Hz on the
  reference Windows machine (Intel i5-10400, integrated or entry GPU); GUI thread under 4 ms and
  render thread under 6 ms per frame; no allocation per frame after warm-up; drag-to-pixel
  latency at most one frame behind the pointer.

## 8. Timeline renderer

Same pattern: `TimelineItem` builds nodes from `fw_timeline_frame`. Layers: seconds ruler,
musical ruler, waveform, set lane, anchor lane, selection and previews, playhead.

- The waveform is drawn from the existing min/max peak pyramid at the column resolution of the
  viewport; its node changes only with content, viewport or size.
- The **playhead** is its own transform node. Moving it per frame never touches the other layers,
  the waveform or any QML panel.
- Readouts (time, measure and beat, count within the move) update at 10 Hz during playback and
  immediately on pause, as on the Mac.

## 9. Audio and media

The Swift timing map is authoritative. The audio adapter only reports where the listener is.

| Requirement | Approach |
|---|---|
| Decoding WAV and MP3 | Media Foundation Source Reader to 32-bit float PCM (built into Windows, no extra runtime). `DrillMedia` keeps decoding WAV itself; MP3 goes through the adapter. |
| Master clock | WASAPI shared mode; position from `IAudioClock::GetPosition` extrapolated with its QPC correlation, minus the user's calibration offset. `GetPosition` already reports the presented position, so `GetStreamLatency` is not subtracted again (the W0 probe and the W5 player both measure it this way). |
| Seek and pre-roll | Restart rendering at a sample frame; negative times render silence first, as on the Mac |
| Rate | WSOLA stretcher in Swift `DrillMedia` (`TimeStretcher`: 24 ms Hann frames, 12 ms hop, ±8 ms similarity search) feeding the render callback; rate never rewrites anchors |
| Device changes | `IMMNotificationClient`; reopen the stream at the same audio time; report in the status bar |
| No audio | A monotonic `QElapsedTimer` clock through the same timing map |
| Waveform peaks | Existing `WaveformPeaks` on a job, as on the Mac |

**MP3 encoder delay.** Media Foundation does not trim the LAME/Xing gapless delay: a click at
0 s decodes 15.3 ms late and the file is 28.8 ms long (W0). AVFoundation trims it, so Windows
reads the LAME header and drops the delay and padding (W5, `AudioDecoder::mp3Gapless`). Measured
here, Media Foundation's output starts after the Info frame and 528 samples of the decoder delay,
so the head trim is one frame plus the tagged delay plus 1 and the tail trim is the tagged padding
minus 529. `mp3_gapless_test` checks a LAME click track lands on sample 0 at 44.1 and 48 kHz.

Qt Multimedia was evaluated as an alternative. `QAudioSink::processedUSecs()` reports data
consumed since start, not the presented position, and output latency is not exposed. Decoding
MP3 through it means shipping FFmpeg. It is adopted only if W0 measurements show it meets the
same drift and latency bounds as WASAPI.

## 10. Platform services

| Need | Windows implementation |
|---|---|
| Documents | C++ `DocumentController`: one writer per file (exclusive share mode while open), Open, Save, Save As, Revert, Close prompts, dirty marker in the title, recent documents, and the core's recovery journal and atomic `ReplaceFileW` save |
| File dialogs | Qt Quick Dialogs `FileDialog` (native Windows dialogs) |
| Settings | `QSettings` (INI under `%APPDATA%\Fieldwork`), keys mirroring the Mac's `UserDefaults` names; per-user, never in documents |
| File associations | Installer registers `.fieldwork` (open) and `.3du` (import) with ProgIDs |
| `.3du` import | Bundle `3du-converter.exe` beside `Fieldwork.exe`; `DrillConvert` already locates it there |
| PDF preview | Core `DrillExport` produces the PDF; Windows renders pages with `Windows.Data.Pdf` through C++/WinRT behind a `PdfRasterizer` interface (Qt PDF is GPLv3) |
| Printing | Not a Mac feature yet. Tracked as a shared future feature in PARITY.md |
| Clipboard | `QClipboard` (the Mac edit menu has Cut/Copy/Paste for text fields) |
| Accessibility | Qt Quick `Accessible` properties map to UI Automation. The canvas exposes performers through accessible child elements fed from `CanvasScene` (role, name, position description, selected state), matching the Mac's canvas accessibility. Announcements use `QAccessibleAnnouncementEvent`. The W0 UI Automation tree names every control; a spoken Narrator pass is manual. |
| Reduced motion and transparency | Read `SPI_GETCLIENTAREAANIMATION` and `UISettings.AdvancedEffectsEnabled`; Fieldwork chrome is opaque anyway |
| High contrast | Detect Windows contrast themes and switch to a high-contrast token set |

## 11. Workspace and windows

```text
┌──────────────────────────────────────────────────────────────────┐
│ native title bar (document name • dirty marker)                  │
├──────────────────────────────────────────────────────────────────┤
│ File Edit Drill View Playback Window Help │ ↶ ↷ │ tools │ toggles │ export │  ~36 px
├────────────┬───────────────────────────────────────┬─────────────┤
│ Navigator  │ Field canvas                          │ Inspector   │
│ Sets/Roster│ (tool cluster, arrange bar, draw bar) │             │
├────────────┴───────────────────────────────────────┴─────────────┤
│ Transport · rulers · waveform · set lane · anchor lane           │
├──────────────────────────────────────────────────────────────────┤
│ status bar                                                       │  22 px
└──────────────────────────────────────────────────────────────────┘
```

- Native decorations keep Snap Layouts, resize borders, the system menu and accessibility. A
  custom title bar is reconsidered only if it can keep all of them.
- Menu bar and toolbar share one row; at narrow widths the menu collapses into a single menu
  button. Alt opens menus with access keys.
- `SplitView` panes with the Mac's starting sizes (navigator 220, inspector 260, timeline 180),
  minimums, collapse and per-user persistence. Focus mode hides panels, toolbar and status bar
  and shows the floating playback bar; F11 is full screen.
- One window per document plus a Welcome window, all in one process.
- No docking framework now. Panels are self-contained QML components bound to `EditorBridge`, so
  detachable panels or saved layouts can be added later without changing the engine.

## 12. Design system

Decision (2026-12-02, after the W0 visual prototype): the Windows chrome follows the Mac design
instead of a separate dense, low-rounding identity. One product looks and lays out the same on both
platforms, so screenshots, documentation and muscle memory carry over. The one deliberate
difference: inspector sections collapse from their titles on Windows.

What matches the Mac:

- Layout: a 52 px toolbar on the window background; navigator 220 (160–320), canvas flush,
  inspector 260 (240–360) and timeline 180 (170–420), separated by 4 px dividers whose 3 × 36
  accent grabber shows only on hover or drag; panes shrink to fit small windows; a 22 px status bar.
- Panels float 6 px from the window edge and each other: 18 px radius, a hairline border and a soft
  shadow. The navigator and inspector use the sidebar color; the timeline is opaque.
- Toolbar groups and canvas clusters are glass capsules (radius 20). Tools, toggles and menus use
  capsule segments; on-states are the control blue.
- Inspector sections: an accent symbol and 13 px semibold title over a borderless 14 px group of
  rows (12 px labels, 96 px fields with a 7 px radius and a focus ring).
- The timeline draws the Mac's lanes: seconds ruler, measures (or every 8 counts) ruler with beat
  ticks, the decoded waveform, audio pins, set diamonds with move bars and collision-free labels,
  and a red playhead. Ctrl+wheel zooms; the wheel scrolls.
- The field styles are the Mac's: default, grass (lines like the field picker), textured grass
  (a turf tile at 1, 4 and 16 yards crossfaded by zoom, shaded toward the sidelines) and paper
  (near-white, numbers upright at the front and upside down along the back).

Do not: Mica or Acrylic as design elements, Fluent styling, default Qt styling, decorative
animation.

### Tokens

`apps/windows/qml/style/Theme.qml` carries the Mac's `Tokens.swift` values (colors, the fills built
from the primary text color, spacing 4/8/12/16/24, radii 7/10/12/14/18/20, layout sizes, Inter at
15/13/12/11/10 px with tabular figures, 150 ms motion). The plan to generate both files from
`design/tokens.json` (`scripts/generate-tokens.swift`, with a CI staleness check) still stands;
until then, a token change is made in both files in the same commit.

### Component library (`qml/style` and `qml/components`)

Built on `QtQuick.Templates`: FwPanel, FwGlass, FwButton, FwIconButton, FwMenuButton (capsule and
borderless), FwMenuButtonSmall, FwMenu, FwToolPicker, FwCapsuleTabs, FwTextField, FwRow,
FwNumberField (type, arrow-key steps with Shift ×10 and Alt ×0.1, scrub by dragging the label),
FwSection (collapsible), FwFact, FwCaption, FwChip, FwStepper, FwSplitter, FwToolTip, SymbolGlyph,
Icon and CanvasToolCluster. Shadows use `QtQuick.Effects` `RectangularShadow`.

Icons: an original 16 px icon set (SVG, 1.5 px strokes on a pixel grid) with drill-specific
glyphs; generic glyphs may start from an ISC/MIT icon set with its notice. SF Symbols are never
redistributed.

## 13. Input and shortcuts

Commands keep the Mac's meaning; modifiers follow Windows conventions.

| Mac | Windows |
|---|---|
| Command | Ctrl |
| Option (snap bypass while dragging, fine nudge) | Alt (the Alt-up that would focus the menu is swallowed after a drag) |
| Shift (extend selection, coarse nudge) | Shift |
| Control-drag or Space-drag (pan) | Middle-button drag or Space-drag |
| Scroll (pan), Command-scroll or pinch (zoom) | Precision touchpad scroll (pan), mouse wheel or Ctrl+scroll or pinch (zoom to pointer) |
| Control-click | Right-click (context menus) |

Menu shortcuts map Command to Ctrl one for one (for example Ctrl+Enter for Add 16-Count Set and
Ctrl+[ / Ctrl+] for previous/next set). Exceptions: Redo also accepts Ctrl+Y, full screen is F11,
Quit is Alt+F4 (and File › Exit). The full table is in [PARITY.md](PARITY.md#keyboard-shortcuts).
Ctrl+Alt shortcuts can collide with AltGr characters on international layouts, so tool shortcuts
also get single-key equivalents when the canvas has focus; those are added to `CanvasInteraction`
for both platforms, not to Windows alone.

## 14. Background jobs

Arrangement, analysis, open/decode, save/encode, waveform peaks, `.3du` conversion, PDF export
and future rendering run as ABI jobs on a `QThreadPool`. The adapter shows progress and Cancel
(the Mac's “Arranging performers…” behavior) and commits on the GUI thread with `fw_job_commit`.
Results whose revision, set or selection no longer match are discarded.

## 15. Testing

| Level | What | Where |
|---|---|---|
| Portable Swift | Existing suites plus `FieldworkEditor` (controller, interaction sequences, scene snapshots, timeline layout) | Mac and Windows CI |
| Mac app | Existing suite plus per-style canvas golden images after the `CanvasScene` switch | Mac CI |
| ABI contract | §5 list | Windows CI |
| Adapter | Model updates from change masks, job races, document controller | Qt Test |
| Renderer | Golden images per style, zoom and DPI (1.0, 1.25, 1.5, 2.0) from an offscreen `QQuickRenderControl`; tolerance-based comparison | Windows CI |
| Cross-platform | Same fixtures produce identical `CanvasScene` buffers and evaluation on Mac and Windows (bit-for-bit for geometry, tolerances for rasterized images) | Both |
| Acceptance | DESIGN's demonstration (32 performers, line and arc, 16-count set, undo/redo, audio, two pins, play across a set, save, reopen, PDF), scripted through UI Automation | Windows CI (W6) |
| Performance | `drill1`-class document (261 performers, 215 sets) and the 350 × 150 fixture: frame times, drag latency, open time, memory over 10 minutes of playback | Manual + recorded in PERFORMANCE.md |

## 16. Repository layout and build

```text
packages/FieldworkEditor/          portable Swift (new)
packages/DrillBridge/              FieldworkCore DLL: ABI v1 + v2, header(s)
apps/windows/
  CMakeLists.txt  CMakePresets.json  qt-version.txt
  src/app/          main, application, windows
  src/interop/      fw::Editor, fw::Job, frame buffers (no Qt)
  src/models/       QObject and list models
  src/rendering/    FieldCanvasItem, TimelineItem, materials, glyph atlas
  src/audio/        Media Foundation decode, WASAPI transport
  src/platform/     documents, settings, PDF rasterizer, accessibility, file associations
  shaders/          GLSL sources for qsb
  qml/style/        Fieldwork Controls style, Tokens.qml (generated)
  qml/components/   reusable controls
  qml/views/        navigator, inspector, timeline panel, toolbar, status bar
  qml/dialogs/      new show, add section, project settings, export, import, conflicts
  qml/workspaces/   editor and welcome windows
  resources/        icons, Inter, app icon
  tests/            contract/, adapter/, rendering/, acceptance/
  packaging/        CPack/installer scripts, notices
  BridgeSmoke/      kept until contract tests cover ABI v1
```

CMake targets with one-way dependencies: `fw_interop` (C++ only, links the imported
`FieldworkCore` target) → `fw_models`, `fw_rendering`, `fw_audio`, `fw_platform` → `Fieldwork`
(executable and QML module). The Swift DLL is built by `swift build -c release --product
FieldworkCore` through a custom command and imported as a shared library with its import library;
the Swift runtime DLLs are located from the toolchain's `Runtimes/<version>/usr/bin` and copied by
the install step. Everything uses the dynamic MSVC runtime (`/MD`).

## 17. Packaging and distribution

- `qt_generate_deploy_qml_app_script` (which runs `windeployqt` with QML import scanning) produces
  the install tree; the install step adds the Swift runtime DLLs, the MSVC runtime (app-local or
  the VC++ redistributable), `3du-converter.exe`, Inter, and the notices.
- CPack builds a **portable ZIP** and an **installer** (WiX MSI, or Inno Setup if WiX's toolset
  proves awkward) that registers file associations and Start menu entries. MSIX is optional later.
- **Signing:** apply to the SignPath Foundation's free signing for open-source projects; Azure
  Trusted Signing is the paid fallback. Unsigned builds show SmartScreen warnings until reputation
  builds, and the release notes say so.
- Distribution through GitHub Releases first, then a WinGet manifest.
- **x64 first.** ARM64 needs Qt `msvc2022_arm64` binaries, the Swift `aarch64-unknown-windows-msvc`
  runtime and an ARM64 converter build; validate all three before shipping it.
- Every release is installed on a clean Windows 11 machine (or Windows Sandbox) with no Qt,
  Swift, Rust or Visual Studio, then opens the sample show, plays audio and exports a PDF.

## 18. Phases

Each phase ends with its gate; PROGRESS.md records what actually ran.

### W0 — Documentation and technical validation

Documentation (this plan, PARITY.md, reconciled ARCHITECTURE/DESIGN/RESEARCH/README/AGENT_PROMPT)
in its own commit. Then focused prototypes under `apps/windows/` with measurable gates:

| Prototype | Passes when |
|---|---|
| Qt toolchain and app startup | Pinned Qt installs scriptably; a QML window starts from a CMake preset; cold start under 1 s |
| Swift DLL from C++ | CMake builds `FieldworkCore`, links it, calls ABI v1 through RAII wrappers; Swift runtime located automatically |
| Scene-graph canvas | Batched dots, symbols, strokes and atlas labels for the 350 × 150 fixture at 60 Hz, within §7 budgets |
| Drag through the bridge | Dragging performers previews per frame and commits one undoable command through the core |
| Timeline and playhead | Waveform and lanes render once; the playhead moves at 60 Hz without rebuilding them |
| Audio clock | WAV and MP3 decode; measured drift under 1 ms over 3 minutes against the sample clock; latency reported; pre-roll and seek correct; WSOLA quality acceptable at 0.5× and 1.5× |
| High DPI | Correct, crisp output at 100, 125, 150 and 200 % and when moving between monitors |
| Deployment | Installed tree runs on a clean machine; size recorded; dependency list complete |
| Licensing | Module allowlist check works; notices assembled; `qsb` license and exception confirmed |
| Accessibility | Narrator reads toolbar, panels and canvas performers |
| Visual prototype | Toolbar, navigator, canvas, inspector, timeline and status bar with the Fieldwork style, reviewed against the Mac app and §12 in light and dark |

No production screens are built until the canvas, audio and visual prototypes pass.

#### W0 results (2026-12-02)

Measured on the development machine (AMD Radeon RX 6600, 165 Hz monitor, Windows 11, release
build, Direct3D 11). Commands are in [PROGRESS.md](PROGRESS.md).

| Prototype | Result |
|---|---|
| Qt toolchain and app startup | **Pass.** `scripts/install-qt-windows.ps1` installs Qt 6.12.1 (five modules, SHA-1 verified); `scripts/build-windows.ps1` configures, builds and tests from presets. First frame 330–450 ms cold, 715 ms with the full prototype on first launch. |
| Swift DLL from C++ | **Pass.** `cmake/FieldworkCore.cmake` builds `FieldworkCore.dll` with SwiftPM, finds the runtime from `swift -print-target-info` and copies the 18 DLLs it reaches. `fw_contract_test` covers ABI v1, errors, round trips and the preview ABI. |
| Scene-graph canvas | **Pass.** 350 × 150 with labels on every field style: 165 fps (vsync), GUI-thread polish 0.53–0.7 ms (max 1.4 ms), sync 25–40 µs, field built once. 1000 performers: polish 1.6 ms, still 165 fps. The frame copy through the ABI takes 89 µs median. |
| Drag through the bridge | **Pass.** Preview per pointer move with step snapping (Alt bypasses), one undoable translate on release; tested in Swift and C++. |
| Timeline and playhead | **Pass.** Ruler, set lane and waveform build once per show; the playhead is a transform node that moves only when its device pixel changes. |
| Audio clock | **Pass.** 180 s: residual between the extrapolated and the device clock mean 0.010 ms, max 0.039 ms; monotonic; device vs QPC +0.4 ppm; latency 10 ms. Pre-roll from −1 s and seek to 60 s are correct. WAV and MP3 decode (190 s in 0.5–0.7 s). WSOLA keeps pitch within 0.5 % at 0.5×, 0.75× and 1.5×, keeps a flat envelope and single clicks, at about 10 ms of CPU per second of output. MP3 encoder delay found (§9). |
| High DPI | **Pass at fixed scales.** Screenshots at 100, 125, 150 and 200 % (`QT_SCALE_FACTOR`, `--crop`) are crisp; the atlas follows the device pixel ratio. Moving between monitors of different DPI is still a manual check. |
| Deployment | **Pass, clean-PATH only.** `cmake --install` lays out `bin/` (exe, Qt through `qt_generate_deploy_qml_app_script`, Swift runtime, MSVC runtime), `plugins/`, `qml/` and `licenses/`: 57 files, 112 MB; the CPack ZIP is 43 MB. The extracted ZIP runs with only System32 on PATH. Largest files: `_FoundationICU.dll` 36.5 MB, Qt6Core 10 MB, `FieldworkCore.dll` 9.6 MB. A clean virtual machine run remains for W6. |
| Licensing | **Pass.** Configure fails on a linked Qt module outside the allowlist; install fails on a deployed one (`cmake/CheckDeployedLicenses.cmake`, tested with an injected module) or on QML debugging plugins. Notices: LGPLv3, GPLv3, Qt SBOMs, Inter OFL, Swift and ICU licenses. |
| Accessibility | **Partial.** The UI Automation tree (what Narrator reads) names the toolbar, every button, toggle and tab list, the panels, set and section lists, inspector groups and fields, splitters, the timeline and the status bar. The canvas reads the shared summary and has each placed performer as a child with its section, name, position in words and selection (W5, `CanvasAccessibility`); `--accessibility-tree FILE` writes the tree from inside the app. A spoken Narrator pass is manual. |
| Visual prototype | **Pass for review.** Toolbar, navigator, canvas with its tool cluster, inspector, timeline panel and status bar in the §12 style with Inter, in light and dark, at the Mac's panel sizes (220, 260, 180, 22). |

Findings that change later phases:

- Sample the clock in `updatePolish()` and request the next frame from `updatePaintNode()`
  while playing; driving frames from `afterAnimating` did not render.
- `QGuiApplication` consumes `--style` from the command line, so app options avoid Qt's names.
- A GUI-subsystem executable has no usable stdout; diagnostics go to `--report FILE`.
- MP3 encoder delay must be trimmed in W5 (§9).
- `_FoundationICU.dll` is a third of the install. W6 should check whether a smaller ICU data
  build is possible.

### W1 — Shared editor extraction

§4 steps. Gate: Mac functionality intact and its tests green; `FieldworkEditor` tests green on
Mac and Windows; no platform imports in shared packages (checked in CI).

#### W1 status (2026-12-02)

Steps 1, 2 and 6 done on Windows: `FieldworkEditor` with `EditorController`, the canvas value
types and the platform protocols; the Mac `EditorModel` forwards to it. The Mac build is still
open (the platform-import CI check arrived in W6); steps 3–5 (`CanvasInteraction`, `CanvasScene`,
`TimelineLayout`) remain.

### W2 — ABI v2 and C++ integration

§5 and §6 without real screens. Gate: the acceptance flow runs headless through the C++
wrappers; contract tests green.

#### W2 status (2026-12-02)

The editor surface, canvas frames and pointer, jobs, encode, audio import and waveform are
exported and covered by Swift and C++ contract tests; the Windows app runs on them and its main
controls send intents. Open: the timeline frame and pointer, canvas keys, job progress, and
generated QML models (the bridge exposes state parts as `QVariantMap`s for now).

### W3 — Application shell and design system

Style and components, Welcome, New Show (four steps), document controller, menus and shortcuts,
settings, appearance (System/Light/Dark), workspace layout, open progress, recovery prompt.
Gate: a polished shell that creates, opens, saves, reverts and recovers documents.

#### W3 status (2026-12-02)

Shell in place: Welcome, the four-step New Show flow, open progress, `DocumentController`
(exclusive file handle, atomic `ReplaceFileW` saves, Save As, Revert, close prompts, title and
save state), crash journals with lock files and the launch recovery prompt, menus in the toolbar
row with shortcuts and access keys, Settings, System/Light/Dark and per-user pane sizes. Built,
contract-tested and checked in offscreen screenshots; the click-through gate (create, open, save,
revert, recover in the running app) still needs a manual pass. Open: generated design tokens,
MP3 in New Show, the Window menu's document list.

### W4 — Main editor

Canvas (all three field styles), interaction, navigator, inspectors (set, note, timing, issues,
performer, group, form, path), toolbar, status bar, banners, arrange bar, Draw Next Set bar,
curve controls, tool cluster, focus mode. Gate: every editing row in PARITY.md passes on Windows.

#### W4 status (2026-12-03)

Built on the shared `CanvasInteraction` (input, transform and overlay display list) with the
canvas, inspector contexts, roster editors, arrange and Draw Next Set bars, curve controls,
banners, prompts, coach marks and focus mode in QML. Unit-, contract- and screenshot-checked;
the gate's hands-on pass over the editing rows is still to do, so those rows are 🟡 in PARITY.md.
Open: the Mac `FieldCanvasView` still uses its own input code and should move onto
`CanvasInteraction`; canvas performers as accessible children.

### W5 — Media, timeline, import and export

Timeline, waveform, transport and rates, anchors and alignment, tempo conflicts, project
settings, `.3du` import and report, export sheet with PDF preview, coach marks, accessibility.
Gate: the same show is created, aligned, saved, reopened and exported on both platforms.

#### W5 status (2026-12-06)

Built: the WASAPI player as the editor's clock (`HostTransport`: the frontend reports heard
seconds per play segment), rates through the Swift WSOLA stretcher, MP3 through Media Foundation
with the gapless trim, waveform and anchor dragging and removal in the timeline, Project Settings
(rules moved into the shared editor), the coordinate export sheet with a `Windows.Data.Pdf`
preview drawn on a WARP device (the default GPU path crashed an AMD driver at exit), `.3du`
import through the shared `DrillImporter` (choices, pipeline and report wording moved out of the
Mac view code into `DrillConvert`) with the import report and realignment, contrast themes and
the animation setting, canvas performers as accessible children and announcements. The
converter is copied beside `Fieldwork.exe` from `build/converter/`.

Open: the gate (the same show created, aligned, saved, reopened and exported on both
platforms) and the hands-on pass; audio device changes (`IMMNotificationClient`); an output
latency calibration UI; the field canvas in contrast themes; the Mac build of the moved code.

### W6 — Performance, parity and distribution

Cross-platform document and geometry comparisons, renderer goldens, benchmarks, latency, DPI,
keyboard-only use, Narrator, installer, clean-machine test, CI, documentation. Gate: DESIGN's M3
exit gate.

#### W6 status (2026-12-07, first pass)

Built:

- **Cross-platform golden** (`CrossPlatformGoldenTests` in `FieldworkEditor`,
  `spec/fixtures/editor-canvas.json`): the SHA-256 of each fixture saved again (saving is
  reproducible: fixed ZIP times, the vendored SQLite) and, at a 1200 × 700 viewport, every canvas
  dot and overlay item for each set, a selection and the frame halfway through each move. Mac and
  Windows CI both run it through `scripts/test-portable.*`, which now include `FieldworkEditor`
  and fail when a shared package imports a UI framework (the W1 gate's CI check).
- **Renderer goldens** (`render_goldens` in ctest, label `gui`): `Fieldwork.exe` draws the paths
  fixture in all four field styles, in light, zoomed and at 1, 1.25, 1.5 and 2 device pixels per
  point, and `first-light` with labels and a selection; `--crop=canvas` keeps the field only. A
  fresh `FIELDWORK_PROFILE`, `--reduce-motion` and WARP (`QSG_RHI_PREFER_SOFTWARE_RENDERER`) make
  repeated runs pixel-identical here; the comparison allows 0.4 % of pixels off by more than 40
  levels and a mean difference of 1.5.
- **Installer**: CPack builds the ZIP and a per-machine MSI with WiX 5 (a .NET tool installed into
  `build/tools` by `scripts/package-windows.ps1`): Start menu shortcut, `.fieldwork` opens in
  Fieldwork, `.3du` lists Fieldwork under Open with, a fixed upgrade code. `Fieldwork.exe` carries
  the app icon (`resources/fieldwork.ico`, packed from the Mac icon by
  `scripts/generate-windows-icon.py`) and a version resource.
- **Clean-PATH run** (`scripts/smoke-windows-package.ps1`): the extracted ZIP, with only System32
  on PATH, opens `first-light`, draws it and writes its coordinate PDF (`--export-pdf`).
- **CI** (`windows-app` job): converter, Swift, cached Qt, build, ctest with the renderer goldens,
  ZIP and MSI, the clean-PATH run; the packages are kept as a build artifact.
- **Benchmarks**: the 350 × 150 fixture at 60 Hz in three styles (PERFORMANCE.md).

Fixed on the way: the install-time license check had failed since `QtQuick.Dialogs` arrived in
W3, because it deploys the Qt Quick Controls styles, the dialogs' fallback and
`Qt.labs.folderlistmodel` (all LGPL-3.0-only in Qt's SBOM, now on the allowlist); editing
`FieldworkEditor` did not rebuild `FieldworkCore.dll`; `build-windows.ps1` failed when its output
was redirected.

Open:

- The renderer goldens and the MSI have not yet run on the CI image; the first run shows whether
  WARP and font rasterization on Windows Server match this machine within the tolerance.
- The MSI has not been installed: this machine runs Windows 11 Home (no Windows Sandbox) and a
  per-machine install changes the system. The clean-machine test (install, open, play, export,
  uninstall) still needs a virtual machine or Sandbox.
- Signing (SignPath Foundation application), WinGet, GitHub Releases.
- The package grew to 55 MB (ZIP) / 46 MB (MSI) from W0's 43 MB: every Qt Quick Controls style
  ships for the dialogs' fallback. Dropping unused styles and a smaller ICU data build are the
  size work.
- Acceptance: DESIGN's demonstration scripted end to end in the app (§15); keyboard-only and
  Narrator passes; a `drill1`-class benchmark; the W4/W5 hands-on passes and the cross-platform
  gate on a Mac.

### W7 — Acceptance in the running app

Not a milestone of the original plan: the hands-on passes that W3–W6 left open, done as UI
Automation scripts that drive `Fieldwork.exe` on a desktop (no one else may use it during a run).
Gate: DESIGN's acceptance demonstration (§15) passes end to end in the app.

#### W7 status (2026-12-07)

Built (`apps/windows/tests/desktop`):

- `FieldworkUia.psm1`: finds controls by accessible name and uses them through UI Automation
  patterns (Invoke, Value, SelectionItem, Toggle); pointer and key input goes through `SendInput`
  only after checking that a Fieldwork window is in the foreground. Each run uses a fresh
  `FIELDWORK_PROFILE` and a scratch folder.
- `--qt-dialogs` makes the app choose files in Qt's dialog inside its own window; the scripts
  steer it to the scratch folder by typing the path (Ctrl+L), so no Windows file dialog opens.
- `acceptance.ps1` (27 checks): New Show (college football, 12 trumpets, 8 mellophones,
  12 baritones, 16 measures at 120), the tour closed, Place All, a line of 16 and an arc of 16
  drawn on the field, Add Set › 16 counts, Ctrl+A and nudges of 1 and 4 steps, Undo and Redo,
  a click track imported through the dialog, two Align Here pins (m1 b1 at 2.000 s, m5 b1 at
  10.050 s), playback across the arrival, Ctrl+S through the dialog, reopening with the same
  positions and pins, and the 34-page coordinate PDF written through the export sheet.
- `editing.ps1` (47 checks) on a copy of `first-light`: click, Shift-click and box selection,
  Deselect All, nudges of 1 and ¼ step, exact coordinates, drag with undo and Escape, Clear
  Position, Zoom In and Fit Field, Hide Panels, field style and circles, previous and next set,
  renaming and deleting a set, Add Note, Revert to Saved, Tab order and keyboard-only editing,
  Space to play and pause, and crash recovery after killing the process.

Fixed on the way (each found by these runs):

- A canvas click hid the panels: the bridge set the focus-mode flag on every pointer press.
- Number fields: one re-committed the value it showed (a preset's count 0 under a minimum of 1),
  looping through `setMoveCounts` until the window stopped refreshing, which also froze the
  tour; and every field cut its binding to the model on its first commit, so undo, drags and
  nudges no longer showed in the inspector.
- Align Here and Align Set Here were disabled whenever the playhead sat between sets, which is
  where pins go; the Mac only requires audio.
- Revert rebuilt the editor with the preferences from when the file was opened, bringing back a
  tour the user had closed.
- The export sheet offered the PDF at the drive root; it now suggests it beside the show.
- Screen readers could not press the custom tabs, tool picker, list rows, section headers,
  welcome tiles, pop-up menu rows (Add Set's counts menu), the play button, or the Settings
  switches and cards; the Measure and Beat inputs were unnamed; the timeline said "1 sets".
- Keyboard only: Tab now reaches the sidebar switcher (Left and Right choose), the set list
  (Up, Down, Home and End change the set) and the Measure and Beat inputs.
- CI: Qt's archives are extracted with 7-Zip where the runner's `tar` lacks LZMA; the shared
  canvas code imports CoreGraphics explicitly, which the macOS 26 SDK requires.

Open: the Mac half of the cross-platform gate (the same show on both platforms); a spoken
Narrator pass; the roster, paths, Draw Next Set, project settings, tempo conflicts, `.3du`
import and the remaining 🟡 rows in PARITY.md; dialog default and cancel keys; the MSI on a
clean machine.

### W8 — Application parity

Not a milestone of the original plan: the ⬜ rows of PARITY.md's current-milestone sections,
which were mostly built during W3–W5 and never recorded, and the gaps among them. Gate: no ⬜
row left in the Windows column outside the future (M2 and later) features.

#### W8 status (2026-12-08)

Built:

- **Single instance** (`platform/SingleInstance`): one Fieldwork per user session and settings
  profile, as on the Mac. The first process holds a named mutex (`Local\Fieldwork-<hash of the
  settings folder>`) and a message-only window; a later launch, such as Explorer's Open on a
  `.fieldwork` or a taskbar icon, sends its files there with `WM_COPYDATA`, allows that process
  the foreground and exits. The running Fieldwork opens each file, or brings forward the window
  of a show that is already open, so a show never has two writers; with no file it brings its
  latest window forward. Scripted runs (`--screenshot`, `--open`, `--export-pdf` and the rest)
  always stand alone, and a separate `FIELDWORK_PROFILE` is a separate Fieldwork. No Qt Network:
  only Win32. Checked by `single_instance` in ctest (label `gui`), which only reads window titles.
- File › Open Recent gains Clear Menu (the Welcome window already had Clear).
- Pane dividers take Tab and move 16 points with the arrow keys (Home and End go to the limits),
  show a focus ring, and screen readers adjust them as sliders, as the Mac's dividers adjust.

Recorded: Same file on both systems, assignment and warnings analysis pass in the shared tests on
both CI jobs; the panel layout was checked at the minimum window size. The other rows (recent
shows, read-only documents, open progress, the sample show, tour progress, resizable panes, full
screen, appearance) are built and move to 🟡 until a desktop pass drives them.

#### W8 desktop pass (2026-12-08)

Three more scripts in `tests/desktop`, run with the two from W7 on an idle desktop:
`workspace.ps1` (29 checks: recent shows and Clear Menu across a restart, the sample, tour
progress, full screen, appearance, dividers, dialog keys, a read-only show), `drill.ps1` (46:
roster, quick shapes and forms, Draw Next Set, set fields, split, holds, Project Settings, a tempo
conflict, warnings) and `import.ps1` (11: a `.3du` from opening to its report). All five pass:
acceptance 27, editing 47, workspace 29, drill 46, import 11.

Fixed on the way:

- Dialogs ignored Enter and Escape: nothing gave their content focus when they opened.
- Left, Right and Home are window shortcuts (previous and next set, go to start), so they never
  reached a focused divider, the sidebar switcher or the set list; those now keep them.
- Steppers (split count, holds, tempo range, Add Section's count) took no keyboard focus, and a
  click cut their binding to the show; they now step with Up and Down and only report the step.
- Ctrl+Q did nothing on the Welcome window; unavailable menu entries read as available; the roster
  section controls and the closed warnings list were invisible to screen readers.
- Import Drill's Return and Escape shortcuts took those keys from its own file dialog.
- In the shared editor (both platforms): undoing an added or split set jumped to the last set; it
  now stays at the same place in the list.

Open: open progress for a large show, the `.3du` import's progress and Cancel, path waypoints and
curved legs, form handles and the remaining 🟡 rows; a spoken Narrator pass; the two Mac app test
failures from CI (PROGRESS.md).

## 19. Future features

| Feature | Lands in | Windows-specific work |
|---|---|---|
| Bézier, ellipse, freehand and composite forms; pinned assignment previews; follow-the-leader; block rotation | Core + `FieldworkEditor` + `CanvasScene` | Inspector panels only |
| Meter changes after sets, count insert/delete, impact previews | Core impact plans | One dialog |
| Metronome, count-in, loops | Core computes click sample frames from the timing map | Mixing clicks into the WASAPI stream |
| Tap alignment | `FieldworkEditor` draft taps on the audio clock | None beyond input |
| MusicXML, `.dots`, CSV, dot books and charts | Core and `DrillExport` | File dialogs |
| Printing | Shared page layout | Print dialog and spooling |
| Video export | Deterministic frames from the shared renderer | Media Foundation Sink Writer |
| **3D (M5)** | Decided by a prototype | See below |

**3D.** The evaluator already produces x, y, z and facing. An M5 prototype compares a shared
Rust/wgpu renderer hosted by both frontends (a `CAMetalLayer` on the Mac, a native swap chain
or RHI texture item on Windows), RealityKit on the Mac with a separate Windows renderer, and Qt
Quick 3D. A shared renderer is preferred because it gives identical visuals and deterministic
video export on both systems. Qt Quick 3D is GPLv3-only for open-source users (§3) and Qt does
not become the 3D engine just because it hosts the Windows UI. Rust/wgpu does not enter the 2D
Windows app unless profiling requires it.

**Linux.** Kept possible: platform code sits behind `src/platform` and `src/audio` interfaces
(PipeWire/ALSA and pdfium or poppler would replace WASAPI and `Windows.Data.Pdf`).

## 20. Maintenance rules

1. New algorithms go in the Swift core; new editing behavior in `FieldworkEditor`; new field
   primitives in `CanvasScene`; presentation in SwiftUI/AppKit or QML/C++.
2. Never implement the same editor behavior twice. If Windows needs a behavior the Mac has in
   view code, move it into `FieldworkEditor` first.
3. A feature that needs frontend work on both platforms gets a PARITY.md row; it is done when both
   frontends pass its acceptance criteria, or the row says what is pending and why.
4. Document semantics, geometry, timing and editing behavior may never diverge between platforms.
5. Shared packages never import UI frameworks; CI enforces it.

## 21. Risks

| Risk | Mitigation |
|---|---|
| The extraction destabilizes the working Mac app | Small steps, Mac goldens and tests per step, no behavior changes mixed in |
| Swift on Windows runtime size or bugs | Measure in W0; keep the C ABI narrow; Swift 6.4 already runs the core suites on Windows |
| Text quality of atlas labels at fractional DPI | Rasterize per device pixel ratio; compare with Qt's distance-field text in W0 |
| WASAPI clock edge cases (Bluetooth, device switching) | Measure in W0; status bar warnings; calibration offset |
| Open-source Qt patch availability | Track minor releases; pin and test each move |
| Unsigned binaries and SmartScreen | Free OSS signing application early; clear release notes |

## Sources

- Qt licensing overview: <https://doc.qt.io/qt-6/licensing.html>
- Qt releases and support: <https://doc.qt.io/qt-6/qt-releases.html>; Qt 6.12 release coverage:
  <https://www.phoronix.com/news/Qt-6.12-LTS-Released>
- Module licenses: <https://doc.qt.io/qt-6/qtquick-index.html>,
  <https://doc.qt.io/qt-6/qtquickcontrols-index.html>,
  <https://doc.qt.io/qt-6/qtshadertools-index.html>,
  <https://doc.qt.io/qt-6/qtmultimedia-index.html>, <https://doc.qt.io/qt-6/qtquick3d-index.html>
- Scene graph and custom nodes: <https://doc.qt.io/qt-6/qtquick-visualcanvas-scenegraph.html>,
  <https://doc.qt.io/qt-6/qtquick-scenegraph-customrendernode-example.html>
- `QAudioSink`: <https://doc.qt.io/qt-6/qaudiosink.html>
- SE-0495 `@c`: <https://forums.swift.org/t/accepted-se-0495-c-compatible-functions-and-enums/82833>
- Inter: <https://github.com/rsms/inter>

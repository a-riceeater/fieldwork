# Progress log

## 2026-12-08: Windows application parity (W8)

The ⬜ rows of PARITY.md's current sections ([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §W8, which the
original plan did not have). Still on the `w1-shared-editor` branch.

### Completed behavior

- One Fieldwork per user session and settings profile: a later launch hands its shows to the
  running Fieldwork and exits; an open show comes forward instead of opening twice.
- File › Open Recent › Clear Menu.
- Pane dividers are adjustable from the keyboard and by screen readers.

### Tests

- `single_instance` (ctest, label `gui`, 8 checks): another show opens in the running process,
  the same show keeps one window, a bare launch exits, another profile runs on its own.
- The editor at 1024 × 720 (screenshot): the whole field, every panel and the timeline fit.
- ctest 4/4.

### Desktop pass

- `tests/desktop` now has five suites, all passing on an idle desktop: acceptance 27, editing
  47, workspace 29, drill 46, import 11. PARITY.md has 38 Windows rows done and 73 partial.
- Fixed from them: dialog Enter and Escape, focused controls losing Left, Right and Home to
  window shortcuts, keyboard and binding bugs in steppers, Ctrl+Q on Welcome, screen-reader
  gaps (disabled menu entries, roster section controls, the warnings disclosure), Import Drill's
  keys over its file dialog, and (shared editor) undo of an added set jumping to the last set.
- Acceptance failed twice on the first run right after a build; it now waits for the field to
  settle before clicking dots. It passed the four runs after the failure and the final run with
  that wait.

### Not yet checked

- Open progress for a large show; the `.3du` import's progress and Cancel; path waypoints,
  curved legs and form handles in the running app; a spoken Narrator pass.

## 2026-12-07: Windows acceptance in the running app (W7)

The hands-on passes left open by W3–W6, as UI Automation scripts that drive `Fieldwork.exe` on
the desktop ([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §W7, which the original plan did not have). Still
on the `w1-shared-editor` branch.

### Completed behavior

- `apps/windows/tests/desktop`: `FieldworkUia.psm1` (controls by accessible name, UIA patterns,
  `SendInput` only with Fieldwork in the foreground), `acceptance.ps1` (DESIGN's demonstration,
  27 checks) and `editing.ps1` (editing rows, revert, recovery and keyboard-only use, 47 checks).
- `--qt-dialogs` chooses files in Qt's dialog inside the window, so the scripts never open a
  Windows file dialog; they steer it to their scratch folder.
- Fixes found by the runs: a canvas click no longer hides the panels; number fields no longer
  loop on a clamped value or lose their model binding after a commit; Align Here works between
  sets; Revert keeps a closed tour closed; the PDF is offered beside the show; screen readers can
  press the custom tabs, list rows, section headers, welcome tiles, menu rows, play button and
  Settings switches and cards; the Measure and Beat inputs are named and reachable by Tab, as are
  the sidebar switcher and the set list (arrow keys change the set).
- CI fixes from the W6 run: Qt archives extract with 7-Zip on the runner; the shared canvas code
  imports CoreGraphics, which the macOS 26 SDK needs for `CGRect` and `CGPoint` members.
- PARITY.md: Revert to Saved, Dirty state, Crash recovery, Click and extend selection, Select
  All / Deselect All, Drag performers, Nudge, Exact coordinates, Add set, Delete set and Align
  Here pass on Windows; the document and welcome rows are 🟡 with notes.

### Commands actually run

- `apps/windows/tests/desktop/acceptance.ps1`: 27 of 27 checks pass (New Show with 32 performers,
  line and arc, a 16-count set, nudges, undo and redo, audio, two pins, playback, save, reopen,
  a 34-page PDF matching the preview).
- `apps/windows/tests/desktop/editing.ps1`: 47 of 47 checks pass.
- `scripts/build-windows.ps1` and `ctest --preset x64-release`: contract, mp3_gapless and
  render_goldens pass.
- `scripts/test-portable.ps1`: every portable package passes, with the new bridge test that a
  canvas press leaves the panels shown and that a new show's state encodes through its first
  edits.

### Not done

- CI (run 47935596169): `windows-app` (renderer goldens on the runner's WARP, ZIP, MSI, the
  clean-PATH run) and `windows-portable` pass; on the Mac the portable tests, the shared editor
  and its golden now pass, and the Mac app tests run for the first time on this branch. Two of
  them fail and need a Mac to fix: `EditorLayoutTests.testTightPerformerIntervalsRemainVisibly
  SeparateAtMidrangeZooms` (dots now cover the half-meter gaps at zoom) and
  `PlaybackPerformanceTests.testFrameUpdatesReachNativeSurfacesWithoutInvalidatingDocumentUI`
  (the field canvas has no state during playback), both from moving the canvas into
  `FieldworkEditor` in W1–W4.
- The Mac half of the cross-platform gate, a spoken Narrator pass, dialog default and cancel
  keys, the roster, paths, Draw Next Set, project settings, tempo conflicts and `.3du` import in
  the running app, and the MSI on a clean machine.

## 2026-12-07: Windows performance, parity and distribution (W6, first pass)

The checks that keep the two platforms in agreement, the Windows CI job, the installer and the
first Windows benchmarks ([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §W6). Still on the
`w1-shared-editor` branch.

### Completed behavior

- Cross-platform golden: `CrossPlatformGoldenTests` pins the saved bytes of `first-light` and the
  paths fixture and the canvas dots and overlay (view points) for every set, a selection and
  mid-move frames in `spec/fixtures/editor-canvas.json`. The portable test scripts run
  `FieldworkEditor` and reject UI framework imports in shared packages.
- Renderer goldens: `render_goldens` (ctest, label `gui`) renders ten canvas cases through
  `Fieldwork.exe` on WARP and compares them with `apps/windows/tests/rendering/goldens`.
- Scripted runs: `--crop=canvas`, `--dark` and `--export-pdf FILE`.
- Packaging: the MSI (WiX 5 through CPack, `scripts/package-windows.ps1`) with a Start menu
  shortcut and `.fieldwork` / `.3du` associations; the app icon and version resource;
  `scripts/smoke-windows-package.ps1` runs the extracted ZIP with only System32 on PATH.
- CI: a `windows-app` job builds, tests, packages and smoke-tests the app.
- Fixes: Qt Quick Dialogs' modules on the license allowlist (installs had failed since W3);
  `FieldworkCore.dll` rebuilds when `FieldworkEditor` changes; `build-windows.ps1` works with
  redirected output.

### Commands actually run

- `swift test` in `packages/FieldworkEditor` (20 tests, 0 failures); the golden was regenerated
  with `FIELDWORK_UPDATE_GOLDENS=1` and fails when a coordinate is changed by 0.01.
- `scripts/build-windows.ps1`: build and `ctest` (contract, mp3_gapless, render_goldens) pass.
  `render_goldens` matched exactly on a second run and failed with a swapped golden.
- `scripts/package-windows.ps1`: `Fieldwork-0.1.0-windows-x64.zip` 55.1 MB and `.msi` 45.8 MB;
  the license check passes with 35 Qt modules.
- `scripts/smoke-windows-package.ps1`: the extracted ZIP opened `first-light`, drew it and
  exported 22 PDF pages with only System32 on PATH.
- `Fieldwork.exe --benchmark 5` on the 350 × 150 fixture in three styles (PERFORMANCE.md).
- Both portable test scripts' import checks were tried on sample files that import SwiftUI,
  Combine and `struct AppKit.NSColor`.

### Not done

- The `windows-app` CI job has not run yet (nothing pushed during the work); the Mac CI run of
  the new golden is the first Mac check of it.
- Installing the MSI and the clean-machine test; signing, WinGet and Releases.
- Package size (unused Qt Quick Controls styles, ICU data), the scripted acceptance demonstration,
  keyboard-only and Narrator passes, a `drill1`-class benchmark, the W4/W5 hands-on passes.

## 2026-12-06: Windows media, timeline, import and export (W5, first pass)

Windows now plays, aligns, imports and exports a show the way the Mac app does
([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §W5). Still on the `w1-shared-editor` branch.

### Completed behavior

- Audio: `HostTransport` in `FieldworkEditor` lets the frontend's output drive the editor clock
  (one segment per play, seek or rate change; falls back to the editor's own clock). The Windows
  `AudioPlayer` plays through WASAPI at the device rate, at 0.5× and 0.75× through the Swift WSOLA
  stretcher (`fw_stretcher_*`), and reports the presented position minus the user's calibration.
  MP3 is decoded from memory by Media Foundation with the LAME gapless trim; the core keeps
  decoding WAV.
- Timeline: anchor pins drag to a new time and are removed from their context menu.
- Project Settings: the apply rules moved from the Mac sheet into the shared editor
  (`applyProjectSettings`, one undoable change); a Windows dialog with counting, field preset
  cards and a custom size.
- Export: `fw_editor_coordinate_pdf` (rounding, set charts, private names, the selection); the
  Windows sheet previews the pages through `Windows.Data.Pdf` on a WARP device and saves the PDF.
- `.3du` import: the Import Drill rules, the converter pipeline and the report's plain-language
  wording moved from the Mac view code into `DrillConvert` (`DrillImportChoices`,
  `DrillImporter`, `ImportReport`); the bridge runs imports with progress, Cancel and
  realignment (`fw_import_*`). On Windows, File › Open accepts `.3du`, the Import Drill window
  converts with the bundled converter, the show opens with its recording aligned, and the import
  report offers Try This Guess / Try Again.
- Accessibility: the canvas summary moved into the shared editor; Narrator reads each placed
  performer as a child of the canvas (`fw_canvas_accessibility`); editor errors are announced
  (`fw_editor_announcements`); Windows contrast themes switch the tokens to the theme's system
  colors and the animation setting removes animations (`SystemPreferences`).
- Scripted runs: `--action`, `--audio`, `--wait`, `--import`, `--import-to`, `--import-choice`,
  `--high-contrast`, `--reduce-motion` and `--accessibility-tree FILE`.

### Commands actually run

- `swift test` in `packages/FieldworkEditor` (19 tests), `packages/DrillBridge` (27 tests) and
  `packages/DrillDocument --filter DrillConvertTests` (15 tests), 0 failures.
- `scripts/build-windows.ps1`: build and `ctest` pass, including `mp3_gapless`.
- Offscreen screenshots: Project Settings, the export sheet with 46 previewed pages, the Import
  Drill window, an import of the converter's synthetic drill with a clean report, the same import
  with a MusicXML count track and a recording (realignment offered), and the editor in a contrast
  theme. The accessibility tree dump lists the canvas performers with positions and selection.

### Not done

- The W5 gate: the same show created, aligned, saved, reopened and exported on both platforms,
  and the hands-on pass. The app was not driven on the desktop, so PARITY.md marks these rows 🟡.
- The Mac app was not built here: `ProjectSettingsSheet`, the import dialog, report sheet and
  canvas view now call the shared code and need a Mac build and test run.
- Audio device changes, an output latency calibration UI, the field canvas in contrast themes,
  smooth playback measurements.

## 2026-12-03: Windows main editor (W4, first pass)

The Windows editor now edits a show the way the Mac app does: the canvas takes clicks, drags,
keys and the wheel, and the inspector, roster, bars and prompts drive the shared editor
([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §W4). Still on the `w1-shared-editor` branch.

### Completed behavior

- `FieldworkEditor`: `CanvasInteraction` is the Mac `FieldCanvasView` input state machine moved
  into the shared package: transform (fit, follow the layout until the user zooms, zoom about
  the pointer), click, Shift-click, box select, drags with axis lock, snap and Alt bypass, form
  grips, path waypoints and curved legs, notes, the curve tool, nudges, Space-pan and Space-tap
  play, Escape order and cursors. `overlay()` returns the previews, grips, paths, notes and
  ghosts as a display list with role colors, so both frontends draw the same marks. New: single
  keys V, L, A, T and C choose tools while the canvas has focus (Ctrl+Alt chords collide with
  AltGr). The Mac canvas still uses its own copy of this logic; switching it is open.
- Bridge: `fw_canvas_input/resize/command/view/overlay` replace `fw_canvas_pointer`; the
  `context` state part describes the note, performer, group, forms, path, timing, warnings and
  roster facts; intents for notes, circles, arcs, forms, tempo ranges, warnings, the draft's
  sections and previous-set overlay; focus mode and tour fallback hints in the state.
- Windows canvas: Qt input (with middle-drag pan and touchpad versus wheel) goes to the shared
  interaction; the overlay is drawn in the scene graph under and over the dots, with text through
  `QSGTextNode`.
- QML: inspector contexts (note, set, timing in all three modes, performer, group, form, path,
  warnings remembered per user); arrange bar with Spell and spacing; unplaced banner; curve
  controls; Draw Next Set bar; arranging banner with Cancel; roster section symbol and letter
  editors, Select with Ctrl to extend, unplaced marks and Add Section; timing conflict, draft exit
  and alert prompts; coach marks anchored to their targets with the fallback card; Hide Panels as
  the editor's focus state with the fading playback bar; the editor's message in the status bar.
- `--intent JSON` and `--canvas-command NAME` script screenshot runs; scripted runs exit without
  the save prompt.

### Commands actually run

- `swift test` in `packages/FieldworkEditor` (18 tests, 10 of them canvas interaction) and
  `packages/DrillBridge` (18 tests), 0 failures.
- `scripts/build-windows.ps1`: build and `ctest` pass; the contract test drives selection, a
  drag and zoom through canvas events and reads the overlay.
- Offscreen screenshots: a performer with its path, a circle form with grips and the group
  inspector, Draw Next Set with previous-set ghosts, the roster with section symbols, a custom
  symbol and unplaced marks, focus mode with the playback bar, and coach marks both anchored and
  as the fallback card.

### Not done

- The gate: no hands-on pass over the editing rows in PARITY.md. At the user's request the app was
  not driven on the desktop, so PARITY.md marks the W4 rows 🟡 until someone clicks through them.
- Canvas performers as accessible children (with the accessibility work in W5); hiding the
  cursor while the focus playback bar is hidden.
- The Mac canvas on `CanvasInteraction` (it keeps its own logic, so the single-key tools are
  Windows-only for now).

## 2026-12-02: Windows application shell (W3, first pass)

The Windows app now starts at a Welcome window and manages documents the way the Mac app does:
create, open, save, Save As, revert, close with a prompt, and recover after a crash
([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §10–§11). Still on the `w1-shared-editor` branch.

### Completed behavior

- Core (ABI v2 additions): `fw_open_create/run/progress/finish/destroy` open a show on a worker
  with the Mac's five steps; `fw_recovery_inspect/restore` read and restore crash journals that
  every editor with a `recoveryDirectory` writes; `fw_catalog` lists fields, instruments and the
  default ensemble; `ShowTemplate` in `FieldworkEditor` builds a new show from the New Show
  choices. `fw_editor_encode` verifies its bytes and refuses read-only shows; the `markSaved`
  intent marks the show clean only after the frontend has written the file, then restarts the
  journal from those bytes. A clean close deletes the journal.
- C++: `fw::OpenJob`, `fw::inspectRecovery`, `fw::restoreRecovery`, `fw::catalog`.
  `FileAccess` holds an open show's file so other apps can read but not write or delete it, and
  saves through a flushed temporary and `ReplaceFileW`. `DocumentController` opens with progress,
  saves, saves as, reverts, titles the window (`*` when edited) and gives the Mac's save state
  text; each editor's journal directory is locked with a `QLockFile`, so the launch scan only
  offers journals of sessions that are gone. `AppController` runs the Welcome window and one
  window per show in one process, recent shows, the app-wide appearance, the recovery prompt and
  quitting with a prompt per unsaved show.
- Settings are an INI file under `%APPDATA%\Fieldwork` (`recentFiles`, `FieldworkAppearance`,
  `editor/preferences`, `workspace/*`). `FIELDWORK_PROFILE=DIR` moves settings and recovery for
  test runs.
- QML: Welcome window (hero, Create Show, Open Show…, Try the Sample, Recent Shows); the four-step
  New Show flow (Field with preset drawings, Ensemble with instrument menus, letters and counts,
  Music with counting mode, meter, tempo, measures and optional WAV, First Sets with a summary;
  Skip for Now at each step); open progress window; Recover / Discard / Decide Later prompt; the
  menu bar (File Edit Drill View Playback Window Help) in the toolbar row with Alt+letter and
  arrow keys, and the Mac's shortcuts; Save / Don't Save / Cancel on close; Revert confirmation;
  recovered and read-only banners; Settings dialog; System / Light / Dark for every window; pane
  and window sizes kept per user. A file argument opens that show (for the file association).

### Commands actually run

- `swift test` in `packages/DrillBridge` (16 tests, 0 failures) and `packages/FieldworkEditor`
  (8 tests, 0 failures).
- `scripts/build-windows.ps1`: build and `ctest` pass; the contract test now opens a new show
  through `fw::OpenJob` on a thread and recovers a journal through the C++ wrappers. One run
  during a concurrent build failed only its frame-time p99 check and passed when run alone.
- Offscreen screenshots: `--welcome`, `--new-show 0..3`, the editor at 1024 and 1440 px wide,
  and the recovery prompt in dark and light, found from a journal left by a killed process.
- A UI Automation run created a show through the flow and added a set (title `*Untitled Show`);
  it was stopped before saving. Interactive checks are left to the user.

### Not done

- Click-through checks of Save As, the close prompt, reopening from Recent Shows, Recover and
  Revert in the running app.
- MP3 in the New Show flow (WAV only until the Windows decoder lands); Window menu list of open
  shows; Help beyond Getting Started; project settings (W5); Export (W5).
- The design tokens are still hand-written in `Theme.qml`, not generated from
  `design/tokens.json`.

## 2026-12-02: Shared editor controller and ABI v2 (W1 and W2, first pass)

Editing behavior moved out of the Mac app into the portable `FieldworkEditor` package, and the
Windows app now edits through it over ABI v2 ([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §4–§6). Work is on
the `w1-shared-editor` branch until the Mac build is checked.

### Completed behavior

- `packages/FieldworkEditor`: `EditorController` holds the Mac `EditorModel`'s state and commands
  (sets, roster, notes, selection, placement, arrangement jobs, Draw Next Set, forms, paths, timing,
  audio import, playback, preferences, tour) with `EditorChanges` masks instead of Combine, plus
  `CanvasState` and its value types. Platform protocols: `PreferencesStore`, `AudioTransport`
  (`ClockTransport` without audio), `Announcer`, `EditorDocumentHost`. Arrangement work is an
  `ArrangementJob` the platform runs on a worker.
- Mac: `EditorModel` is a forwarding `ObservableObject` over `EditorController`; AVFoundation
  playback, the display link, accessibility announcements and the document stay Mac-side.
  `FieldworkEditor` is added to `project.yml`. **Not yet built or tested on a Mac.**
- ABI v2 (`fw_abi_version` 2): `fw_editor_create/destroy/intent/state/tick/encode/import_audio/
  waveform`, `fw_canvas_frame`, `fw_canvas_pointer` and `fw_job_take/run/cancel/commit/destroy`.
  About 60 JSON intents; state parts document, inspector, status, toolbar, alerts, tour, playback
  and preferences.
- C++: `fw::Editor` and `fw::Job` RAII wrappers. `EditorBridge` applies change masks by re-reading
  only the named parts, runs jobs on the thread pool and commits them on the GUI thread, and
  persists preferences in `QSettings`.
- Windows controls that now edit: tools, snap, circles only, labels, field style, axis lock, undo
  and redo; Add Set, Draw Next Set, Delete Set and roster selection; set label, rehearsal mark,
  measures, move counts, split, Add Note, tempo for this move (counts mode) and fit mode; split at
  the playhead, Whole Counts Only, Align Here, Align Set Here and Continue Without Music; WAV
  import; Ctrl+S save to the opened file; Edited/Saved in the status bar.

### Commands actually run

- `swift test` in `packages/FieldworkEditor` (8 tests, 0 failures) and `packages/DrillBridge`
  (11 tests, 0 failures, 5 of them on the editor exports).
- `scripts/build-windows.ps1` (build and `ctest`: contract passes, now with editor intents, state,
  drag, frames, ticks and save round trips through the C++ wrappers).
- `Fieldwork.exe --benchmark 5`: 165 fps, polish about 1.0 ms, one field build.
- UI Automation on a copy of a real show: Delete Set merged the move into the next set as on the
  Mac; Ctrl+S wrote the file; it reopened with the change.

### Not done

- Mac build and tests on the shared controller (the user checks on a Mac); the CI check that
  shared packages import no platform frameworks.
- W1 steps 3–5: `CanvasInteraction`, `CanvasScene` and `TimelineLayout` are still per platform;
  Windows drags through a small selection and drag handler in the bridge.
- `fw_timeline_pointer/frame`, `fw_canvas_key` and job progress; the timeline still reads JSON.
- Dialogs: timing conflicts, alerts, draft exit, Add Section, the measures-mode tempo sheet, note
  editing, the tour. MP3 import (Media Foundation) and audio output through WASAPI.

## 2026-12-02: Windows UI follows the Mac design

The Windows editor now uses the Mac's layout, sizes, spacing, radii and colors
([WINDOWS_PLAN.md](WINDOWS_PLAN.md) §12), replacing the dense W0 prototype styling. Inspector
sections still collapse.

### Completed behavior

- Theme tokens ported from `Tokens.swift`; the component library rebuilt to match (floating panels,
  glass capsules, capsule tabs, tool picker, menus, fields, sections, steppers, chips).
- Toolbar, navigator (Sets with rehearsal chips, details and times; Roster with search and
  sections), inspector (Set, Tempo, Warnings), timeline transport and status bar laid out like the
  Mac's, with the canvas caption and tool cluster.
- The preview ABI reports each set's rehearsal mark, measures, move counts, arrival count, notes and
  tempo, the ruler marks, beats, audio pins, audio details and warning count; `fwx_waveform`
  returns min/max peaks decoded with `WAVDecoder`.
- Timeline lanes redrawn like the Mac's, from the real waveform; zoom and scroll.
- Field styles: Mac paper colors with upside-down back numbers, picker-style grass, and the new
  textured grass.
- `--open FILE` and `--size WxH` for screenshots of real shows.

### Commands actually run

- `scripts/build-windows.ps1` (build and `ctest`: contract passes).
- `swift test` in `packages/DrillBridge` (6 tests, 0 failures).
- `Fieldwork.exe --open SHOW --screenshot` in light and dark on every field style, compared with the
  Mac screenshots; `--benchmark 4` on textured grass (165 fps, one field build, one timeline build).

### Not done

- Inspector, navigator and alignment controls still show layout and current values only; edits
  arrive with ABI v2 (W2–W4).
- Dragging audio pins in the timeline, and the anchors context menu.

## 2026-12-02: Windows W0 technical validation

The W0 prototypes in [WINDOWS_PLAN.md](WINDOWS_PLAN.md) §18 are built under `apps/windows/` and
their results recorded there ("W0 results"). Every gate passes except two manual checks: moving a
window between monitors of different DPI, and a spoken Narrator pass. The canvas exposes
performers to assistive technology in W4.

### Completed behavior

- Qt 6.12.1 installs by script; CMake presets build the Swift `FieldworkCore` DLL, the C++ interop
  wrappers, the audio adapter and the Qt Quick app, and copy the Swift runtime.
- An unstable `fwx_` preview ABI gives the Qt canvas binary frames, set changes, pointer drags with
  snapping and one undoable commit, and time lookups. ABI v1 is exported with `@c`.
- A scene-graph field canvas (dots and symbols, paths, atlas labels, all three field styles) and
  timeline (ruler, set lane, waveform, transform-node playhead) with custom materials.
- Media Foundation decoding and a WASAPI output whose device clock drives the transport, with a
  probe that measures drift, pre-roll and seek. A pitch-preserving WSOLA `TimeStretcher` in
  `DrillMedia`.
- The visual prototype: Theme tokens, Inter, an original icon set and the component library
  (buttons, segmented controls, fields, scrubbable numeric fields, sections, splitters,
  tooltips) composing the editor window in light and dark.
- `cmake --install` with Qt deployment and a license check; a CPack ZIP.

### Commands actually run

- `scripts/install-qt-windows.ps1`, then `scripts/build-windows.ps1` (configure, build, `ctest`).
- `swift test` in `packages/DrillBridge` and `packages/DrillDocument` (preview ABI and
  `TimeStretcher` tests).
- `Fieldwork.exe --benchmark 10 --report FILE` with 350 × 150 and 1000 performers;
  `--screenshot` in light and dark on every field style and at `QT_SCALE_FACTOR` 1.25, 1.5 and 2.
- `fw_audio_probe --seconds 180`.
- A UI Automation tree dump of the running app (PowerShell `System.Windows.Automation`).
- `cmake --install`, `cpack`, and the extracted ZIP run with only System32 on PATH.

### Not done

- Per-monitor DPI moves, a spoken Narrator pass and a clean virtual machine run are manual.
- Inspector controls show layout only; edits arrive with ABI v2 (W2–W4).
- MP3 encoder delay trimming (W5).

## 2026-12-02: Windows frontend moves to Qt Quick

Documentation only; no code changed. The Windows app is now planned as a Qt 6 Qt Quick/QML
frontend with a thin C++ adapter over a new shared Swift package, `FieldworkEditor`, through an
editor-level C ABI v2. This replaces the WinUI 3/C# plan. Entries below that mention WinUI or C#
describe the plan at the time they were written.

- [WINDOWS_PLAN.md](WINDOWS_PLAN.md): decisions, architecture, Qt version and LGPLv3 module
  allowlist, the `FieldworkEditor` extraction, ABI v2, scene-graph field and timeline renderers,
  audio (Media Foundation + WASAPI), design system, packaging and phases W0–W6.
- [PARITY.md](PARITY.md): every Mac feature with its layer and acceptance criterion, the keyboard
  shortcut mapping and the planned features both platforms will share.
- ARCHITECTURE, DESIGN, RESEARCH, AGENT_PROMPT, README and THIRD_PARTY_NOTICES now describe one
  direction. Also corrected: the DESIGN accent token (`#5DD2D4`, as shipped) and the
  ARCHITECTURE license recommendation (the project is Apache-2.0).

Next: the W0 technical validation prototypes listed in WINDOWS_PLAN.md §18.

## 2026-10-21: Import `.3du` drills with the bundled 3du-converter

Environment: Windows 11 Home (10.0.26200), Swift 6.4 (`swift-6.4-RELEASE`), Rust 1.98.0. **No Mac
was available**, so the macOS part was written but not compiled or run. The steps to verify it
are the [first-run checklist](converter.md#first-run-on-a-mac).

### Completed behavior

- **Dependency:** `vendor/3du-converter` is a Git submodule pinned to `4288310`, which includes
  the converter's fix for mirrored drills (`--flip-x`, `--flip-y`).
- **Build:** `scripts/build-converter.sh` builds the CLI from the pinned source (`--locked`), for
  this machine or universal with `lipo`, stages it in `build/converter/` with a build-info file,
  and pre-signs it for the sandbox on macOS. `scripts/update-converter.sh` moves the pin on
  purpose and runs the tests.
- **App (not compiled):** an XcodeGen build phase and a Copy Files phase embed the converter in
  `Contents/MacOS`. `.3du` is an importable type. Opening one shows the Import Drill dialog
  (show location, approximations, page map, mirroring, steps per unit, and an optional MusicXML
  count track with a recording, offset, beat following and click check). The converted show is
  saved where the user chooses and then opens.
- **Service:** `ThreeDUConverterService` in the portable `DrillConvert` library runs the
  converter with `Process` on copies in a temporary folder, parses its JSON result, and supports
  cancellation.

### Commands actually run

| Command | Result |
|---|---|
| `cargo test --workspace --locked` (pinned converter) | All converter tests pass |
| `sh scripts/build-converter.sh --fixtures` | Native `3du-converter.exe` and the synthetic fixture; a no-change rebuild takes about 1.4 s |
| `FIELDWORK_REQUIRE_CONVERTER=1 sh scripts/test-portable.sh` | DrillTiming, DrillCore, DrillDocument and DrillBridge pass; `DrillConvertTests` 12 of 12 against the real converter |
| `sh scripts/update-converter.sh 4288310` | Converter tests, build and integration tests pass |

The script's macOS paths (architecture choice, universal builds, signing mode, refusing an
unpinned or modified source for archives) were exercised on Windows with stand-in tools only.

### Not done

- **The Mac side has not been built or run:** the XcodeGen phases, the embedded binary, the import
  dialog, signing, the sandbox and the three new app test files.
- The macOS CI job has never run on GitHub.

## 2026-10-21: Draw the next set as shapes, and spell text with performers

Draw Next Set adds a set after the current one (a copy, as Add Set makes) and
switches the canvas to drawing: the previous set shows faintly behind the field
(toggleable), the copied performers stay hidden, and every drag draws a line,
arc, block, circle or text shape without selecting anyone. A bar over the canvas
picks the shape, the sections that fill the shapes and Auto Route. Routing spreads
the chosen performers over all shapes at one common spacing and matches them with
the existing `proximityOrder` (squared-distance matching plus collision swaps); it
is not a new assignment. Performers outside the chosen sections are put back at
their previous-set spot, so leaving out guard and percussion keeps them still, and
routing again replaces the earlier route. Lines and arcs become forms with
handles, as do circles with linked diameter and neighbor spacing; blocks and text are plain positions. Drafts are view state; the
set and each route are ordinary undoable commands.

Text uses a single-stroke font (A-Z, 0-9, `. , ' ! ? - + / & #`). It is laid along
a dragged baseline, so the letters stand on it and grow to fill it. Exactly one
dot per performer is spread along the strokes: the widest spacing that needs no
more dots than performers, with joints and crossings counted once, then the
largest gaps filled. The Text tool in the toolbar spells along a drag; the Text
button beside the quick shapes centers the text on the selection and sizes it
from the shape spacing. Text is not a retained form, because that would need a
new form kind in the file format; reshaping means undo and redraw.

Validation: DrillCore suite passed on Windows (72 tests, 8 new: glyph coverage,
dots on strokes without stacking, baseline orientation, common spacing across
mixed shapes, block grids, routing holds and undo, short marches, quick text).
The macOS changes (canvas tools, draw bar, Text tool, menus) were written on
Windows and have not been compiled or run.

## 2026-10-20: Scale performer labels with zoomed-out dots

Performer labels now shrink by the same factor as small dots, including their
outline and gap from the dot. This applies to always-visible labels and selected
performers, in both label placements. Close-up font sizes stay unchanged. Cached
label images are scaled at drawing time so zooming out does not rerasterize text
or round tiny fonts to oversized pixel bounds.

Validation: unsigned Debug macOS build and app suite passed (25 tests, one
opt-in benchmark skipped), including label rendering and placement checks.
No manual UI session was run.

## 2026-10-20: Scale performer dots with the zoomed-out field

Removed the canvas's 3.5-point minimum performer radius, which made dots grow
relative to field spacing when zooming out. Dots now use the existing 0.3-meter
radius down to the minimum zoom, retaining the 9-point close-up cap. Symbol
strokes and grass/paper halos shrink with small dots too. The minimum click
target remains 7.5 points, independent of the visible radius.

Validation: unsigned Debug macOS build and app suite passed (25 tests, one
opt-in benchmark skipped), including zoom, label rendering and canvas clipping
checks. No manual UI session was run.

## 2026-10-19: Shorter, safer shape assignments in a fraction of the time

Three causes of long or odd marches and slow arrangement were traced in the code
and fixed:

- **One performer crossing the form.** Total straight-line distance ties between
  "everyone steps one dot" and "one performer runs to the far end", so the old
  matching could choose the latter. It now minimizes total *squared* travel. In a
  straight move from the previous set this also keeps every matched pair at least
  1/√2 of its start or end spacing apart, so most close passes never arise.
- **Matching the wrong move.** The cost used each performer's current position on
  the edited set, so retrying shapes on one set matched against the previous
  attempt rather than the actual march. It now uses the previous set's position
  and, when the next set is placed, the next set's position; the current position
  is used only when neither neighbor is placed.
- **Slow refinement.** Each proposed swap rescored every performer and every swap
  partner was tried, so the 500,000-unit budget was usually exhausted. Swaps now
  go only to nearby dots (12, widening to 48 in later sweeps) and to performers
  already in conflict, with a grid broad phase and sparse pair scores. A swap may
  not trade a close pass for a large stride. Sorting the selection by roster order
  also looked up performers linearly inside the comparator; it now ranks once.

Measurements on the Windows machine (Release, assignment only, 16-count moves):

| Case | Before | After |
|---|---|---|
| 48-dot block shifted diagonally, longest move | 8.24 m | 4.12 m (everyone shifts once) |
| 120 scattered → block | 0.47 s | 0.003 s |
| 350 scattered → circle | 0.16 s | 0.015 s |
| 350 scattered → block, both moves placed | 0.54 s, 1,326 close passes | 0.15 s, 900 |
| 100 through 150 stationary performers → arc | 0.49 s, 7 close passes | 0.07 s, 5 |

In Debug, the same 120 → block case fell from 4.03 s to 0.020 s and 350 → circle
from 1.25 s to 0.19 s. Cases that end with many unavoidable conflicts still run
to the work budget: 0.5–1.1 s in Debug (previously 3.4–4.5 s). These figures come
from a scratch benchmark that was not committed. They cover assignment only, not
end-to-end editor latency.

Validation: all portable suites passed (DrillTiming 20, DrillCore 64,
DrillDocument 28, DrillBridge 2). New regressions cover retrying a shape on a set
whose positions were reversed by an earlier attempt, the one-dot shift that
previously tied, and a far-off performer that must not stall the broad phase.
Tests that relied on the current position overriding the previous set were updated
to the new rule. The Mac app was not built or run; its arrangement
calls these same core functions.

## 2026-10-19: Keep collision-aware arrangement responsive

The previous collision optimizer executed on the Mac main actor and repeated
current-pair measurements for every proposed swap. Four sweeps alone did not
bound its cubic work or its per-arc sampling, so dense drill could block the UI.
The app was not running when investigated; this cause was traced in the code.

- Cache the current pair-risk matrix and per-performer totals, refreshing only
  changed rows after an accepted swap. Cache unselected-performer scores too.
- Limit collision refinement to 500,000 work units, charging broad-phase checks
  and reserving arc sampling/refinement work before each narrow-phase call.
  Stop on cancellation or budget exhaustion. Discard incompletely evaluated
  candidates and return the last fully scored assignment; an incomplete baseline
  leaves the proximity assignment intact. Normal close-pass warnings remain.
- Build drawn forms, quick shapes and Place All from an immutable show snapshot
  on a detached task. Show “Arranging performers…” and Cancel. Commit the result
  as one normal undo step on the main actor only if the document revision, set,
  selection and editability still match. Cancellation, edits, selection changes
  and set navigation discard obsolete results.

Validation: all portable suites passed (DrillTiming 20, DrillCore 61,
DrillDocument 28, DrillBridge 2). The Mac suite passed 25 tests with one opt-in
benchmark skipped; the three arrangement tests passed again after adding explicit
worker cancellation checks. Tests deliberately block background calculation to
verify main-actor responsiveness, one undo step, Cancel, obsolete-result rejection
and failure recovery. Nine collision regressions also passed in Release. The
350-performer assignment measured 0.361 s Release (previously 0.492 s) and 2.77 s
Debug (previously 4.1–4.5 s). An 80-performer curved case with an intentionally
small 5,000-unit budget returned its intact baseline in 0.36 ms Release / 2.0 ms
Debug. These measurements cover assignment, not end-to-end editor latency.
No manual UI session or user-document reproduction was run.


## 2026-10-19: Consider timed collisions during shape assignment

Shape creation now refines the proximity matching with up to four deterministic
pair-swap sweeps. The objective prioritizes fewer close-pass warnings, then less
clearance deficit, then shorter travel. It checks both adjacent moves, including
unselected moving and stationary performers, using the show's `minClearance`.
Candidate routes receive the same endpoint adjustment and canonicalization as
committed paths. The shared analyzer supplies exact straight/hold measurements
and sampled/refined arc measurements, so crossing at different counts is allowed.
No performer outside the selection is reassigned, and path timing and control
points remain authored. A zero clearance disables this refinement.

This is bounded local optimization, not a global or collision-free guarantee.
Fixed endpoint spacing cannot be repaired by assignment; remaining mid-move
close passes still use the normal analysis warnings. Initial presets with no adjacent move keep proximity behavior;
existing form-handle and explicit reverse-order edits retain their assignments.

Validation: all portable suites passed (DrillTiming 20, DrillCore 59,
DrillDocument 28, DrillBridge 2). The unsigned Debug Mac suite passed 22 tests
with one opt-in benchmark skipped. Seven new collision regressions cover
incoming/outgoing moves, an unselected stationary performer, staggered holds,
an unselected arc whose chord misses the collision, disabled clearance,
undo/redo and a 350-performer reversed formation. The large formation has no
remaining close-pass warnings after assignment. All seven collision regressions
also passed in Release; the 350-performer assignment command took 0.492 seconds
(about 4.1–4.5 seconds in Debug). No manual UI session was run.


## 2026-10-19: Assign shape dots by proximity

New drawn lines/arcs and quick lines, arcs, blocks and circles now assign members
by minimum total straight-line travel in meters using a deterministic Hungarian
matching. Section and roster order no longer determine destinations for placed
performers. An unresolved arrival uses the previous set's position when available;
performers without either position fill remaining dots in stable roster order.
Place Unplaced also matches across its section blocks when prior positions exist.
Existing form handle edits and explicit Reverse Order retain their assignments.
The Mac editor and C bridge use the same core assignment, and undo/redo preserves
the resulting membership and placements.

Validation: all portable suites passed (DrillTiming 20, DrillCore 50,
DrillDocument 28, DrillBridge 2); the final DrillCore run passed 52 tests including
six proximity regressions. The unsigned Debug macOS app test suite passed via
`xcodebuild ... test`. Tests cover all four quick shapes with reversed section
order, drawn line/arc membership, undo/redo, previous-set fallback, mixed placed
and unplaced members, deterministic ties, and a case where greedy nearest-dot
selection produces unnecessary travel. No manual UI session was run.


## 2026-10-19: Per-performer paths (P0 and P1 of `FIELDWORK_PATHS.md`)

Environment: Windows 11 Home (10.0.26200), Swift 6.4 (`swift-6.4-RELEASE`), .NET SDK. **No Mac was available**, so the macOS part was written but not compiled or run.

### Completed behavior

- **Model** (`DrillCore/Path.swift`): `PathSegment` (`hold`, `line`, `arc`) with exact `Rational` counts, `PerformerPath` on `Transition.paths`, arc geometry with tight bounds, split, scale, end moves and canonical form. `Transition` still decodes without `paths`, so older journals and fixtures replay. `transition.model` stays `straight`.
- **Evaluator:** follows a performer's path when there is one; `isMoving` is false during a hold; `z` and facing interpolate as before. `makeSplitMove`, playback and the bridge scenes use the same evaluator.
- **Validation:** the path invariants (placed ends, counts that add up exactly, finite points, arc sweep and chord, end on the arrival).
- **Commands:** new `setPaths`. Placement edits move the last leg's end (arcs keep their sweep), changing move counts scales segments exactly, splitting a move cuts each path at the count, deleting a set joins the two routes so its positions become waypoints, unresolved or inactive ends and removed performers drop paths, and new sets start straight. Builders: hold phases (start late, arrive early), insert, move and delete waypoints, curve a leg by sagitta with snap, even pace, straighten, per-segment info.
- **Analysis:** stride uses the fastest segment and reports its count range; close passes split at both performers' joints, are exact on straight pieces and sampled (8 per count, then refined) on arcs, and are marked as sampled; arc bulges outside the field are flagged.
- **Document:** schema 5 `path_segment`, migration 4 → 5, canonical deterministic rows, a reader that rejects unknown kinds, gaps, bad NULLs and non-integer durations, and `drill.paths.v1` in both capability lists when any path exists.
- **fwtool:** `info` reports path counts; `paths-fixture` writes the synthetic `spec/fixtures/paths.fieldwork` (golden output in `spec/fixtures/paths-evaluation.json`).
- **macOS (not compiled):** paths drawn for the selection or everyone (View › Show All Paths) with count ticks, hold markers and dashed warning paths; drag the path to add a waypoint, drag or double-click a waypoint ring, drag a leg's diamond to curve it; a path inspector with hold phases, Even Out Pace, Straighten and per-segment counts, length and `n to 5`.

### Commands actually run

| Command | Result |
|---|---|
| `scripts/test-portable.ps1` | DrillTiming 20, DrillCore 46 (18 new path tests), DrillDocument 28 (6 new), DrillBridge 2; release `FieldworkCore.dll`; C# interop smoke test passes; exit 0 |
| `fwtool paths-fixture spec/fixtures/paths.fieldwork` then `fwtool info` | 6 paths with 10 segments in 2 of 2 moves |
| `fwtool profile 350 150` (release, no paths) | Evaluate frame 35.2 µs, full analysis 58–60 ms, 50-dot drag commit 3.02 ms, round trip identical |

### Not done

- **The Mac UI code has not been compiled.** Expect compile fixes on the first Mac build.
- P2 generators (follow-the-leader, block rotation) and a `cubic` segment kind.
- "Keep holds fixed" when stretching a move; it scales every segment today.
- The converter acceptance run on a real drill belongs to the converter's owner and was not run here.

## 2026-10-19: Start move readouts at count one

Move readouts now use one-based marching counts rather than elapsed counts from
zero. The displayed count is capped at the move duration, so a one-count move
shows “1 count” throughout, including with Whole Counts Only enabled. Timing and
performer interpolation are unchanged. Verified with `git diff --check`; no builds
or computer control run.

## 2026-10-19: Show counts within the current move

Canvas, transport and status readouts now show elapsed counts from the previous
set and the source/destination labels (for example, “7 counts · Set 22 → 23”).
At an arrival, before the preset and after the final set, they show the set label.
The whole-count preference applies consistently across these readouts. Cached
set pulses supply the offset without evaluating performers or rebuilding timing.
Read all project Markdown documentation. Verified the diff with `git diff --check`;
no builds, app tests or computer control run, per the requested lightweight workflow.

## 2026-10-19: Keep front labels tight to performer dots

Front labels now use cached glyph images cropped to their visible ink, removing
the invisible font line padding that made the gap appear larger on small dots.
The visible text edge stays one screen point from the dot edge at every zoom.
Original offset placement retains its previous image and position. Cropping runs
only when populating the label cache, avoiding additional per-frame work.
The Mac suite passes: 19 tests, one opt-in benchmark skipped, zero failures.


## 2026-10-19: Center performer labels toward the front sideline

Labels now default to horizontal centering in front of each dot (toward the
audience, below the dot in Fieldwork). View → Performer Label Position → Offset
(Original) restores the previous diagonal placement. This per-user choice persists
without modifying the show; fixed label sizing and bitmap caching are unchanged.
Regression checks cover front-side centering, rendering after switching both ways,
and persistence of the original placement. The Mac suite passes: 18 tests, one
opt-in benchmark skipped, zero failures.

## 2026-10-19: Keep zoomed field content inside the canvas

Enabled native view clipping, saved and clipped the Core Graphics drawing context
at the canvas bounds, and clipped the SwiftUI canvas host. Zoomed dots, labels,
notes and gesture previews can no longer draw over neighboring UI. A bitmap
regression renders an edge-crossing performer into a larger surface and verifies
that outside pixels stay untouched and the caller's clip is restored. The Mac
suite passes: 17 tests, one opt-in benchmark skipped, zero failures.

## 2026-10-19: Field-focused workspace and performer labels

- New windows start with a 190 pt sets panel, 260 pt inspector and 180 pt timeline;
  the field receives the remaining space. Dividers remain draggable and expose
  accessibility adjustment actions. Narrow windows retain at least 420 pt for the
  field and 360 pt of field-row height.
- Warnings use a disclosure control, start collapsed, and remember their expanded
  state per user. The status bar keeps the warning count visible.
- The tempo-fit choices use the full width below their own heading, rather than
  squeezing the heading and radio choices into adjacent columns.
- Field fitting follows the initial layout and later pane/window resizing until
  the user pans or zooms; Fit Field restores that behavior. This prevents a tiny
  first-open field without resetting a manually chosen view.
- Toolbar Labels and View → Always Show Performer Labels toggle a saved per-user
  preference. Labels remain 8 pt at every zoom with a subtle contrast outline.
  Their rendered bitmaps are cached so playback avoids repeated text shaping.
- All 16 Mac tests pass, including initial pane allocation, narrow-window limits,
  initial field fit, manual zoom preservation, label persistence/rendering and the
  playback regressions. The real file with audio and labels on reached 179 updates
  in three seconds (16.67 ms median / 18.18 ms p95 intervals). The 350 × 150 Paper
  benchmark with labels on reached 179 updates in three seconds (16.68 ms median,
  17.64 ms p95 live intervals).

## 2026-10-19: Native playback performance

Read all project design, architecture, research and format documents. Profiled the
running Mac editor and the supplied `drill1.fieldwork` (261 performers, 215 sets).
The main costs were editor-wide SwiftUI invalidation, timing-map recompilation
inside set rows, per-frame warning scans and timeline lane redraws.

- Isolated display updates from document state, retained native audio as the clock,
  and switched visible playback to a view-associated display link.
- Reused compiled timing maps, removed redundant frame lookups and warning scans,
  cached field backgrounds, and composited the timeline playhead separately.
- Reduced numeric readout layout to 10 Hz; pause refreshes immediately. Waveform
  peak construction now runs off the main actor with obsolete-load protection.
- The controlled no-audio Debug UI refresh benchmark improved from 70.10 ms median
  to 18.62 ms, including its deliberate 16.7 ms run-loop wait. The 350 × 150 fixture
  reached 180 display updates in three seconds; the real document with audio and
  Paper reached 178, with 16.72 ms median / 18.36 ms p95 update intervals.
- All portable suites pass: DrillTiming 20, DrillCore 28, DrillDocument 22,
  DrillBridge 2. The Mac suite passes 12 tests with the opt-in real-document profile.
- Verified an unsigned Release build and manually opened/played the supplied file
  with embedded audio. The source document was not edited or saved.

See [PERFORMANCE.md](PERFORMANCE.md) for methodology, reproduction commands,
measurement limits and remaining platform/long-duration verification.

## 2026-10-17: First verified macOS build

Environment: macOS 26.6.1 (25G76), arm64, Xcode 26.6 (17F113), Apple Swift 6.3.3. This is the verified Mac build baseline; older deployment targets and Intel remain unverified.

- Added the required `override` to the window controller's Select All responder action.
- Isolated the AppKit application delegate to the main actor so its Getting Started action can call the editor controller synchronously.
- Gave the app test target its own product name and bundle identifier in the authoritative XcodeGen spec. Shared xcconfig settings previously named both modules `Fieldwork`, producing duplicate module outputs when testing.
- Regenerated the project with the pinned XcodeGen 2.42.0 using `./scripts/bootstrap-macos.sh`.
- The requested unsigned Debug `xcodebuild ... build` command passes.
- `xcodebuild -project apps/macos/Fieldwork.xcodeproj -scheme Fieldwork -configuration Debug CODE_SIGNING_ALLOWED=NO test` passes: 3 app tests, 0 failures.
- `./scripts/test-portable.sh` passes on this Mac: DrillTiming 17, DrillCore 20, DrillDocument 16 and DrillBridge 2 tests, all with 0 failures.

The interactive acceptance flow, native audio playback/latency, MP3 decoding, accessibility, coach marks and canvas profiling remain unverified. The earlier entry below records the original Windows-only implementation status.

## 2026-10-17: M0 foundations and the portable half of M1

Environment: Windows 11 Home (10.0.26200), Intel Core i5-10400 @ 2.90 GHz, 23.7 GB RAM, Swift 6.4 (`swift-6.4-RELEASE`), .NET SDK 10.0.401. **No Mac or Xcode was available.** No `xcodebuild`, macOS playback, notarization or Mac UI test was run, and none is claimed.

### Completed behavior

- **Timing core** (`DrillTiming`):
  - Measures with notation denominator, tempo unit, pulse unit and grouping; pickups; hold events with fixed elapsed time and no count advance.
  - Exact `Rational` cursors over stable event IDs.
  - Tempo is compiled into baseline event durations, including linear ramps integrated exactly.
  - Sample-frame anchors. One anchor sets the offset; consecutive anchors fit elastic durations by a common scale, and holds stay fixed.
  - Piecewise-linear forward map with binary-search inverse; pre-roll gives negative times.
  - Conflicts (duplicate pin, non-monotonic pins, implied tempo out of range, edits inside pinned intervals in Preserve Notated Tempo mode) return options and change nothing.
  - Locale-independent time parsing and formatting.
- **Drill core** (`DrillCore`):
  - Show model in meters with stable IDs; field presets and a checkpoint-based coordinate describer ("S1: 4.00 outside 35", "8.00 behind front hash").
  - Roster by section; performers are explicitly unresolved until placed.
  - Preset and arrival sets placed by count, with incoming transitions.
  - Retained line/arc forms with equal arc-length distribution and assignment order. Moving every member translates the form; moving some members detaches them.
  - Semantic, Codable commands. Each commits atomically after validating the whole show; batches are one undo unit.
  - Dirty tracking that returns to clean after undo back to the saved state; journal replay.
  - Straight-path evaluator driven by audio time → cursor → count → progress.
  - Analysis: stride per count (reported as N-to-5), zero-count jumps, analytic close passes with a grid broad phase, field bounds, missing positions.
  - Onboarding tour state machine (`FieldworkTour`); original sample show; 350-performer fixture generator.
- **Documents** (`DrillDocument`):
  - `.fieldwork` ZIP (original reader and writer; stored members, CRC-32, SHA-256 manifest, path/size/encryption/compression checks).
  - `show.sqlite` schema 1 through a vendored SQLite 3.46.1, built from memory with `sqlite3_serialize`/`deserialize`.
  - Migration framework that works on a copy; newer format or schema is refused untouched; unknown optional extensions are preserved; unknown required ones open read-only.
  - File save verifies the encoded bytes, writes and flushes a temporary file, and replaces atomically (`ReplaceFileW` on Windows, `link` + `rename` on POSIX), keeping `<name>.previous`.
  - Recovery journal (base snapshot + assets + JSONL commands; a torn final line is ignored).
- **Media and export**: original WAV decoder (8/16/24/32-bit integer, 32/64-bit float, extensible); min/max peak pyramid; original PDF writer and coordinate sheets plus set charts. I rendered the acceptance PDF to PNG with PyMuPDF in a scratch directory and checked it by eye.
- **Windows bridge**:
  - `FieldworkCore.dll` exports nine plain C symbols (checked with `llvm-objdump -p`): opaque handles, JSON in and out, one core-owned deallocator, status codes, per-session lock.
  - The C# P/Invoke smoke test passes.
- **Tools**: `fwtool demo | acceptance | profile | pdf | info | evaluate`.
- **macOS app source** (not compiled): XcodeGen `project.yml`, xcconfigs without a team, UTType/document declaration, NSDocument subclass, AppKit canvas, timeline, AVFoundation transport and decoder, SwiftUI shell, inspector, navigator, PDFKit preview, welcome and New Show flow, coach-mark overlay, recovery prompt, programmatic menus, and three app tests.

### Commands actually run (all on the Windows machine above)

| Command | Result |
|---|---|
| `swift test` in `packages/DrillTiming` | 17 tests, 0 failures |
| `swift test` in `packages/DrillCore` | 20 tests, 0 failures |
| `swift test` in `packages/DrillDocument` | 16 tests, 0 failures, including the 32-performer acceptance test and the golden fixture |
| `swift test` in `packages/DrillBridge` | 2 tests, 0 failures |
| `scripts/test-portable.ps1` | All of the above, then release `FieldworkCore.dll`, then `dotnet run` of BridgeSmoke: **21/21 interop checks PASS**, exit 0 |
| `llvm-objdump -p FieldworkCore.dll` | Exports `fw_abi_version`, `fw_buffer_free`, `fw_dispatch_command`, `fw_encode_document`, `fw_evaluate_scene`, `fw_get_snapshot`, `fw_session_create`, `fw_session_destroy`, `fw_session_open`. Imports: swiftCore, Foundation, FoundationEssentials, VCRUNTIME140 and the UCRT. |
| `fwtool acceptance out/acceptance` | 32 performers; line + arc; 16-count set; undo/redo; WAV import; pins m1 b1 = 00:02.000 and m5 b1 = 00:10.050 (scale 1.00625); evaluation across the set boundary; save and reopen gave an identical model; 34-page PDF |
| `fwtool demo examples/first-light.fieldwork` | 18 performers, 4 sets, 32 s click track at 11,025 Hz aligned at m1 b1 = 00:01.500 (891 KB) |
| `fwtool profile 350 150` (release build) | See the profile below |

Acceptance run output (abridged):

```
5. Imported audio; pinned m1 b1 = 00:02.000 and m5 b1 = 00:10.050 (scale 1.00625, mean 119.254 BPM)
   t=00:08.050 count 12.02 set index 0 T1 y=3.436 m
   t=00:09.550 count 15.01 set index 0 T1 y=4.288 m
   t=00:10.050 count 16.00 set index 1 T1 y=4.572 m
6. Saved and reopened Acceptance.fieldwork: identical model, set 2 arrival 00:10.050
```

### Profile: 350 performers × 150 sets (release build, the Windows machine above)

These are measurements of the portable core only, not of a Mac UI, and they are not comparable to the 60 Hz Apple-silicon target.

| Operation | Time |
|---|---|
| Build fixture | 14.7 ms |
| Evaluator setup | 0.8 ms |
| Evaluate one frame (350 positions) | 37.3 µs average over 2000 frames |
| Audio time → count lookup | 0.12 µs average |
| Full analysis (stride, bounds, close passes, 149 moves) | 61.2 ms |
| Encode document (11 MB) | 596.6 ms |
| Decode document | 394.0 ms (identical after round trip) |
| Commit a 50-performer drag (validate + undo snapshot) | 3.20 ms average |

### Known limitations and honest gaps

- **The Mac app has never been compiled or run.** Expect compile fixes on the first Mac build. The AVFoundation playback clock, MP3 decoding, latency handling, Liquid Glass rendering, VoiceOver behavior and coach-mark anchoring are all unverified.
- Coach marks anchored to toolbar items (the form tools and Export) probably fall back to the instruction card, because toolbar items sit outside the SwiftUI preference tree. This needs checking on a Mac.
- On macOS, document commands run on the main actor instead of a dedicated actor (the architecture asks for an actor). The commands measured above take milliseconds; revisit this if profiling on a Mac shows hitches.
- The working database is materialized at save time from the in-memory model. A live SQLite working copy is not used; the recovery journal covers crashes instead.
- Meter and pulse can only be reconfigured before sets or pins exist. Later structural timing edits need the M2 impact-preview flow.
- The bridge returns JSON scenes. The typed per-frame buffer is deferred until WinUI profiling. The clean-machine deployment of Swift runtime DLLs is untested.
- MP3 is decoded only through AVFoundation, which is untested. The core can detect MP3 but not decode it.
- The CI workflow has not been observed running on GitHub.

### Next explicit milestone

1. **Finish M1 on a Mac:**
   - Run `scripts/bootstrap-macos.sh`, fix compile errors and pin the Xcode version.
   - Run the app tests and the UI acceptance flow (create a 32-performer show, line and arc, 16-count set, undo/redo, import WAV and MP3, two anchors, play across a set boundary, save, quit, reopen, export PDF).
   - Measure playback latency and profile the canvas with 350 performers.
2. **M2:**
   - Composite Bézier and other forms, with exact arc-length spacing.
   - Pinned, custom and proximity assignment with previews.
   - Custom paths and midsets.
   - Meter changes and holds after sets exist, structural count edits with impact previews.
   - Printable charts and dot books; roster and coordinate CSV.
   - `.dots` import against a pinned OpenMarch release with real fixtures and a loss report.

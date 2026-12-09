# Mac and Windows feature parity

The checklist for the Windows frontend ([WINDOWS_PLAN.md](WINDOWS_PLAN.md)) and for every later
feature. Functional parity is mandatory; application chrome may differ, the field may not.

**Status:** ✅ done and passing its criteria · 🟡 partial (see note) · ⬜ not started · — not
applicable. **Layer** is where the behavior lives once `FieldworkEditor` exists: **Core** (Swift
core packages), **Editor** (`FieldworkEditor`, shared by both frontends), **UI** (each frontend
presents it). A row with Core or Editor behavior is implemented once; the Windows work is only
presentation.

A 🟡 in the Windows column of a W4 or W5 row means built and checked by tests and offscreen
screenshots, waiting for the hands-on pass in the running app (and, for W5, the cross-platform
gate). A row note after the criterion says what is still missing.

The Mac column describes the current Mac app. Windows rows move to ✅ only when the acceptance
criterion passes on Windows and is recorded in [PROGRESS.md](PROGRESS.md).

## Application and documents

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| New show, open, close | Core + UI | Create, open a `.fieldwork` from disk or the file association, close with a save prompt when dirty (Windows: created, saved, closed and reopened in the running app by `tests/desktop`; the file association and the close prompt are not yet checked there) | ✅ | 🟡 |
| Save, Save As | Core + UI | Atomic replace keeps `<name>.fieldwork.previous`; a failed save leaves the original untouched and explains why (Windows: Save As through the dialog in the running app; the `.previous` copy and a failed save are not yet checked there) | ✅ | 🟡 |
| Revert to Saved | Core + UI | Discards unsaved edits after confirmation; undo history resets | ✅ | ✅ |
| Open Recent and Clear Menu | UI | Recent list survives restart; clearing empties it (Windows: listed after opening, kept across a restart and emptied by Clear Menu, in the running app by `tests/desktop`) | ✅ | ✅ |
| Dirty state | Core + UI | Title shows the unsaved marker; undoing back to the saved revision clears it | ✅ | ✅ |
| Single writer | UI | Opening a file that is already open brings its window forward; there is never a second writer for one file (Windows: one Fieldwork per user session and settings profile; a later launch, such as Explorer's Open, hands its shows to it and exits, checked by `single_instance` in ctest) | ✅ | ✅ |
| Crash recovery | Core + UI | After a forced kill, relaunch offers Recover, Discard or Decide Later; Recover replays only complete journal entries | ✅ | ✅ |
| Read-only documents | Core + Editor | Newer formats or unknown required capabilities open read-only with the reason; edits are refused with a status message (Windows: a show requiring an unknown capability opens with the reason, Save unavailable and nudges refused, in the running app by `tests/desktop`) | ✅ | ✅ |
| Open progress for large shows | UI | A progress window appears before building the editor of a large show (Windows: the progress window appears when opening takes over 250 ms; not yet checked with a large show) | ✅ | 🟡 |
| Same file on both systems | Core | A show saved on one platform opens on the other with identical positions, paths, timing and anchors (`CrossPlatformGoldenTests` and the evaluation fixtures give the same saved bytes, canvas and timing on the Mac and Windows CI jobs) | ✅ | ✅ |

## Welcome and onboarding

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Welcome window | UI | Create Show, Open Show, Try the Sample Show; reopens from Window › Welcome (Windows: Create Show is driven in the running app; Open Show, the sample and Window › Welcome are not yet) | ✅ | 🟡 |
| New Show flow | Editor + UI | Four steps (field, ensemble, music optional, first sets); Back, Skip for Now and Create; skipping still yields a valid editable show (Windows: all four steps through Create in the running app; Back and Skip for Now are not yet checked there) | ✅ | 🟡 |
| Sample show | Core + UI | Opens as its own untitled document; tutorial edits never touch other documents (Windows: opens as its own untitled show and stays out of Open Recent, in the running app by `tests/desktop`) | ✅ | ✅ |
| Coach marks | Editor + UI | One anchored bubble at a time; advances only on the observed action; Back, Skip, Close and Escape; falls back to a card when the target is hidden; Help › Getting Started restarts | ✅ | 🟡 |
| Tour progress per user | UI | Stored in settings per tour version, never in shows (Windows: a closed tour stays closed after a restart and after Revert, in the running app by `tests/desktop`) | ✅ | ✅ |

## Workspace and view

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Panel layout | UI | Navigator, canvas, inspector, timeline and status bar at the starting sizes (220, flexible, 260, 180, 22); minimum window 1024 × 720 keeps the field usable (Windows: the same starting sizes, fitted to the window and limited to 1024 × 720; at that size the editor screenshot keeps the whole field, every panel and the timeline) | ✅ | ✅ |
| Resizable panes | UI | Dividers drag and remember sizes per user; keyboard-accessible (Windows: Tab, the arrow keys, Home and End move the dividers and the width is remembered across a restart, in the running app by `tests/desktop`) | ✅ | ✅ |
| Hide Panels (focus mode) | UI | Hides panels, toolbar and status bar; floating playback bar with scrubbable progress fades while the pointer rests during playback | ✅ | 🟡 |
| Full screen | UI | Mac: Enter Full Screen; Windows: F11 (Windows: F11 fills the monitor and restores the window, View offers Exit Full Screen, in the running app by `tests/desktop`) | ✅ | ✅ |
| Fit Field, Fit Selection, Zoom In/Out | Editor | Same resulting viewport for the same window size and selection | ✅ | 🟡 |
| Field follows layout until the user zooms | Editor | Resizing panes refits the field until the user pans or zooms; Fit Field restores following | ✅ | 🟡 |
| Field styles | Editor + UI | Default (light and dark variants), Grass, Paper; identical geometry and colors on both platforms | ✅ | 🟡 |
| Appearance | UI | System, Light, Dark; applies to every window and persists (Windows: View › Appearance › Dark is chosen and remembered across a restart, in the running app by `tests/desktop`) | ✅ | ✅ |
| Draw Everyone as Circles | Editor | Every performer drawn as a circle in the section color | ✅ | 🟡 |
| Always Show Performer Labels | Editor | Labels at every zoom, shrinking with dots when zoomed out | ✅ | 🟡 |
| Label position | Editor | Front (centered toward the audience) or Offset (original) | ✅ | 🟡 |
| Show All Paths | Editor | Paths for everyone into the current set, not only the selection | ✅ | 🟡 |
| Canvas tool cluster | UI | Fit, fit selection, zoom out, zoom in over the canvas | ✅ | 🟡 |
| Status bar | Editor + UI | Set, count within the move, time, selection count, audio file, warning count, save state | ✅ | 🟡 |
| Status and error messages | Editor + UI | Command errors appear in the status area and are announced to screen readers | ✅ | 🟡 |

## Canvas editing

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Click and extend selection | Editor | Click selects; Shift-click adds or removes; empty-space drag box-selects | ✅ | ✅ |
| Select All, Deselect All | Editor | Menu and shortcut | ✅ | ✅ |
| Drag performers | Editor | Preview while dragging; one undoable command on release; Escape cancels the drag first | ✅ | ✅ |
| Snap and bypass | Editor | Snap to grid toggle; holding the bypass modifier (Option / Alt) disables snap for that drag | ✅ | 🟡 |
| Axis lock | Editor | None, horizontal or vertical for drags | ✅ | 🟡 |
| Nudge | Editor | Arrow keys move by one step; fine (Option / Alt) ¼ step; coarse (Shift) 4 steps | ✅ | ✅ |
| Pan and zoom | Editor + UI | Space-drag pans; Mac Control-drag, Windows middle-drag pans; wheel/pinch zooms toward the pointer | ✅ | 🟡 |
| Exact coordinates | Editor | Inspector entry moves the performer exactly; field-relative description updates | ✅ | ✅ |
| Clear position, place at center | Editor | Performer becomes unresolved, or moves to (0, 0) explicitly | ✅ | 🟡 |
| Field notes | Editor | Add Note on the current set, drag on the field, edit in the inspector, delete; hidden while playing or between sets | ✅ | 🟡 |
| Cursor feedback | Editor + UI | Same cursor intent (arrow, open/closed hand, crosshair, move) for the same hover target | ✅ | 🟡 |
| Clipping | UI | Zoomed dots, labels and previews never draw outside the canvas | ✅ | 🟡 |

## Forms and shapes

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Line, Arc, Curve, Text tools | Editor | Select performers, drag (curve: click points, Return finishes, Escape cancels, Delete removes the last point); tool returns to Select after commit | ✅ | 🟡 |
| Quick shapes | Core + Editor | Arrange Selection › Line, Arc, Block, Circle at the chosen spacing (Windows: Arrange in Circle on the whole selection is one undoable change, in the running app by `tests/desktop`) | ✅ | ✅ |
| Spell text | Core + Editor | Spell button and Text tool place the selection on single-stroke letters, one dot per performer | ✅ | 🟡 |
| Shape spacing | Editor | Spacing menu for quick shapes and Place All | ✅ | 🟡 |
| Proximity and collision-aware assignment | Core | Same assignment for the same input on both platforms (golden fixtures) (Core tests with exact assignments pass on both CI jobs) | ✅ | ✅ |
| Background arrangement | Editor + UI | “Arranging performers…” with Cancel; stale results discarded when the set, selection or document changes | ✅ | 🟡 |
| Place All Unplaced | Core + Editor | Banner and menu place unresolved performers in section blocks; undo removes them | ✅ | 🟡 |
| Form handles | Editor | Drag line/arc/curve handles to reshape; reshape grips separate from performer move targets | ✅ | 🟡 |
| Editable circles | Editor | Diameter and neighbor spacing linked in the inspector; Edit Circle restores handles | ✅ | 🟡 |
| Reverse Order, Detach | Core + Editor | Reverse keeps geometry and flips assignment; Detach keeps positions as free dots (Windows: each one undoable change, Detach leaves free dots, in the running app by `tests/desktop`) | ✅ | ✅ |

## Draw Next Set

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Start drawing | Editor | Drill › Draw Next Set or the Sets panel adds a set (16 or 8 counts) and enters drawing (Windows: Draw Next Set › 16 counts adds a set and shows the draw bar, in the running app by `tests/desktop`) | ✅ | ✅ |
| Draw bar | Editor + UI | Shape picker (line, arc, block, circle, text, curve), text field, previous-set ghost toggle, remove last, clear, section chooser, Auto Route / Route Again, Done | ✅ | 🟡 |
| Draft undo | Editor | Undo and redo apply to drawn shapes while drafting (Windows: Ctrl+Z and Ctrl+Y remove and restore a drawn line, in the running app by `tests/desktop`) | ✅ | ✅ |
| Auto Route | Core + Editor | Chosen sections fill the shapes at one common spacing; others hold; one undoable change (Windows: a drawn line places all 18 performers, in the running app by `tests/desktop`) | ✅ | ✅ |
| Exit confirmation | Editor + UI | Leaving with unrouted shapes asks Discard or Keep Drawing (Windows: Escape keeps drawing, Discard leaves, in the running app by `tests/desktop`) | ✅ | ✅ |

## Paths

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Path drawing | Editor | Selection's paths (or all) with count ticks, hold markers and dashed warning segments | ✅ | 🟡 |
| Waypoints | Editor | Drag a path to add a waypoint; drag or double-click a waypoint ring to move or delete it | ✅ | 🟡 |
| Curved legs | Editor | Drag a leg's diamond to curve it; snaps straight within a quarter step | ✅ | 🟡 |
| Path inspector | Editor + UI | Start late / arrive early holds, Even Out Pace, Straighten, per-segment counts, length and step size | ✅ | 🟡 |

## Sets and navigator

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Sets list | Editor + UI | Rows show label, rehearsal mark, arrival time, count, move counts and measures; current set highlighted; readable on the highlight | ✅ | 🟡 |
| Add set | Core + Editor | 16 or 8 counts after the current set, copying its formation; later sets shift | ✅ | ✅ |
| Delete set | Core + Editor | Deleting keeps routes valid (positions become waypoints); the preset cannot be deleted | ✅ | ✅ |
| Previous / next set | Editor | Menu and buttons; during playback steps from the set at the playhead | ✅ | 🟡 |
| Split move | Core + Editor | Split at a count from the inspector, or at the playhead between sets (Windows: the inspector splits at a chosen count and undo removes the set, in the running app by `tests/desktop`) | ✅ | ✅ |
| Rename, rehearsal mark, measure marker | Core + Editor | Inspector fields commit on Return (Windows: label and rehearsal mark commit on Enter in the running app by `tests/desktop`; the measure marker is not yet driven there) | ✅ | 🟡 |
| Move counts | Core + Editor | Changing counts scales paths exactly and shifts later sets (Windows: the set row shows the new count and undo restores it, in the running app by `tests/desktop`) | ✅ | ✅ |
| Sets/Roster switcher and search | UI | Capsule switcher; search filters the roster (Windows: the switcher and a search for b showing B1–B4, in the running app by `tests/desktop`) | ✅ | ✅ |

## Roster

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Add Section | Core + Editor + UI | Instrument picker, label letter, count, symbol; new performers are unresolved (Windows: added performers start without positions and undo removes them, in the running app by `tests/desktop`) | ✅ | ✅ |
| Section symbol and letter | Core + Editor | Change from the roster; “Use the Section Symbol for All” resets overrides (Windows: a new letter relabels M1–M4 as X1–X4 and a symbol change is undoable, in the running app by `tests/desktop`) | ✅ | ✅ |
| Performer symbol override | Core + Editor | Per-performer symbol or follow the section | ✅ | 🟡 |
| Select section | Editor | Select button selects the section; extending with Command / Ctrl adds it (Windows: Select Trumpet selects six, in the running app by `tests/desktop`) | ✅ | ✅ |
| Unplaced indicator | Editor | Performers with no position at the current set are marked | ✅ | 🟡 |

## Inspector

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Context switching | Editor | Shows set, note, performer, group, form or path inspectors for the same selection on both platforms | ✅ | 🟡 |
| Set | Editor + UI | Label, rehearsal mark, measures, arrival count, move counts, split, add note, place all | ✅ | 🟡 |
| Timing | Editor + UI | Counts and pins summary, this move's tempo, Set Tempo for This Move, meter and march-count settings, preserve Audio Pins / Notated Tempo | ✅ | 🟡 |
| Performer | Editor + UI | Label, section, exact x/y, field-relative description, symbol, clear position | ✅ | 🟡 |
| Group | Editor + UI | Count, bounds in steps, symbol, arrange buttons, Edit Circle | ✅ | 🟡 |
| Form | Editor + UI | Kind, members, spacing, Reverse Order, Detach, circle diameter/spacing | ✅ | 🟡 |
| Path | Editor + UI | See Paths | ✅ | 🟡 |
| Warnings | Editor + UI | Collapsible list (collapsed by default, remembered per user); each issue jumps to its set and selects its performers (Windows: the list opens and an issue selects its performers, in the running app by `tests/desktop`) | ✅ | ✅ |

## Timing, audio and playback

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Import / Replace Audio | Core + UI | WAV and MP3 embedded in the show; filename, duration and sample rate shown; decode failure explained | ✅ | 🟡 |
| Counts only | Editor | Continue Without Music; playback follows the tempo map | ✅ | 🟡 |
| Waveform | Core + UI | Peaks built in the background; drawn in the accent color; light background in light appearance | ✅ | 🟡 |
| Rulers and lanes | Editor + UI | Seconds ruler, measure/count ruler, set lane, anchor lane; decluttered set markers | ✅ | 🟡 |
| Scrub and seek | Editor | Click or drag in the timeline seeks; resting on an arrival makes that set editable | ✅ | 🟡 |
| Timeline zoom and scroll | Editor | Wheel scrolls; Command / Ctrl wheel or pinch zooms about the pointer; playhead stays visible | ✅ | 🟡 |
| Align Here | Core + Editor | Measure and beat fields; pins that position to the playhead's exact sample | ✅ | ✅ |
| Align Set Here | Core + Editor | Pins the last chosen set's arrival to the playhead | ✅ | 🟡 |
| Anchor editing | Core + Editor | Drag an anchor; context menu removes it; time field accepts typed times like 0:12.400 | ✅ | 🟡 |
| Tempo conflicts | Core + Editor + UI | Contradictions offer replace, release, fit or cancel; nothing changes until chosen (Windows: pinning a pinned beat elsewhere asks, Escape changes nothing and Replace moves the pin, in the running app by `tests/desktop`) | ✅ | ✅ |
| Fit report | Editor | Status shows scale and mean tempo after fitting | ✅ | 🟡 |
| Play, pause, go to start | Editor + platform audio | Audio is the clock; Space toggles in the timeline; display timers never advance time | ✅ | 🟡 |
| Playback rate | Platform audio | 0.5×, 0.75× and 1× without pitch change; pins and timing unchanged | ✅ | 🟡 |
| Whole Counts Only | Editor | Pausing lands on a whole count; readouts show whole counts | ✅ | 🟡 |
| Count readouts | Editor | “7 counts · Set 22 → 23” style readouts, one-based, capped at the move length | ✅ | 🟡 |
| Output latency calibration | Platform audio | Per-user offset applied to the clock, not to the show (Windows: the offset is read from settings; there is no calibration UI on either platform yet) | ✅ | 🟡 |
| Smooth playback | UI | 350 × 150 fixture and a `drill1`-class show at 60 Hz with labels; see PERFORMANCE.md (Windows: the 350 × 150 fixture holds 60 Hz in three styles, with labels; no `drill1`-class show is checked in to measure) | ✅ | 🟡 |

## Project settings, analysis, import and export

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Project Settings | Core + Editor + UI | Counting mode, field preset cards, custom length and width with the resulting step size; Apply is one undoable change (Windows: Apply is one undoable change and Escape changes nothing, in the running app by `tests/desktop`) | ✅ | ✅ |
| Warnings analysis | Core | Stride, zero-count jumps, close passes, field bounds and missing positions; identical lists on both platforms for the same file (Core tests with exact warning lists pass on both CI jobs) | ✅ | ✅ |
| Coordinate PDF export | Core + UI | Export sheet with preview, rounding, set charts, private names toggle; writes the PDF | ✅ | 🟡 |
| `.3du` import | Core + UI | Import dialog (location, approximations, page map, mirroring, steps per unit, optional MusicXML count track and recording) runs the bundled converter with progress and Cancel (Windows: opened from Explorer's Open, destination chosen, converted and opened with its report in the running app by `tests/desktop`; the progress and Cancel are not yet driven there) | ✅ | 🟡 |
| Import report | Editor + UI | Plain-language notes; realignment of the guessed audio offset with Try Again | ✅ | 🟡 |

## Accessibility

| Feature | Layer | Acceptance criterion | Mac | Win |
|---|---|---|---|---|
| Screen reader | UI | VoiceOver / Narrator read toolbar, panels, dialogs and canvas performers (name, position, selection) (Windows: canvas performers are children of the canvas element; a spoken Narrator pass is manual) | ✅ | 🟡 |
| Keyboard only | UI | Every command reachable from menus or shortcuts; visible focus; dialogs have default and cancel keys (Windows: Tab reaches the toolbar, sidebar switcher, set list, field, inspector and timeline with named stops; the set list follows the arrow keys; Ctrl+A, nudges and Space work from the keyboard. Enter and Escape choose a dialog's default and cancel buttons; steppers and pane dividers take Tab and the arrow keys, which they keep from the window's set shortcuts while focused. The tool picker and the roster rows are reached only through shortcuts and menus) | ✅ | 🟡 |
| Announcements | Editor + UI | Errors and important status changes are announced | ✅ | 🟡 |
| Reduced motion and transparency | UI | Animations and translucency drop out when the system asks (Windows draws no translucent materials, so only animations change) | ✅ | 🟡 |
| High contrast | UI | Windows contrast themes switch to a high-contrast token set (Windows: panels, controls and dialogs; the field canvas keeps its own palette) | — | 🟡 |
| Warnings not color-only | Core + UI | Icon, text and dashed pattern accompany color | ✅ | 🟡 |

## Keyboard shortcuts

Command maps to Ctrl and Option to Alt. Windows-only additions are marked; anything added to the
canvas for both platforms goes into `CanvasInteraction`.

| Command | Mac | Windows |
|---|---|---|
| New Show… | ⌘N | Ctrl+N |
| Open… | ⌘O | Ctrl+O |
| Close | ⌘W | Ctrl+W (also Ctrl+F4) |
| Save | ⌘S | Ctrl+S |
| Save As… | ⇧⌘S | Ctrl+Shift+S |
| Project Settings… | ⌥⌘, | Ctrl+Alt+, |
| Import Audio… | ⇧⌘I | Ctrl+Shift+I |
| Export Coordinates… | ⇧⌘E | Ctrl+Shift+E |
| Quit / Exit | ⌘Q | Alt+F4 |
| Undo / Redo | ⌘Z / ⇧⌘Z | Ctrl+Z / Ctrl+Shift+Z and Ctrl+Y |
| Cut, Copy, Paste | ⌘X, ⌘C, ⌘V | Ctrl+X, Ctrl+C, Ctrl+V |
| Select All / Deselect All | ⌘A / ⇧⌘A | Ctrl+A / Ctrl+Shift+A |
| Select, Line, Arc, Text, Curve tools | ⌥⌘1, 2, 3, 4, 5 | Ctrl+Alt+1, 2, 3, 4, 5 |
| Add Section… | ⇧⌘K | Ctrl+Shift+K |
| Add 16-Count Set / 8-Count Set | ⌘↩ / ⌥⌘↩ | Ctrl+Enter / Ctrl+Alt+Enter |
| Draw Next Set | ⇧⌘D | Ctrl+Shift+D |
| Delete Set | ⇧⌘⌫ | Ctrl+Shift+Backspace |
| Add Note | ⌥⌘N | Ctrl+Alt+N |
| Previous / Next Set | ⌘[ / ⌘] | Ctrl+[ / Ctrl+] |
| Snap to Grid | ⌘G | Ctrl+G |
| Fit Field / Fit Selection | ⌘0 / ⌥⌘0 | Ctrl+0 / Ctrl+Alt+0 |
| Zoom In / Out | ⌘+ / ⌘− | Ctrl+= / Ctrl+− |
| Draw Everyone as Circles | ⌥⌘O | Ctrl+Alt+O |
| Hide Panels | ⇧⌘F | Ctrl+Shift+F |
| Full screen | ⌃⌘F | F11 |
| Play / Pause | ⌥⌘P; Space in the timeline | Ctrl+Alt+P; Space in the timeline |
| Go to Start | ⌘Home | Ctrl+Home |
| Welcome | ⇧⌘1 | Ctrl+Shift+1 |
| Nudge (fine / coarse) | Arrows (⌥ / ⇧) | Arrows (Alt / Shift) |
| Cancel drag, preview or selection | Esc | Esc |
| Delete note or last drawn shape | ⌫ | Delete or Backspace |

## Planned features (both platforms)

Each is built once in the shared layers; both frontends then add only presentation.

| Feature | Milestone | Layer | Mac | Win |
|---|---|---|---|---|
| Bézier, ellipse, freehand and composite forms | M2 | Core + Editor | ⬜ | ⬜ |
| Pinned and custom assignment with previews | M2 | Core + Editor | ⬜ | ⬜ |
| Follow-the-leader and block rotation paths | M2 | Core + Editor | ⬜ | ⬜ |
| Meter changes after sets; count insert/delete with impact previews | M2 | Core + Editor + UI | ⬜ | ⬜ |
| Metronome, count-in, loops, tap alignment | M2 | Core + Editor + platform audio | ⬜ | ⬜ |
| MusicXML import | M2 | Core | ⬜ | ⬜ |
| Dot books, charts, roster and coordinate CSV | M2 | Core + UI | ⬜ | ⬜ |
| `.dots` import and export | M2–M3 | Core + UI | ⬜ | ⬜ |
| Printing | M3 | Core + UI | ⬜ | ⬜ |
| Rewrite and cast changes, traditional transitions, production sheet, annotations | M4 | Core + Editor + UI | ⬜ | ⬜ |
| 3D viewer and video export | M5 | Shared renderer (decided by prototype) | ⬜ | ⬜ |
| Single-key tool shortcuts on the canvas | W4 | Editor | ⬜ | 🟡 |

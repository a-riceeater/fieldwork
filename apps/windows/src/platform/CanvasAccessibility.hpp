#pragma once
// The field canvas for screen readers (docs/WINDOWS_PLAN.md §12): Narrator reads the canvas as a
// summary of the set ("Set 2 · m3 b1. 40 performers placed, 3 selected.") with each placed
// performer as a child: its label, section and name, its position in words and whether it is
// selected. The text is the shared editor's (CanvasState+accessibility); this only maps it onto
// QAccessibleInterface, which Qt exposes through UI Automation.

namespace fw::platform {

/// Installs the factory that gives FieldCanvasItem its interface. Call before the first window is
/// created: Qt Quick's own factory would otherwise answer for every item first.
void installCanvasAccessibility();

} // namespace fw::platform

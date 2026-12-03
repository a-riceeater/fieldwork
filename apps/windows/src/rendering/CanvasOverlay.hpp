#pragma once
// The canvas overlay (fw_canvas_overlay): paths, notes, forms and their grips, path handles, draft
// shapes and gesture previews, described by the shared CanvasInteraction in view points. Parsed on
// the GUI thread into batches the scene graph draws in order; within a batch fills come first,
// then strokes and discs, then text. A fill after a stroke or text starts a new batch, so a note
// box still covers the paths before it.

#include "Materials.hpp"

#include <QColor>
#include <QFont>
#include <QPointF>
#include <QSGGeometry>
#include <QString>

#include <cstddef>
#include <vector>

namespace fw::rendering {

/// A line from `a` to `b` as one antialiased quad for StrokeMaterial; `dash` is the dash period.
void appendStroke(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width, float dash = 0);

struct OverlayText {
    QString text;
    QPointF topLeft;
    QFont font;
    QColor color;
};

struct OverlayBatch {
    std::vector<QSGGeometry::ColoredPoint2D> fills; // premultiplied triangles
    std::vector<StrokeVertex> strokes;
    std::vector<DotVertex> discs;
    std::vector<OverlayText> texts;
    int rank = -1; // highest kind added: 0 fill, 1 stroke or disc, 2 text
};

struct OverlayPalette {
    QColor accent, ink, warning;
};

struct OverlayLayers {
    std::vector<OverlayBatch> under, over;
};

OverlayLayers parseOverlay(const std::vector<std::byte> &bytes, const OverlayPalette &palette);

} // namespace fw::rendering

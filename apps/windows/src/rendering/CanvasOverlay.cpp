#include "CanvasOverlay.hpp"

#include "fieldwork_core.h"
#include "models/EditorBridge.hpp"

#include <QFontMetricsF>

#include <cmath>
#include <cstring>
#include <numbers>

namespace fw::rendering {

void appendStroke(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width, float dash) {
    const float half = width / 2;
    const QPointF delta = b - a;
    const double len = std::hypot(delta.x(), delta.y());
    const QPointF dir = len > 0 ? delta / len : QPointF(1, 0);
    const QPointF n(-dir.y(), dir.x());
    const float grow = half + 1.0f;
    const QPointF p0 = a - dir * grow - n * grow, p1 = b + dir * grow - n * grow;
    const QPointF p2 = b + dir * grow + n * grow, p3 = a - dir * grow + n * grow;
    const Rgba8 c = Rgba8::from(color);
    auto v = [&](QPointF p) {
        return StrokeVertex{float(p.x()), float(p.y()), float(a.x()), float(a.y()), float(b.x()), float(b.y()), c, half, dash};
    };
    out.insert(out.end(), {v(p0), v(p1), v(p2), v(p0), v(p2), v(p3)});
}

namespace {

QColor resolve(uint32_t packed, const OverlayPalette &palette) {
    if (!packed) return Qt::transparent;
    const uint32_t role = packed >> 24, index = (packed >> 8) & 0xFFFF;
    QColor color;
    switch (role) {
    case FW_COLOR_ACCENT: color = palette.accent; break;
    case FW_COLOR_INK: color = palette.ink; break;
    case FW_COLOR_WARNING: color = palette.warning; break;
    case FW_COLOR_WHITE: color = Qt::white; break;
    case FW_COLOR_BLACK: color = Qt::black; break;
    case FW_COLOR_SECTION: color = models::EditorBridge::sectionColor(int(index)); break;
    case FW_COLOR_GRAY: color = QColor(0x8E8E93); break;
    default: color = palette.ink; break;
    }
    color.setAlphaF(color.alphaF() * float(packed & 0xFF) / 255.0f);
    return color;
}

QSGGeometry::ColoredPoint2D vertex(QPointF p, QColor c) {
    QSGGeometry::ColoredPoint2D v;
    const float a = c.alphaF();
    v.set(float(p.x()), float(p.y()), uchar(c.red() * a), uchar(c.green() * a), uchar(c.blue() * a), uchar(a * 255 + 0.5f));
    return v;
}

/// Picks the batch an item of `rank` joins: the current one unless it would draw under what is there.
OverlayBatch &batchFor(std::vector<OverlayBatch> &batches, int rank) {
    if (batches.empty() || rank < batches.back().rank) batches.emplace_back();
    auto &batch = batches.back();
    batch.rank = std::max(batch.rank, rank);
    return batch;
}

QFont overlayFont(float size, uint16_t style) {
    QFont font(QStringLiteral("Inter"));
    font.setPixelSize(std::max(1, int(std::lround(size))));
    if (style == FW_TEXT_ITALIC) font.setItalic(true);
    if (style == FW_TEXT_CAPTION) font.setWeight(QFont::DemiBold);
    if (style == FW_TEXT_MONO) font.setFeature(QFont::Tag("tnum"), 1);
    return font;
}

} // namespace

OverlayLayers parseOverlay(const std::vector<std::byte> &bytes, const OverlayPalette &palette) {
    OverlayLayers layers;
    if (bytes.size() < sizeof(fw_overlay_header)) return layers;
    fw_overlay_header header;
    std::memcpy(&header, bytes.data(), sizeof header);
    if (header.magic != FW_OVERLAY_MAGIC || header.size > bytes.size()) return layers;
    size_t offset = sizeof header;
    const uint32_t total = header.under_count + header.over_count;
    for (uint32_t i = 0; i < total; ++i) {
        if (offset + sizeof(fw_overlay_item) > header.size) break;
        fw_overlay_item item;
        std::memcpy(&item, bytes.data() + offset, sizeof item);
        offset += sizeof item;
        auto &batches = i < header.under_count ? layers.under : layers.over;
        const QColor stroke = resolve(item.stroke, palette), fill = resolve(item.fill, palette);
        const float dash = item.dash_on + item.dash_off;
        switch (item.kind) {
        case FW_OVERLAY_POLYLINE: {
            const size_t count = item.count;
            if (offset + count * 8 > header.size) return layers;
            std::vector<QPointF> points(count);
            for (size_t k = 0; k < count; ++k) {
                float xy[2];
                std::memcpy(xy, bytes.data() + offset + k * 8, sizeof xy);
                points[k] = {xy[0], xy[1]};
            }
            offset += count * 8;
            const bool closed = item.flags & 0x100;
            if (item.fill && count >= 3) {
                auto &batch = batchFor(batches, 0);
                for (size_t k = 1; k + 1 < count; ++k)
                    batch.fills.insert(batch.fills.end(), {vertex(points[0], fill), vertex(points[k], fill), vertex(points[k + 1], fill)});
            }
            if (item.stroke && count >= 2) {
                auto &batch = batchFor(batches, 1);
                for (size_t k = 0; k + 1 < count; ++k) appendStroke(batch.strokes, points[k], points[k + 1], stroke, item.width, dash);
                if (closed) appendStroke(batch.strokes, points.back(), points.front(), stroke, item.width, dash);
            }
            break;
        }
        case FW_OVERLAY_CIRCLE: {
            const QPointF c(item.x, item.y);
            if (item.fill) {
                DotVertex v{};
                v.color = Rgba8::from(fill);
                v.radius = item.w;
                const float extent = item.w + 1.5f;
                const float xs[6] = {-1, 1, 1, -1, 1, -1}, ys[6] = {-1, -1, 1, -1, 1, 1};
                auto &batch = batchFor(batches, 1);
                for (int k = 0; k < 6; ++k) {
                    v.lx = xs[k] * extent;
                    v.ly = ys[k] * extent;
                    v.x = float(c.x()) + v.lx;
                    v.y = float(c.y()) + v.ly;
                    batch.discs.push_back(v);
                }
            }
            if (item.stroke) {
                auto &batch = batchFor(batches, 1);
                const int segments = std::clamp(int(item.w * 2), 12, 48);
                for (int k = 0; k < segments; ++k) {
                    const double t0 = 2 * std::numbers::pi * k / segments, t1 = 2 * std::numbers::pi * (k + 1) / segments;
                    appendStroke(batch.strokes, c + QPointF(std::cos(t0), std::sin(t0)) * item.w, c + QPointF(std::cos(t1), std::sin(t1)) * item.w,
                                 stroke, item.width);
                }
            }
            break;
        }
        case FW_OVERLAY_RECT: {
            const QRectF r(item.x, item.y, item.w, item.h);
            if (item.fill) {
                auto &batch = batchFor(batches, 0);
                batch.fills.insert(batch.fills.end(), {vertex(r.topLeft(), fill), vertex(r.topRight(), fill), vertex(r.bottomRight(), fill),
                                                       vertex(r.topLeft(), fill), vertex(r.bottomRight(), fill), vertex(r.bottomLeft(), fill)});
            }
            if (item.stroke) {
                auto &batch = batchFor(batches, 1);
                const QPointF corners[4] = {r.topLeft(), r.topRight(), r.bottomRight(), r.bottomLeft()};
                for (int k = 0; k < 4; ++k) appendStroke(batch.strokes, corners[k], corners[(k + 1) % 4], stroke, item.width);
            }
            break;
        }
        case FW_OVERLAY_TEXT: {
            const size_t count = item.count, padded = (count + 3) / 4 * 4;
            if (offset + padded > header.size) return layers;
            const QString text = QString::fromUtf8(reinterpret_cast<const char *>(bytes.data() + offset), qsizetype(count));
            offset += padded;
            const float size = item.width;
            const double lineHeight = std::ceil(size * 1.25);
            QFont font = overlayFont(size, item.flags);
            QFontMetricsF metrics(font);
            double width = metrics.horizontalAdvance(text);
            // Notes are wrapped with estimated glyph widths; condense a line that runs long.
            if (item.w > 0 && width > item.w) {
                font.setStretch(std::max(50, int(100 * item.w / width)));
                metrics = QFontMetricsF(font);
                width = metrics.horizontalAdvance(text);
            }
            const QPointF topLeft(item.x, item.y - lineHeight + (lineHeight - metrics.height()) / 2);
            if (item.flags == FW_TEXT_CAPTION) {
                // Captions sit on a dark pill so they read on any field.
                auto &pill = batchFor(batches, 0);
                const QRectF r(item.x - 5, item.y - lineHeight - 2, width + 10, lineHeight + 4);
                const QColor shade(0, 0, 0, 140);
                pill.fills.insert(pill.fills.end(), {vertex(r.topLeft(), shade), vertex(r.topRight(), shade), vertex(r.bottomRight(), shade),
                                                     vertex(r.topLeft(), shade), vertex(r.bottomRight(), shade), vertex(r.bottomLeft(), shade)});
            }
            batchFor(batches, 2).texts.push_back({text, topLeft, font, stroke});
            break;
        }
        case FW_OVERLAY_SYMBOL: {
            DotVertex v{};
            v.color = Rgba8::from(fill);
            v.symbol = float(item.flags);
            v.radius = item.w;
            const float extent = item.w + 2;
            const float xs[6] = {-1, 1, 1, -1, 1, -1}, ys[6] = {-1, -1, 1, -1, 1, 1};
            auto &batch = batchFor(batches, 1);
            for (int k = 0; k < 6; ++k) {
                v.lx = xs[k] * extent;
                v.ly = ys[k] * extent;
                v.x = item.x + v.lx;
                v.y = item.y + v.ly;
                batch.discs.push_back(v);
            }
            break;
        }
        default:
            return layers;
        }
    }
    return layers;
}

} // namespace fw::rendering

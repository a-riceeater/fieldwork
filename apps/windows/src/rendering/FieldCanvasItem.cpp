#include "FieldCanvasItem.hpp"

#include <QAccessible>
#include <QCursor>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QWheelEvent>
#include <QSGFlatColorMaterial>
#include <QSGGeometryNode>
#include <QSGOpacityNode>
#include <QSGTextureMaterial>
#include <QPainter>
#include <QSGTextNode>
#include <QTextLayout>
#include <QSGVertexColorMaterial>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace fw::rendering {

namespace {

// design/tokens.json
const QColor fieldDark(0x192A36), fieldLight(0xDCE5EB), surroundDark(0x111C24), surroundLight(0xEEF1F5);
const QColor gridDark(0x5E727C), gridLight(0x71848E), fieldInk(0x192A36);
const QColor grass(0x338545), stripe(0x3D944F), endZone(0x266B3B), tarp(0x525969);
const QColor paper(0xFBFAF7), gridMinor(0xEEE6DA), gridMajor(0xDCC3A3), paperLine(0x8E8E93), paperBorder(0x1D1D1F), paperInk(0x1D1D1F);
const QColor accent(0x5DD2D4), warningDark(0xFFC46A), warningLight(0xA95F00);
constexpr double yard = 0.9144, foot = 0.3048;

QColor withAlpha(QColor c, qreal a) {
    c.setAlphaF(c.alphaF() * a);
    return c;
}

/// A patch of turf as the Mac draws it: thin light and dark blades, mostly upright, wrapped so the
/// tile repeats without seams. Drawn once with a fixed seed.
const QImage &turfTile() {
    static const QImage tile = [] {
        constexpr int side = 256;
        QImage image(side, side, QImage::Format_ARGB32_Premultiplied);
        image.fill(Qt::transparent);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::Antialiasing);
        uint64_t seed = 0x9E3779B97F4A7C15ull;
        auto random = [&] {
            seed = seed * 6364136223846793005ull + 1442695040888963407ull;
            return double(seed >> 40) / double(1 << 24);
        };
        const double size = side;
        for (int i = 0; i < 5000; ++i) {
            const double x = random() * size, y = random() * size;
            const double length = 4 + random() * 8, lean = (random() - 0.5) * 5;
            const bool light = random() < 0.5;
            QColor color(light ? 0xB9E39A : 0x123816);
            color.setAlphaF(0.1 + random() * 0.16);
            QPen pen(color, 0.8 + random() * 0.8, Qt::SolidLine, Qt::RoundCap);
            painter.setPen(pen);
            for (double dx : {-size, 0.0, size}) {
                if (x + dx <= -12 || x + dx >= size + 12) continue;
                for (double dy : {-size, 0.0, size}) {
                    if (y + dy <= -12 || y + dy >= size + 12) continue;
                    painter.drawLine(QPointF(x + dx, y + dy), QPointF(x + dx + lean, y + dy + length));
                }
            }
        }
        return image;
    }();
    return tile;
}

/// Owns the canvas layers and the atlas and turf textures.
class CanvasNode final : public QSGNode {
public:
    QSGGeometryNode *fills = nullptr, *shade = nullptr, *fieldStrokes = nullptr, *fieldText = nullptr;
    QSGGeometryNode *dots = nullptr, *labels = nullptr;
    QSGNode *underOverlay = nullptr, *overOverlay = nullptr;
    std::array<QSGOpacityNode *, 3> turfOpacity{};
    std::array<QSGGeometryNode *, 3> turf{};
    QSGTexture *labelTexture = nullptr, *numberTexture = nullptr, *turfTexture = nullptr;
    quint64 labelGeneration = 0, numberGeneration = 0;

    ~CanvasNode() override {
        delete labelTexture;
        delete numberTexture;
        delete turfTexture;
    }
};

void addGradientRect(std::vector<QSGGeometry::ColoredPoint2D> &out, QRectF r, QColor top, QColor bottom) {
    auto v = [](qreal x, qreal y, QColor c) {
        QSGGeometry::ColoredPoint2D p;
        const qreal a = c.alphaF();
        p.set(float(x), float(y), uchar(c.red() * a), uchar(c.green() * a), uchar(c.blue() * a), uchar(a * 255 + 0.5));
        return p;
    };
    out.insert(out.end(), {v(r.left(), r.top(), top), v(r.right(), r.top(), top), v(r.right(), r.bottom(), bottom),
                           v(r.left(), r.top(), top), v(r.right(), r.bottom(), bottom), v(r.left(), r.bottom(), bottom)});
}

template <typename Material>
QSGGeometryNode *makeNode(QSGNode *parent, const QSGGeometry::AttributeSet &attributes) {
    auto *node = new QSGGeometryNode;
    auto *geometry = new QSGGeometry(attributes, 0);
    geometry->setDrawingMode(QSGGeometry::DrawTriangles);
    geometry->setVertexDataPattern(QSGGeometry::DynamicPattern);
    node->setGeometry(geometry);
    node->setFlag(QSGNode::OwnsGeometry);
    node->setMaterial(new Material);
    node->setFlag(QSGNode::OwnsMaterial);
    parent->appendChildNode(node);
    return node;
}

template <typename Vertex>
void upload(QSGGeometryNode *node, const std::vector<Vertex> &vertices) {
    QSGGeometry *geometry = node->geometry();
    if (geometry->vertexCount() != int(vertices.size())) geometry->allocate(int(vertices.size()));
    if (!vertices.empty()) std::memcpy(geometry->vertexData(), vertices.data(), vertices.size() * sizeof(Vertex));
    geometry->markVertexDataDirty();
    node->markDirty(QSGNode::DirtyGeometry);
}

void setUniforms(QSGGeometryNode *node, float dpr, QColor ink) {
    auto *material = static_cast<CanvasMaterial *>(node->material());
    if (material->dpr != dpr || material->ink != ink) {
        material->dpr = dpr;
        material->ink = ink;
        node->markDirty(QSGNode::DirtyMaterial);
    }
}

void quad(std::vector<DotVertex> &out, QPointF c, float extent, DotVertex v) {
    const float xs[6] = {-1, 1, 1, -1, 1, -1}, ys[6] = {-1, -1, 1, -1, 1, 1};
    for (int i = 0; i < 6; ++i) {
        v.lx = xs[i] * extent;
        v.ly = ys[i] * extent;
        v.x = float(c.x()) + v.lx;
        v.y = float(c.y()) + v.ly;
        out.push_back(v);
    }
}

} // namespace

FieldCanvasItem::FieldCanvasItem(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    setFlag(ItemIsFocusScope);
    setActiveFocusOnTab(true);
    setAcceptedMouseButtons(Qt::LeftButton | Qt::MiddleButton);
    setAcceptHoverEvents(true);
    setClip(true);
    statsClock_.start();
}

void FieldCanvasItem::setBridge(models::EditorBridge *bridge) {
    if (bridge_ == bridge) return;
    if (bridge_) disconnect(bridge_, nullptr, this, nullptr);
    bridge_ = bridge;
    if (bridge_) {
        connect(bridge_, &models::EditorBridge::frameChanged, this, &FieldCanvasItem::invalidateDynamic);
        connect(bridge_, &models::EditorBridge::documentChanged, this, &FieldCanvasItem::invalidateField);
        connect(bridge_, &models::EditorBridge::playingChanged, this, &FieldCanvasItem::invalidateDynamic);
        connect(bridge_, &models::EditorBridge::canvasViewChanged, this, [this] {
            invalidateField();
            emit viewChanged();
        });
        connect(bridge_, &models::EditorBridge::overlayChanged, this, &FieldCanvasItem::invalidateOverlay);
        connect(bridge_, &models::EditorBridge::cursorChanged, this, &FieldCanvasItem::updateCursor);
        if (width() > 0 && height() > 0) bridge_->canvasResize(size());
    }
    invalidateField();
    invalidateOverlay();
    emit bridgeChanged();
}

void FieldCanvasItem::setFieldStyle(int style) {
    if (style == style_) return;
    style_ = style;
    invalidateField();
    emit styleChanged();
}

void FieldCanvasItem::setDark(bool dark) {
    if (dark == dark_) return;
    dark_ = dark;
    invalidateField();
    emit styleChanged();
}

void FieldCanvasItem::setShowLabels(bool show) {
    if (show == showLabels_) return;
    showLabels_ = show;
    invalidateDynamic();
    emit styleChanged();
}

void FieldCanvasItem::invalidateField() {
    fieldDirty_ = true;
    notifyAccessibility(true);
    invalidateDynamic();
}

void FieldCanvasItem::notifyAccessibility(bool structure) {
    ++accessibilityRevision_;
    if (!QAccessible::isActive()) return;
    QAccessibleEvent described(this, QAccessible::DescriptionChanged);
    QAccessible::updateAccessibility(&described);
    if (structure) {
        QAccessibleEvent reordered(this, QAccessible::ObjectReorder);
        QAccessible::updateAccessibility(&reordered);
    }
}

void FieldCanvasItem::invalidateDynamic() {
    // Playback moves performers every frame; their positions are re-read when asked for, unannounced.
    ++accessibilityRevision_;
    dynamicDirty_ = true;
    if (inPolish_) return; // the frame being prepared picks it up
    polish();
    update();
}

void FieldCanvasItem::invalidateOverlay() {
    // The overlay changes with the selection, the set and edits: what the summary says.
    notifyAccessibility(false);
    overlayDirty_ = true;
    if (inPolish_) return;
    polish();
    update();
}

// The shared canvas owns the transform: points per meter and the field point at the view center.
double FieldCanvasItem::scale() const {
    const double s = bridge_ ? bridge_->canvasView().scale : 0;
    return s > 0 ? s : 8;
}

QPointF FieldCanvasItem::toView(double x, double y) const {
    const double s = scale();
    const double cx = bridge_ ? bridge_->canvasView().center_x : 0, cy = bridge_ ? bridge_->canvasView().center_y : 0;
    return {width() / 2 + (x - cx) * s, height() / 2 - (y - cy) * s};
}

QPointF FieldCanvasItem::toWorld(QPointF v) const {
    const double s = scale();
    const double cx = bridge_ ? bridge_->canvasView().center_x : 0, cy = bridge_ ? bridge_->canvasView().center_y : 0;
    return {cx + (v.x() - width() / 2) / s, cy - (v.y() - height() / 2) / s};
}

// A 0.25-meter radius is just under half a step, as on the Mac.
double FieldCanvasItem::dotRadius() const { return std::max(1.5, 0.25 * scale()); }

void FieldCanvasItem::command(const QString &name) {
    if (bridge_) bridge_->canvasCommand(name);
}

void FieldCanvasItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() == oldGeometry.size()) return;
    if (bridge_) bridge_->canvasResize(newGeometry.size());
    invalidateField();
    invalidateOverlay();
}

void FieldCanvasItem::itemChange(ItemChange change, const ItemChangeData &value) {
    QQuickItem::itemChange(change, value);
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange) {
        invalidateField();
        invalidateOverlay();
    }
}

void FieldCanvasItem::updateCursor() {
    if (!bridge_) return;
    switch (bridge_->canvasView().cursor) {
    case FW_CURSOR_CROSSHAIR: setCursor(Qt::CrossCursor); break;
    case FW_CURSOR_POINTING_HAND: setCursor(Qt::PointingHandCursor); break;
    case FW_CURSOR_OPEN_HAND: setCursor(Qt::OpenHandCursor); break;
    case FW_CURSOR_CLOSED_HAND: setCursor(Qt::ClosedHandCursor); break;
    default: unsetCursor(); break;
    }
}

void FieldCanvasItem::addLine(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width, float dash) const {
    appendStroke(out, a, b, color, width, dash);
}

void FieldCanvasItem::addRect(QRectF r, QColor color) {
    const auto c = color.rgba();
    auto v = [&](qreal x, qreal y) {
        QSGGeometry::ColoredPoint2D p;
        // Vertex colors are premultiplied.
        const float a = qAlpha(c) / 255.0f;
        p.set(float(x), float(y), uchar(qRed(c) * a), uchar(qGreen(c) * a), uchar(qBlue(c) * a), uchar(qAlpha(c)));
        return p;
    };
    fieldFills_.insert(fieldFills_.end(), {v(r.left(), r.top()), v(r.right(), r.top()), v(r.right(), r.bottom()),
                                           v(r.left(), r.top()), v(r.right(), r.bottom()), v(r.left(), r.bottom())});
}

void FieldCanvasItem::addText(std::vector<AtlasVertex> &out, const GlyphAtlas &atlas, const QString &text, QPointF pen, qreal scale,
                              QColor color, QColor outline, bool upsideDown) const {
    const Rgba8 c = Rgba8::from(color), o = Rgba8::from(outline);
    const size_t first = out.size();
    const QPointF start = pen;
    for (QChar ch : text) {
        const auto &g = atlas.glyph(ch);
        const QRectF q(pen.x() + g.quad.x() * scale, pen.y() + g.quad.y() * scale, g.quad.width() * scale, g.quad.height() * scale);
        auto v = [&](qreal x, qreal y, qreal u, qreal w) { return AtlasVertex{float(x), float(y), float(u), float(w), c, o}; };
        out.insert(out.end(), {v(q.left(), q.top(), g.uv.left(), g.uv.top()), v(q.right(), q.top(), g.uv.right(), g.uv.top()),
                               v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.top(), g.uv.left(), g.uv.top()),
                               v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.bottom(), g.uv.left(), g.uv.bottom())});
        pen.rx() += g.advance * scale;
    }
    if (upsideDown) {
        // Turn the run half a turn about its center, as read from the other side of the field.
        const QPointF center((start.x() + pen.x()) / 2, start.y() + (atlas.descent() - atlas.ascent()) * scale / 2);
        for (size_t i = first; i < out.size(); ++i) {
            out[i].x = float(2 * center.x() - out[i].x);
            out[i].y = float(2 * center.y() - out[i].y);
        }
    }
}

void FieldCanvasItem::buildField() {
    fieldFills_.clear();
    fieldStrokes_.clear();
    fieldText_.clear();
    fieldShade_.clear();
    for (auto &level : turf_) level.weight = 0;
    ++fieldBuilds_;
    const bool light = style_ == Standard && !dark_;
    ink_ = style_ == Paper ? paperInk : (light ? fieldInk : QColor(Qt::white));
    if (!bridge_) return;
    const auto &field = bridge_->field();
    const QRectF bounds(0, 0, width(), height());
    const QPointF tl = toView(-field.length / 2, field.width / 2), br = toView(field.length / 2, -field.width / 2);
    const QRectF fieldRect(tl, br);
    const double s = scale();

    QFont numberFont(QStringLiteral("Inter"));
    numberFont.setPixelSize(48);
    // Paper numbers are regular like a printed chart; grass numbers are bold like painted ones.
    numberFont.setWeight(style_ == Paper ? QFont::Normal : QFont::Bold);
    numberAtlas_.ensure(numberFont, 0, dpr_);

    auto checkpointLine = [&](const models::Checkpoint &cp, QColor color, float width, float dash = 0) {
        if (cp.xAxis) {
            const double x = toView(cp.position, 0).x();
            addLine(fieldStrokes_, {x, fieldRect.top()}, {x, fieldRect.bottom()}, color, width, dash);
        } else {
            const double y = toView(0, cp.position).y();
            addLine(fieldStrokes_, {fieldRect.left(), y}, {fieldRect.right(), y}, color, width, dash);
        }
    };
    auto checkpointLabels = [&](QColor color) {
        if (s <= 3) return;
        const qreal scale = 10.0 / 48.0;
        for (const auto &cp : field.checkpoints) {
            if (!cp.xAxis || cp.label.endsWith(QLatin1String("end line"))) continue;
            const double x = toView(cp.position, 0).x();
            const qreal w = numberAtlas_.width(cp.label) * scale;
            addText(fieldText_, numberAtlas_, cp.label, {x - w / 2, fieldRect.bottom() - 4 - numberAtlas_.descent() * scale}, scale, color, Qt::transparent);
        }
    };

    if (style_ == Paper) {
        addRect(bounds, paper);
        const double step = field.stepSize;
        auto grid = [&](double spacing, QColor color, float lineWidth) {
            const QPointF low = toWorld({0, height()}), high = toWorld({width(), 0});
            for (long i = long(std::floor(low.x() / spacing)); i <= long(std::ceil(high.x() / spacing)); ++i) {
                const double x = toView(i * spacing, 0).x();
                addLine(fieldStrokes_, {x, 0}, {x, height()}, color, lineWidth);
            }
            for (long i = long(std::floor(low.y() / spacing)); i <= long(std::ceil(high.y() / spacing)); ++i) {
                const double y = toView(0, i * spacing).y();
                addLine(fieldStrokes_, {0, y}, {width(), y}, color, lineWidth);
            }
        };
        if (step * s >= 4) grid(step, gridMinor, 0.5f);
        if (4 * step * s >= 4) grid(4 * step, gridMajor, 1.0f);
        for (const auto &cp : field.checkpoints) checkpointLine(cp, withAlpha(paperLine, cp.prominence == 2 ? 0.7 : 1), 1);
        const QPointF corners[4] = {fieldRect.topLeft(), fieldRect.topRight(), fieldRect.bottomRight(), fieldRect.bottomLeft()};
        for (int i = 0; i < 4; ++i) addLine(fieldStrokes_, corners[i], corners[(i + 1) % 4], paperBorder, 1.2f);
        const qreal scale = std::clamp(s * 2, 9.0, 20.0) / 48.0;
        for (const auto &cp : field.checkpoints) {
            if (!cp.xAxis || cp.label.endsWith(QLatin1String("end line"))) continue;
            const double x = toView(cp.position, 0).x();
            const qreal w = numberAtlas_.width(cp.label) * scale;
            const qreal h = (numberAtlas_.ascent() + numberAtlas_.descent()) * scale;
            // Outside both sidelines: upright at the front, upside down along the back as read from there.
            addText(fieldText_, numberAtlas_, cp.label, {x - w / 2, fieldRect.bottom() + 4 + numberAtlas_.ascent() * scale}, scale,
                    withAlpha(paperInk, 0.8), Qt::transparent);
            addText(fieldText_, numberAtlas_, cp.label, {x - w / 2, fieldRect.top() - 4 - h + numberAtlas_.ascent() * scale}, scale,
                    withAlpha(paperInk, 0.8), Qt::transparent, true);
        }
    } else if (style_ == Grass || style_ == TexturedGrass) {
        addRect(bounds, dark_ ? surroundDark : surroundLight);
        addRect(fieldRect, field.football ? grass : tarp);
        if (field.football) {
            const double goal = 50 * yard;
            for (int i = 0; i < 20; i += 2) {
                const double x0 = toView(-goal + i * 5 * yard, 0).x();
                addRect(QRectF(x0, fieldRect.top(), 5 * yard * s, fieldRect.height()), stripe);
            }
            const double left = toView(-goal, 0).x(), right = toView(goal, 0).x();
            addRect(QRectF(fieldRect.left(), fieldRect.top(), left - fieldRect.left(), fieldRect.height()), endZone);
            addRect(QRectF(right, fieldRect.top(), fieldRect.right() - right, fieldRect.height()), endZone);
        }
        if (style_ == Grass) {
            drawPickerLines(fieldRect);
            return;
        }
        drawTurf(fieldRect);
        const float line = float(std::max(1.0, 0.1016 * s));
        for (const auto &cp : field.checkpoints)
            if (cp.prominence != 2) checkpointLine(cp, withAlpha(Qt::white, cp.prominence == 0 ? 0.95 : 0.8), line);
        for (const auto &cp : field.checkpoints) {
            if (cp.prominence != 2) continue;
            const double y = toView(0, cp.position).y();
            if (field.football) {
                const double tick = std::max(3.0, 2 * foot * s) / 2;
                for (int yl = -49; yl <= 49; ++yl) {
                    if (yl % 5 == 0) continue;
                    const double x = toView(yl * yard, 0).x();
                    addLine(fieldStrokes_, {x, y - tick}, {x, y + tick}, withAlpha(Qt::white, 0.9), line);
                }
            } else {
                addLine(fieldStrokes_, {fieldRect.left(), y}, {fieldRect.right(), y}, withAlpha(Qt::white, 0.9), line, 12);
            }
        }
        const double numberSize = 2 * yard * s;
        if (field.football && numberSize >= 9) {
            const qreal scale = numberSize / 48.0;
            for (const auto &cp : field.checkpoints) {
                bool ok = false;
                const int n = cp.label.toInt(&ok);
                if (!cp.xAxis || !ok || n % 10 != 0 || n <= 0) continue;
                const qreal w = numberAtlas_.width(cp.label) * scale;
                const qreal h = (numberAtlas_.ascent() - numberAtlas_.descent()) * scale;
                for (double wy : {-field.width / 2 + 10 * yard, field.width / 2 - 10 * yard}) {
                    const QPointF c = toView(cp.position, wy);
                    addText(fieldText_, numberAtlas_, cp.label, {c.x() - w / 2, c.y() + h / 2}, scale, withAlpha(Qt::white, 0.85), Qt::transparent);
                }
            }
        } else {
            checkpointLabels(withAlpha(Qt::white, 0.85));
        }
    } else {
        addRect(bounds, dark_ ? surroundDark : surroundLight);
        addRect(fieldRect, dark_ ? fieldDark : fieldLight);
        const QColor grid = dark_ ? gridDark : gridLight;
        for (const auto &cp : field.checkpoints) {
            const qreal alpha = cp.prominence == 0 ? 0.9 : (cp.prominence == 2 ? 0.75 : 0.4);
            checkpointLine(cp, withAlpha(grid, alpha), cp.prominence == 0 ? 1.2f : 0.8f, cp.prominence == 2 ? 8 : 0);
        }
        checkpointLabels(withAlpha(grid, 0.95));
    }
}

/// Lines and numbers the way the field picker's thumbnails draw them, so the editor matches it.
void FieldCanvasItem::drawPickerLines(QRectF fieldRect) {
    const auto &field = bridge_->field();
    const double s = scale(), goal = 50 * yard;
    const float thin = float(std::max(1.0, 0.12 * yard * s));
    for (const auto &cp : field.checkpoints) {
        if (!cp.xAxis) continue;
        const bool major = cp.prominence == 0;
        const double x = toView(cp.position, 0).x();
        addLine(fieldStrokes_, {x, fieldRect.top()}, {x, fieldRect.bottom()}, withAlpha(Qt::white, major ? 0.92 : 0.6), major ? thin * 1.6f : thin);
    }
    for (const auto &cp : field.checkpoints) {
        if (cp.xAxis) continue;
        const double y = toView(0, cp.position).y();
        if (cp.prominence != 2) {
            addLine(fieldStrokes_, {fieldRect.left(), y}, {fieldRect.right(), y}, withAlpha(Qt::white, 0.92), thin * 1.6f);
            continue;
        }
        // One dash per yard, phased from the goal line so the dashes stay put while panning.
        const double start = field.football ? toView(-goal, 0).x() : fieldRect.left();
        const double end = field.football ? toView(goal, 0).x() : fieldRect.right();
        const double dash = std::max(1.0, 0.4 * yard * s), period = dash + std::max(1.0, yard * s - dash);
        const float width = std::max(1.0f, thin * 2.2f);
        const double cap = width / 2; // the stroke's round caps reach this far past each end
        for (double x = start; x < end - 0.5; x += period) {
            const double x1 = std::min(x + dash, end);
            const double a = std::min(x + cap, (x + x1) / 2), b = std::max(x1 - cap, (x + x1) / 2);
            addLine(fieldStrokes_, {a, y}, {b, y}, withAlpha(Qt::white, 0.85), width);
        }
    }
    const double numberSize = 2 * yard * s;
    if (field.football && numberSize >= 9) {
        const qreal scale = numberSize / 48.0;
        for (const auto &cp : field.checkpoints) {
            bool ok = false;
            const int n = cp.label.toInt(&ok);
            if (!cp.xAxis || !ok || n % 10 != 0 || n <= 0) continue;
            const qreal w = numberAtlas_.width(cp.label) * scale;
            const qreal h = (numberAtlas_.ascent() - numberAtlas_.descent()) * scale;
            for (double wy : {-field.width / 2 + 10 * yard, field.width / 2 - 10 * yard}) {
                const QPointF c = toView(cp.position, wy);
                addText(fieldText_, numberAtlas_, cp.label, {c.x() - w / 2, c.y() + h / 2}, scale, withAlpha(Qt::white, 0.85), Qt::transparent);
            }
        }
    } else if (s > 3) {
        const qreal scale = 10.0 / 48.0;
        for (const auto &cp : field.checkpoints) {
            if (!cp.xAxis || cp.label.endsWith(QLatin1String("end line"))) continue;
            const double x = toView(cp.position, 0).x();
            const qreal w = numberAtlas_.width(cp.label) * scale;
            addText(fieldText_, numberAtlas_, cp.label, {x - w / 2, fieldRect.bottom() - 4 - numberAtlas_.descent() * scale}, scale,
                    withAlpha(Qt::white, 0.85), Qt::transparent);
        }
    }
}

/// A grain of blades pinned to the field, so it moves and scales with it. The same tile is laid at
/// 1, 4 and 16 yards and crossfaded by zoom, so the grain stays a readable size on screen without
/// shimmering. A soft falloff toward the sidelines gives the field some depth.
void FieldCanvasItem::drawTurf(QRectF fieldRect) {
    const QRectF visible = fieldRect.intersected(QRectF(0, 0, width(), height()));
    if (visible.isEmpty()) return;
    constexpr double ideal = 220;
    const double levels[3] = {1, 4, 16};
    for (int i = 0; i < 3; ++i) {
        const double side = levels[i] * yard * scale();
        const double offset = std::log(side / ideal) / std::log(4.0);
        // Tent weights in log space sum to 1 across neighbouring levels; the ends hold full weight.
        const double weight = (i == 0 && offset > 0) || (i == 2 && offset < 0) ? 1 : std::max(0.0, 1 - std::abs(offset));
        if (weight <= 0.01 || side < 8) continue;
        turf_[size_t(i)] = {visible,
                            QRectF((visible.left() - fieldRect.left()) / side, (visible.top() - fieldRect.top()) / side,
                                   visible.width() / side, visible.height() / side),
                            float(weight)};
    }
    const QColor edge(0, 0, 0, 31), clear(0, 0, 0, 0);
    const double h = fieldRect.height();
    addGradientRect(fieldShade_, QRectF(fieldRect.left(), fieldRect.top(), fieldRect.width(), 0.15 * h), edge, clear);
    addGradientRect(fieldShade_, QRectF(fieldRect.left(), fieldRect.top() + 0.85 * h, fieldRect.width(), 0.15 * h), clear, edge);
}

void FieldCanvasItem::buildDynamic() {
    dots_.clear();
    labels_.clear();
    if (!bridge_) return;
    const auto frame = bridge_->frame();
    const auto &performers = bridge_->performers();
    const QPointF drag(frame.header->drag_dx, frame.header->drag_dy);
    const double r = dotRadius();
    const bool light = style_ == Paper || (style_ == Standard && !dark_);

    // Draw Next Set hides the new set's performers until Auto Route places them.
    const QVariantMap draft = bridge_->inspector().value(QStringLiteral("draft")).toMap();
    if (!draft.isEmpty() && !draft.value(QStringLiteral("routed")).toBool() && !bridge_->playing()) return;

    const double scale = this->scale();
    const bool labelsVisible = showLabels_ || scale >= 10;
    const int fontSize = showLabels_ ? 8 : int(std::lround(std::clamp(scale * 0.6, 8.0, 11.0)));
    QFont labelFont(QStringLiteral("Inter"));
    labelFont.setPixelSize(fontSize);
    labelFont.setWeight(QFont::Medium);
    labelAtlas_.ensure(labelFont, 1.5, dpr_);
    const qreal labelScale = std::min(1.0, scale / 30);
    const QColor labelColor = withAlpha(ink_, 0.9);
    const QColor outline = style_ == Paper ? paper : (light ? fieldLight : QColor(Qt::black));

    // Halo: soft dark shadow on grass, crisp ink edge on light fields, none on the dark field.
    float halo = 0;
    if (light) halo = -float(std::min(0.8, r * 0.3));
    else if (style_ == Grass || style_ == TexturedGrass) halo = float(std::max(1.0, r / 3));
    dots_.reserve(frame.performers.size() * 6);
    for (size_t i = 0; i < frame.performers.size(); ++i) {
        const auto &p = frame.performers[i];
        if (!(p.flags & FWX_PERFORMER_PLACED)) continue;
        const bool selected = p.flags & FWX_PERFORMER_SELECTED;
        const QPointF c = toView(p.x + (selected ? drag.x() : 0), p.y + (selected ? drag.y() : 0));
        if (!QRectF(-40, -40, width() + 80, height() + 80).contains(c)) continue;
        const float extent = float(r) + (selected ? 7.0f : std::abs(halo) + 2.0f);
        DotVertex v{};
        v.color = Rgba8::from(models::EditorBridge::sectionColor(p.color_index));
        v.symbol = p.symbol;
        v.radius = float(r);
        v.halo = halo;
        v.selected = selected ? 1.0f : 0.0f;
        quad(dots_, c, extent, v);

        if ((labelsVisible || selected) && i < performers.size()) {
            const QString &label = performers[i].label;
            const qreal w = labelAtlas_.width(label) * labelScale;
            const qreal top = c.y() + (r + 1) * 1.0 + 1;
            addText(labels_, labelAtlas_, label, {c.x() - w / 2, top + labelAtlas_.ascent() * labelScale}, labelScale, labelColor, outline);
        }
    }
}

void FieldCanvasItem::updatePolish() {
    QElapsedTimer timer;
    timer.start();
    if (window()) dpr_ = window()->effectiveDevicePixelRatio();
    // Playback samples the clock once per frame on the GUI thread; the frame then shows that time.
    inPolish_ = true;
    playing_ = bridge_ && bridge_->playing();
    if (playing_) bridge_->tick();
    inPolish_ = false;
    if (fieldDirty_) {
        buildField();
        fieldDirty_ = false;
        fieldUploaded_ = false;
    }
    if (overlayDirty_) {
        overlayDirty_ = false;
        overlayUploaded_ = false;
        const bool light = style_ == Paper || (style_ == Standard && !dark_);
        overlay_ = bridge_ ? parseOverlay(bridge_->overlay(), {accent, ink_, light ? warningLight : warningDark}) : OverlayLayers{};
    }
    if (dynamicDirty_) {
        buildDynamic();
        dynamicDirty_ = false;
        dynamicUploaded_ = false;
    }
    const double micros = timer.nsecsElapsed() / 1000.0;
    polishMicros_ += micros;
    polishMax_ = std::max(polishMax_, micros);
}

QSGNode *FieldCanvasItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    QElapsedTimer timer;
    timer.start();
    auto *root = static_cast<CanvasNode *>(old);
    if (!root) {
        root = new CanvasNode;
        root->fills = new QSGGeometryNode;
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        root->fills->setGeometry(geometry);
        root->fills->setFlag(QSGNode::OwnsGeometry);
        root->fills->setMaterial(new QSGVertexColorMaterial);
        root->fills->setFlag(QSGNode::OwnsMaterial);
        root->appendChildNode(root->fills);
        for (size_t i = 0; i < 3; ++i) {
            root->turfOpacity[i] = new QSGOpacityNode;
            root->appendChildNode(root->turfOpacity[i]);
            auto *node = new QSGGeometryNode;
            auto *turfGeometry = new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 0);
            turfGeometry->setDrawingMode(QSGGeometry::DrawTriangles);
            node->setGeometry(turfGeometry);
            node->setFlag(QSGNode::OwnsGeometry);
            auto *material = new QSGTextureMaterial;
            material->setHorizontalWrapMode(QSGTexture::Repeat);
            material->setVerticalWrapMode(QSGTexture::Repeat);
            material->setFiltering(QSGTexture::Linear);
            material->setMipmapFiltering(QSGTexture::Linear);
            node->setMaterial(material);
            node->setFlag(QSGNode::OwnsMaterial);
            root->turfOpacity[i]->appendChildNode(node);
            root->turf[i] = node;
        }
        root->shade = new QSGGeometryNode;
        auto *shadeGeometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
        shadeGeometry->setDrawingMode(QSGGeometry::DrawTriangles);
        root->shade->setGeometry(shadeGeometry);
        root->shade->setFlag(QSGNode::OwnsGeometry);
        root->shade->setMaterial(new QSGVertexColorMaterial);
        root->shade->setFlag(QSGNode::OwnsMaterial);
        root->appendChildNode(root->shade);
        root->fieldStrokes = makeNode<StrokeMaterial>(root, strokeAttributes());
        root->fieldText = makeNode<AtlasMaterial>(root, atlasAttributes());
        // Overlay batches under the dots (paths, notes, forms, drafts) and over them (grips, handles, previews).
        root->underOverlay = new QSGNode;
        root->appendChildNode(root->underOverlay);
        root->dots = makeNode<DotMaterial>(root, dotAttributes());
        root->labels = makeNode<AtlasMaterial>(root, atlasAttributes());
        root->overOverlay = new QSGNode;
        root->appendChildNode(root->overOverlay);
    }
    const float dpr = float(dpr_);
    for (auto *node : {root->fieldStrokes, root->fieldText, root->dots, root->labels}) setUniforms(node, dpr, ink_);

    auto ensureTexture = [&](QSGTexture *&texture, quint64 &generation, const GlyphAtlas &atlas, QSGGeometryNode *node) {
        if (atlas.image().isNull() || generation == atlas.generation()) return;
        delete texture;
        texture = window()->createTextureFromImage(atlas.image());
        texture->setFiltering(QSGTexture::Linear);
        generation = atlas.generation();
        static_cast<AtlasMaterial *>(node->material())->texture = texture;
        node->markDirty(QSGNode::DirtyMaterial);
    };

    if (!fieldUploaded_) {
        upload(root->fills, fieldFills_);
        upload(root->shade, fieldShade_);
        for (size_t i = 0; i < 3; ++i) {
            const TurfLevel &level = turf_[i];
            std::vector<QSGGeometry::TexturedPoint2D> quad;
            if (level.weight > 0) {
                if (!root->turfTexture) {
                    // Mipmapped so the grain minifies smoothly between the crossfaded levels.
                    root->turfTexture = window()->createTextureFromImage(turfTile(), QQuickWindow::TextureHasMipmaps);
                    for (auto *node : root->turf) {
                        static_cast<QSGTextureMaterial *>(node->material())->setTexture(root->turfTexture);
                        node->markDirty(QSGNode::DirtyMaterial);
                    }
                }
                const QRectF r = level.rect, t = level.uv;
                auto v = [](qreal x, qreal y, qreal u, qreal w) {
                    QSGGeometry::TexturedPoint2D p;
                    p.set(float(x), float(y), float(u), float(w));
                    return p;
                };
                quad = {v(r.left(), r.top(), t.left(), t.top()), v(r.right(), r.top(), t.right(), t.top()),
                        v(r.right(), r.bottom(), t.right(), t.bottom()), v(r.left(), r.top(), t.left(), t.top()),
                        v(r.right(), r.bottom(), t.right(), t.bottom()), v(r.left(), r.bottom(), t.left(), t.bottom())};
            }
            upload(root->turf[i], quad);
            if (root->turfOpacity[i]->opacity() != level.weight) root->turfOpacity[i]->setOpacity(std::max(level.weight, 0.0f));
        }
        upload(root->fieldStrokes, fieldStrokes_);
        ensureTexture(root->numberTexture, root->numberGeneration, numberAtlas_, root->fieldText);
        upload(root->fieldText, fieldText_);
        fieldUploaded_ = true;
    }
    if (!overlayUploaded_) {
        auto rebuild = [&](QSGNode *container, const std::vector<OverlayBatch> &batches) {
            while (QSGNode *child = container->firstChild()) {
                container->removeChildNode(child);
                delete child;
            }
            for (const auto &batch : batches) {
                auto *group = new QSGNode;
                container->appendChildNode(group);
                if (!batch.fills.empty()) {
                    auto *node = new QSGGeometryNode;
                    auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
                    geometry->setDrawingMode(QSGGeometry::DrawTriangles);
                    node->setGeometry(geometry);
                    node->setFlag(QSGNode::OwnsGeometry);
                    node->setMaterial(new QSGVertexColorMaterial);
                    node->setFlag(QSGNode::OwnsMaterial);
                    group->appendChildNode(node);
                    upload(node, batch.fills);
                }
                if (!batch.strokes.empty()) {
                    auto *node = makeNode<StrokeMaterial>(group, strokeAttributes());
                    setUniforms(node, dpr, ink_);
                    upload(node, batch.strokes);
                }
                if (!batch.discs.empty()) {
                    auto *node = makeNode<DotMaterial>(group, dotAttributes());
                    setUniforms(node, dpr, ink_);
                    upload(node, batch.discs);
                }
                for (const auto &text : batch.texts) {
                    QSGTextNode *node = window()->createTextNode();
                    node->setColor(text.color);
                    QTextLayout layout(text.text, text.font);
                    layout.beginLayout();
                    QTextLine line = layout.createLine();
                    if (line.isValid()) line.setLineWidth(1e5);
                    layout.endLayout();
                    node->addTextLayout(text.topLeft, &layout);
                    group->appendChildNode(node);
                }
            }
        };
        rebuild(root->underOverlay, overlay_.under);
        rebuild(root->overOverlay, overlay_.over);
        overlayUploaded_ = true;
    }
    if (!dynamicUploaded_) {
        upload(root->dots, dots_);
        ensureTexture(root->labelTexture, root->labelGeneration, labelAtlas_, root->labels);
        upload(root->labels, labels_);
        dynamicUploaded_ = true;
    }
    const double micros = timer.nsecsElapsed() / 1000.0;
    paintMicros_ += micros;
    paintMax_ = std::max(paintMax_, micros);
    ++frames_;
    QMetaObject::invokeMethod(this, &FieldCanvasItem::recordStats, Qt::QueuedConnection);
    // While playing, every rendered frame schedules the next one (one per vsync).
    if (playing_) QMetaObject::invokeMethod(this, [this] { invalidateDynamic(); }, Qt::QueuedConnection);
    return root;
}

void FieldCanvasItem::recordStats() {
    const qint64 elapsed = statsClock_.elapsed();
    if (elapsed < 500 || frames_ == 0) return;
    stats_ = QStringLiteral("%1 fps · polish %2 µs (max %3) · sync %4 µs (max %5) · field builds %6 · %7 dots")
                 .arg(frames_ * 1000.0 / elapsed, 0, 'f', 0)
                 .arg(polishMicros_ / frames_, 0, 'f', 0)
                 .arg(polishMax_, 0, 'f', 0)
                 .arg(paintMicros_ / frames_, 0, 'f', 0)
                 .arg(paintMax_, 0, 'f', 0)
                 .arg(fieldBuilds_)
                 .arg(dots_.size() / 6);
    frames_ = 0;
    polishMicros_ = paintMicros_ = polishMax_ = paintMax_ = 0;
    statsClock_.restart();
    emit statsChanged();
}

void FieldCanvasItem::releaseResources() {
    // Textures belong to the node tree, which the scene graph deletes with the window.
}

namespace {

uint32_t canvasModifiers(Qt::KeyboardModifiers modifiers) {
    uint32_t bits = 0;
    if (modifiers & Qt::ShiftModifier) bits |= FW_MOD_SHIFT;
    if (modifiers & Qt::ControlModifier) bits |= FW_MOD_COMMAND;
    if (modifiers & Qt::AltModifier) bits |= FW_MOD_OPTION;
    return bits;
}

/// The keys the canvas handles, or -1.
int canvasKey(int key) {
    switch (key) {
    case Qt::Key_Left: return FW_KEY_LEFT;
    case Qt::Key_Right: return FW_KEY_RIGHT;
    case Qt::Key_Up: return FW_KEY_UP;
    case Qt::Key_Down: return FW_KEY_DOWN;
    case Qt::Key_Escape: return FW_KEY_ESCAPE;
    case Qt::Key_Delete:
    case Qt::Key_Backspace: return FW_KEY_DELETE;
    case Qt::Key_Return:
    case Qt::Key_Enter: return FW_KEY_RETURN;
    case Qt::Key_Space: return FW_KEY_SPACE;
    case Qt::Key_V: return FW_KEY_TOOL_SELECT;
    case Qt::Key_L: return FW_KEY_TOOL_LINE;
    case Qt::Key_A: return FW_KEY_TOOL_ARC;
    case Qt::Key_T: return FW_KEY_TOOL_TEXT;
    case Qt::Key_C: return FW_KEY_TOOL_CURVE;
    default: return -1;
    }
}

} // namespace

bool FieldCanvasItem::send(uint32_t kind, QPointF position, Qt::KeyboardModifiers modifiers, int clicks, uint32_t key, double dx, double dy,
                           uint32_t extra) {
    if (!bridge_) return false;
    fw_canvas_event event{};
    event.kind = kind;
    event.modifiers = canvasModifiers(modifiers) | extra;
    event.x = position.x();
    event.y = position.y();
    event.dx = dx;
    event.dy = dy;
    event.clicks = clicks;
    event.key = key;
    bool handled = false;
    bridge_->canvasInput(event, &handled);
    return handled;
}

bool FieldCanvasItem::event(QEvent *event) {
    // Plain canvas keys (arrows, Space, Escape, Delete, Return) go to the canvas before the
    // window's shortcuts while it has focus; with Ctrl they stay shortcuts.
    if (event->type() == QEvent::ShortcutOverride) {
        auto *key = static_cast<QKeyEvent *>(event);
        if (canvasKey(key->key()) >= 0 && !(key->modifiers() & (Qt::ControlModifier | Qt::MetaModifier))) {
            event->accept();
            return true;
        }
    }
    return QQuickItem::event(event);
}

void FieldCanvasItem::mousePressEvent(QMouseEvent *event) {
    forceActiveFocus(Qt::MouseFocusReason);
    if (pressed_) return; // one gesture at a time
    pressed_ = event->button();
    clicks_ = 1;
    pressModifiers_ = event->button() == Qt::MiddleButton ? uint32_t(FW_MOD_PAN) : 0;
    send(FW_CANVAS_POINTER_DOWN, event->position(), event->modifiers(), 1, 0, 0, 0, pressModifiers_);
}

void FieldCanvasItem::mouseDoubleClickEvent(QMouseEvent *event) {
    if (pressed_) return;
    pressed_ = event->button();
    clicks_ = 2;
    pressModifiers_ = event->button() == Qt::MiddleButton ? uint32_t(FW_MOD_PAN) : 0;
    send(FW_CANVAS_POINTER_DOWN, event->position(), event->modifiers(), 2, 0, 0, 0, pressModifiers_);
}

void FieldCanvasItem::mouseMoveEvent(QMouseEvent *event) {
    if (!pressed_) return;
    send(FW_CANVAS_POINTER_DRAG, event->position(), event->modifiers(), clicks_, 0, 0, 0, pressModifiers_);
}

void FieldCanvasItem::mouseReleaseEvent(QMouseEvent *event) {
    if (!(pressed_ & event->button())) return;
    pressed_ = {};
    send(FW_CANVAS_POINTER_UP, event->position(), event->modifiers(), clicks_, 0, 0, 0, pressModifiers_);
}

void FieldCanvasItem::mouseUngrabEvent() {
    if (!pressed_) return;
    pressed_ = {};
    send(FW_CANVAS_CANCEL, {}, {});
}

void FieldCanvasItem::hoverMoveEvent(QHoverEvent *event) {
    if (!pressed_) send(FW_CANVAS_POINTER_HOVER, event->position(), event->modifiers());
}

void FieldCanvasItem::hoverLeaveEvent(QHoverEvent *event) {
    send(FW_CANVAS_POINTER_EXIT, event->position(), event->modifiers());
}

void FieldCanvasItem::wheelEvent(QWheelEvent *event) {
    // A touchpad scrolls in pixels and pans (Ctrl zooms); a mouse wheel zooms by notches.
    // Windows reports precision touchpads as wheel deltas that are not whole notches.
    const QPoint pixels = event->pixelDelta(), angle = event->angleDelta();
    if (!pixels.isNull()) {
        send(FW_CANVAS_WHEEL, event->position(), event->modifiers(), 1, 0, pixels.x(), pixels.y(), FW_MOD_PRECISE);
    } else if (angle.x() % 120 != 0 || angle.y() % 120 != 0) {
        send(FW_CANVAS_WHEEL, event->position(), event->modifiers(), 1, 0, angle.x() / 3.0, angle.y() / 3.0, FW_MOD_PRECISE);
    } else if (!angle.isNull()) {
        send(FW_CANVAS_WHEEL, event->position(), event->modifiers(), 1, 0, angle.x() / 120.0, angle.y() / 120.0);
    }
    event->accept();
}

void FieldCanvasItem::keyPressEvent(QKeyEvent *event) {
    const int key = canvasKey(event->key());
    if (key < 0 || (event->modifiers() & Qt::ControlModifier)) {
        event->ignore();
        return;
    }
    const QPointF pointer = mapFromGlobal(QCursor::pos());
    if (send(FW_CANVAS_KEY_DOWN, pointer, event->modifiers(), 1, uint32_t(key), 0, 0, event->isAutoRepeat() ? FW_MOD_REPEAT : 0)) event->accept();
    else event->ignore();
}

void FieldCanvasItem::keyReleaseEvent(QKeyEvent *event) {
    if (event->key() != Qt::Key_Space || event->isAutoRepeat()) {
        event->ignore();
        return;
    }
    send(FW_CANVAS_KEY_UP, mapFromGlobal(QCursor::pos()), event->modifiers(), 1, FW_KEY_SPACE);
    event->accept();
}

} // namespace fw::rendering

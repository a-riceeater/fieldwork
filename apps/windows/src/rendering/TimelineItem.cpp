#include "TimelineItem.hpp"

#include <QMouseEvent>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGTransformNode>
#include <QSGVertexColorMaterial>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace fw::rendering {

namespace {

constexpr qreal rulerHeight = 20, laneHeight = 22, inset = 8;

struct Palette {
    QColor panel, lane, divider, text, tick, wave, accent;
};

Palette palette(bool dark) {
    // docs/WINDOWS_PLAN.md §12 starting values.
    if (dark) return {QColor(0x181B22), QColor(0x1F232C), QColor(0x2A2F3A), QColor(0x9AA3B5), QColor(0x4A5262), QColor(0x6F7A90), QColor(0x5DD2D4)};
    return {QColor(0xF3F4F7), QColor(0xFFFFFF), QColor(0xD0D5DE), QColor(0x5A6070), QColor(0xB4BAC6), QColor(0x8790A2), QColor(0x2A9FA1)};
}

class TimelineNode final : public QSGNode {
public:
    QSGGeometryNode *fills = nullptr, *strokes = nullptr, *text = nullptr;
    QSGTransformNode *playhead = nullptr;
    QSGGeometryNode *playheadLine = nullptr;
    QSGTexture *texture = nullptr;
    quint64 generation = 0;
    ~TimelineNode() override { delete texture; }
};

template <typename Material>
QSGGeometryNode *makeNode(QSGNode *parent, const QSGGeometry::AttributeSet &attributes) {
    auto *node = new QSGGeometryNode;
    auto *geometry = new QSGGeometry(attributes, 0);
    geometry->setDrawingMode(QSGGeometry::DrawTriangles);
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

} // namespace

TimelineItem::TimelineItem(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    setAcceptedMouseButtons(Qt::LeftButton);
    setClip(true);
}

void TimelineItem::setBridge(models::EditorBridge *bridge) {
    if (bridge_ == bridge) return;
    if (bridge_) disconnect(bridge_, nullptr, this, nullptr);
    bridge_ = bridge;
    if (bridge_) {
        connect(bridge_, &models::EditorBridge::documentChanged, this, &TimelineItem::invalidateContent);
        connect(bridge_, &models::EditorBridge::pulseChanged, this, &TimelineItem::movePlayhead);
    }
    invalidateContent();
    emit bridgeChanged();
}

void TimelineItem::setDark(bool dark) {
    if (dark == dark_) return;
    dark_ = dark;
    invalidateContent();
    emit darkChanged();
}

QString TimelineItem::stats() const {
    return QStringLiteral("timeline builds %1 · playhead moves %2").arg(contentBuilds_).arg(playheadMoves_);
}

void TimelineItem::invalidateContent() {
    contentDirty_ = true;
    playheadDirty_ = true;
    polish();
    update();
}

void TimelineItem::movePlayhead() {
    playheadDirty_ = true;
    update();
}

void TimelineItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size()) invalidateContent();
}

double TimelineItem::xForSeconds(double seconds) const {
    const double duration = bridge_ ? std::max(1e-6, bridge_->durationSeconds()) : 1;
    return inset + seconds / duration * (width() - 2 * inset);
}

double TimelineItem::secondsForX(double x) const {
    const double duration = bridge_ ? bridge_->durationSeconds() : 0;
    return std::clamp((x - inset) / std::max(1.0, width() - 2 * inset), 0.0, 1.0) * duration;
}

void TimelineItem::addLine(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float lineWidth) const {
    const float half = lineWidth / 2;
    const QPointF delta = b - a;
    const double len = std::hypot(delta.x(), delta.y());
    const QPointF dir = len > 0 ? delta / len : QPointF(1, 0);
    const QPointF n(-dir.y(), dir.x());
    const float grow = half + 1.0f;
    const QPointF p0 = a - dir * grow - n * grow, p1 = b + dir * grow - n * grow;
    const QPointF p2 = b + dir * grow + n * grow, p3 = a - dir * grow + n * grow;
    const Rgba8 c = Rgba8::from(color);
    auto v = [&](QPointF p) {
        return StrokeVertex{float(p.x()), float(p.y()), float(a.x()), float(a.y()), float(b.x()), float(b.y()), c, half, 0};
    };
    out.insert(out.end(), {v(p0), v(p1), v(p2), v(p0), v(p2), v(p3)});
}

void TimelineItem::addRect(QRectF r, QColor color) {
    const auto c = color.rgba();
    auto v = [&](qreal x, qreal y) {
        QSGGeometry::ColoredPoint2D p;
        const float a = qAlpha(c) / 255.0f;
        p.set(float(x), float(y), uchar(qRed(c) * a), uchar(qGreen(c) * a), uchar(qBlue(c) * a), uchar(qAlpha(c)));
        return p;
    };
    fills_.insert(fills_.end(), {v(r.left(), r.top()), v(r.right(), r.top()), v(r.right(), r.bottom()),
                                 v(r.left(), r.top()), v(r.right(), r.bottom()), v(r.left(), r.bottom())});
}

void TimelineItem::addText(const QString &text, QPointF pen, QColor color) {
    const Rgba8 c = Rgba8::from(color), o{0, 0, 0, 0};
    for (QChar ch : text) {
        const auto &g = atlas_.glyph(ch);
        const QRectF q = g.quad.translated(pen);
        auto v = [&](qreal x, qreal y, qreal u, qreal w) { return AtlasVertex{float(x), float(y), float(u), float(w), c, o}; };
        text_.insert(text_.end(), {v(q.left(), q.top(), g.uv.left(), g.uv.top()), v(q.right(), q.top(), g.uv.right(), g.uv.top()),
                                   v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.top(), g.uv.left(), g.uv.top()),
                                   v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.bottom(), g.uv.left(), g.uv.bottom())});
        pen.rx() += g.advance;
    }
}

void TimelineItem::buildContent() {
    fills_.clear();
    strokes_.clear();
    text_.clear();
    ++contentBuilds_;
    if (!bridge_ || width() <= 2 * inset) return;
    const Palette p = palette(dark_);
    QFont font(QStringLiteral("Segoe UI"));
    font.setPixelSize(11);
    atlas_.ensure(font, 0, dpr_);

    addRect(QRectF(0, 0, width(), height()), p.panel);
    addRect(QRectF(0, rulerHeight, width(), laneHeight), p.lane);
    addLine(strokes_, {0, rulerHeight + 0.5}, {width(), rulerHeight + 0.5}, p.divider, 1);
    addLine(strokes_, {0, rulerHeight + laneHeight + 0.5}, {width(), rulerHeight + laneHeight + 0.5}, p.divider, 1);

    // Seconds ruler: a label every 5 s or 10 s, ticks every second.
    const double duration = bridge_->durationSeconds();
    const double pixelsPerSecond = (width() - 2 * inset) / std::max(1e-6, duration);
    const int labelEvery = pixelsPerSecond >= 12 ? 5 : pixelsPerSecond >= 4 ? 15 : 60;
    for (int s = 0; s <= int(duration); ++s) {
        const double x = std::round(xForSeconds(s)) + 0.5;
        const bool major = s % labelEvery == 0;
        if (!major && pixelsPerSecond < 4) continue;
        addLine(strokes_, {x, rulerHeight - (major ? 7 : 4)}, {x, rulerHeight}, p.tick, 1);
        if (major) addText(QStringLiteral("%1:%2").arg(s / 60).arg(s % 60, 2, 10, QLatin1Char('0')), {x + 3, 12}, p.text);
    }

    // Set lane: a tick and label at each arrival, labels skipped when they would collide.
    double lastLabelEnd = -1e9;
    for (const auto &value : bridge_->sets()) {
        const auto set = value.toMap();
        const double x = std::round(xForSeconds(set.value("seconds").toDouble())) + 0.5;
        addLine(strokes_, {x, rulerHeight + 3}, {x, rulerHeight + laneHeight - 3}, p.accent, 1);
        const QString label = set.value("label").toString();
        if (x + 3 > lastLabelEnd + 4) {
            addText(label, {x + 3, rulerHeight + 15}, p.text);
            lastLabelEnd = x + 3 + atlas_.width(label);
        }
    }

    // Waveform from min/max peaks at the column resolution of the view.
    const QRectF wave(0, rulerHeight + laneHeight + 4, width(), height() - rulerHeight - laneHeight - 8);
    const int columns = std::max(1, int(width() - 2 * inset));
    if (peaks_.empty()) {
        // Deterministic stand-in shaped like music: beats at 120 BPM over a slow swell.
        const int n = 4096;
        peaks_.resize(size_t(n) * 2);
        uint32_t seed = 12345;
        for (int i = 0; i < n; ++i) {
            seed = seed * 1664525u + 1013904223u;
            const double t = double(i) / n * duration;
            const double beat = std::exp(-std::fmod(t, 0.5) * 9);
            const double swell = 0.35 + 0.25 * std::sin(t * 0.2);
            const double amplitude = std::min(1.0, swell + 0.45 * beat) * (0.75 + 0.25 * ((seed >> 8) % 1000) / 1000.0);
            peaks_[size_t(i) * 2] = float(-amplitude);
            peaks_[size_t(i) * 2 + 1] = float(amplitude * (0.85 + 0.15 * beat));
        }
    }
    const size_t n = peaks_.size() / 2;
    const double mid = wave.center().y(), half = wave.height() / 2;
    for (int c = 0; c < columns; ++c) {
        const size_t i0 = size_t(c) * n / size_t(columns), i1 = std::max(i0 + 1, size_t(c + 1) * n / size_t(columns));
        float lo = 0, hi = 0;
        for (size_t i = i0; i < i1 && i < n; ++i) {
            lo = std::min(lo, peaks_[i * 2]);
            hi = std::max(hi, peaks_[i * 2 + 1]);
        }
        const double x = inset + c + 0.5;
        addLine(strokes_, {x, mid - hi * half}, {x, mid - lo * half + 0.01}, p.wave, 1);
    }
}

void TimelineItem::updatePolish() {
    if (window()) {
        const qreal dpr = window()->effectiveDevicePixelRatio();
        if (dpr != dpr_) {
            dpr_ = dpr;
            contentDirty_ = true;
        }
    }
    if (contentDirty_) {
        buildContent();
        contentDirty_ = false;
        contentUploaded_ = false;
    }
}

QSGNode *TimelineItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *root = static_cast<TimelineNode *>(old);
    if (!root) {
        root = new TimelineNode;
        root->fills = new QSGGeometryNode;
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        root->fills->setGeometry(geometry);
        root->fills->setFlag(QSGNode::OwnsGeometry);
        root->fills->setMaterial(new QSGVertexColorMaterial);
        root->fills->setFlag(QSGNode::OwnsMaterial);
        root->appendChildNode(root->fills);
        root->strokes = makeNode<StrokeMaterial>(root, strokeAttributes());
        root->text = makeNode<AtlasMaterial>(root, atlasAttributes());
        root->playhead = new QSGTransformNode;
        root->appendChildNode(root->playhead);
        root->playheadLine = makeNode<StrokeMaterial>(root->playhead, strokeAttributes());
    }
    for (auto *node : {root->strokes, root->text, root->playheadLine}) {
        auto *material = static_cast<CanvasMaterial *>(node->material());
        if (material->dpr != float(dpr_)) {
            material->dpr = float(dpr_);
            node->markDirty(QSGNode::DirtyMaterial);
        }
    }
    if (!contentUploaded_) {
        upload(root->fills, fills_);
        upload(root->strokes, strokes_);
        if (!atlas_.image().isNull() && root->generation != atlas_.generation()) {
            delete root->texture;
            root->texture = window()->createTextureFromImage(atlas_.image());
            root->texture->setFiltering(QSGTexture::Linear);
            root->generation = atlas_.generation();
            static_cast<AtlasMaterial *>(root->text->material())->texture = root->texture;
            root->text->markDirty(QSGNode::DirtyMaterial);
        }
        upload(root->text, text_);
        // The playhead geometry is drawn at x = 0 and positioned by its transform only.
        std::vector<StrokeVertex> line;
        addLine(line, {0, 0}, {0, height()}, palette(dark_).accent, 1.5f);
        upload(root->playheadLine, line);
        contentUploaded_ = true;
    }
    if (playheadDirty_ && bridge_) {
        const double x = std::round(xForSeconds(bridge_->seconds()) * dpr_) / dpr_;
        if (x != playheadX_ || root->playhead->matrix().isIdentity()) {
            QMatrix4x4 m;
            m.translate(float(x), 0);
            root->playhead->setMatrix(m);
            playheadX_ = x;
            ++playheadMoves_;
        }
        playheadDirty_ = false;
    }
    return root;
}

void TimelineItem::mousePressEvent(QMouseEvent *event) {
    if (bridge_) bridge_->seekSeconds(secondsForX(event->position().x()));
}

void TimelineItem::mouseMoveEvent(QMouseEvent *event) {
    if (bridge_) bridge_->seekSeconds(secondsForX(event->position().x()));
}

} // namespace fw::rendering

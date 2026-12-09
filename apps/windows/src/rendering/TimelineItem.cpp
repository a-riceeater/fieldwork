#include "TimelineItem.hpp"

#include <QMouseEvent>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGTransformNode>
#include <QSGVertexColorMaterial>
#include <QWheelEvent>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

namespace fw::rendering {

namespace {

struct Palette {
    QColor surface, waveformLane, primary, secondary, separator, grid, wave, accent, playhead;
};

// The Mac's Tokens, so the lanes sit on the timeline panel without a seam.
Palette palette(bool dark) {
    if (dark)
        return {QColor(0x20232D), QColor(0x0F1820), QColor(0xF1F3F8), QColor(0xABB3C5), QColor(255, 255, 255, 26),
                QColor(0x5E727C), QColor(0x5DD2D4), QColor(0x5DD2D4), QColor(0xFF8E9A)};
    return {QColor(0xFFFFFF), QColor(0xEEF1F5), QColor(0x161820), QColor(0x626775), QColor(0, 0, 0, 26),
            QColor(0x71848E), QColor(0x2BA3A6), QColor(0x5DD2D4), QColor(0xB92D41)};
}

QColor alpha(QColor color, qreal a) {
    color.setAlphaF(color.alphaF() * a);
    return color;
}

/// Ruler labels as short as the step allows: "1:30" rather than "01:30.000".
QString rulerTime(double t, double step) {
    if (step >= 1) {
        const int whole = int(std::lround(std::abs(t)));
        return QStringLiteral("%1%2:%3").arg(t < 0 ? QStringLiteral("-") : QString()).arg(whole / 60).arg(whole % 60, 2, 10, QLatin1Char('0'));
    }
    const double a = std::abs(t);
    const int minutes = int(a / 60);
    return QStringLiteral("%1%2:%3").arg(t < 0 ? QStringLiteral("-") : QString()).arg(minutes, 2, 10, QLatin1Char('0'))
        .arg(a - minutes * 60, 6, 'f', 3, QLatin1Char('0'));
}

class TimelineNode final : public QSGNode {
public:
    QSGGeometryNode *fills = nullptr, *strokes = nullptr, *symbols = nullptr, *overlay = nullptr;
    std::array<QSGGeometryNode *, 2> text{};
    std::array<QSGTexture *, 2> textures{};
    std::array<quint64, 2> generations{};
    QSGTransformNode *playhead = nullptr;
    QSGGeometryNode *playheadLine = nullptr;
    ~TimelineNode() override {
        for (auto *texture : textures) delete texture;
    }
};

QSGGeometryNode *makeNode(QSGNode *parent, const QSGGeometry::AttributeSet &attributes, QSGMaterial *material) {
    auto *node = new QSGGeometryNode;
    auto *geometry = new QSGGeometry(attributes, 0);
    geometry->setDrawingMode(QSGGeometry::DrawTriangles);
    node->setGeometry(geometry);
    node->setFlag(QSGNode::OwnsGeometry);
    node->setMaterial(material);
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
    setAcceptedMouseButtons(Qt::LeftButton | Qt::RightButton);
    setClip(true);
}

void TimelineItem::setBridge(models::EditorBridge *bridge) {
    if (bridge_ == bridge) return;
    if (bridge_) disconnect(bridge_, nullptr, this, nullptr);
    bridge_ = bridge;
    if (bridge_) {
        connect(bridge_, &models::EditorBridge::documentChanged, this, [this] {
            const bool fitted = isFitted();
            invalidateContent();
            if (fitted) fitAll();
        });
        connect(bridge_, &models::EditorBridge::currentSetChanged, this, &TimelineItem::invalidateContent);
        connect(bridge_, &models::EditorBridge::pulseChanged, this, &TimelineItem::movePlayhead);
        connect(bridge_, &models::EditorBridge::playingChanged, this, &TimelineItem::movePlayhead);
    }
    fitAll();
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

/// Include authored pre-roll and leave one second of breathing room at each end.
std::pair<double, double> TimelineItem::navigationRange() const {
    double lo = 0, hi = bridge_ ? bridge_->durationSeconds() : 0;
    if (bridge_) {
        for (const auto &b : bridge_->beats()) lo = std::min(lo, b.seconds), hi = std::max(hi, b.seconds);
        for (const auto &a : bridge_->anchors()) lo = std::min(lo, a.seconds), hi = std::max(hi, a.seconds);
        for (const auto &value : bridge_->sets()) {
            const double t = value.toMap().value(QStringLiteral("seconds")).toDouble();
            lo = std::min(lo, t), hi = std::max(hi, t);
        }
    }
    return {lo - 1, hi + 1};
}

bool TimelineItem::isFitted() const {
    if (width() < 10) return true;
    const auto [lo, hi] = navigationRange();
    return width() * secondsPerPoint_ >= hi - lo - 1e-6;
}

void TimelineItem::fitAll() {
    if (width() <= 10) return;
    const auto [lo, hi] = navigationRange();
    visibleStart_ = lo;
    secondsPerPoint_ = (hi - lo) / width();
    invalidateContent();
}

void TimelineItem::zoomBy(double factor, double atX) {
    if (!std::isfinite(factor) || factor <= 0) return;
    const double anchor = time(atX);
    secondsPerPoint_ = std::max(secondsPerPoint_ / factor, 0.0005);
    visibleStart_ = anchor - atX * secondsPerPoint_;
    constrainViewport();
    invalidateContent();
}

void TimelineItem::constrainViewport() {
    if (width() <= 10) return;
    const auto [lo, hi] = navigationRange();
    secondsPerPoint_ = std::min(secondsPerPoint_, (hi - lo) / width());
    const double latestStart = std::max(lo, hi - width() * secondsPerPoint_);
    visibleStart_ = std::clamp(visibleStart_, lo, latestStart);
}

int TimelineItem::playingSet() const {
    // Arrival times rise with the sets, so the set being played is the last one already reached.
    const auto reached = std::upper_bound(arrivals_.begin(), arrivals_.end(), bridge_->seconds() + 1e-6);
    return std::max(0, int(reached - arrivals_.begin()) - 1);
}

int TimelineItem::highlightedSet() const {
    if (!bridge_) return -1;
    return bridge_->playing() ? playingSet() : bridge_->currentSet();
}

void TimelineItem::movePlayhead() {
    playheadDirty_ = true;
    // Only crossing into another set redraws the lanes; every other frame moves the playhead alone.
    if (bridge_ && highlightedSet() != highlighted_) invalidateContent();
    if (bridge_ && width() > 0) {
        const double px = x(bridge_->seconds());
        if (px > width() * 0.9 || px < 0) {
            visibleStart_ = bridge_->seconds() - width() * 0.1 * secondsPerPoint_;
            constrainViewport();
            invalidateContent();
        }
    }
    update();
}

void TimelineItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) {
    const bool wasFitted = [&] {
        if (oldGeometry.width() < 10) return true;
        const auto [lo, hi] = navigationRange();
        return oldGeometry.width() * secondsPerPoint_ >= hi - lo - 1e-6;
    }();
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() == oldGeometry.size()) return;
    if (wasFitted) fitAll();
    else constrainViewport();
    invalidateContent();
}

QRectF TimelineItem::waveformRect() const {
    return QRectF(0, secondsLane + measuresLane, width(), std::max(20.0, height() - secondsLane - measuresLane - anchorsLane - setsLane));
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

void TimelineItem::addRect(std::vector<QSGGeometry::ColoredPoint2D> &out, QRectF r, QColor color) const {
    const auto c = color.rgba();
    auto v = [&](qreal px, qreal py) {
        QSGGeometry::ColoredPoint2D p;
        const float a = qAlpha(c) / 255.0f;
        p.set(float(px), float(py), uchar(qRed(c) * a), uchar(qGreen(c) * a), uchar(qBlue(c) * a), uchar(qAlpha(c)));
        return p;
    };
    out.insert(out.end(), {v(r.left(), r.top()), v(r.right(), r.top()), v(r.right(), r.bottom()),
                           v(r.left(), r.top()), v(r.right(), r.bottom()), v(r.left(), r.bottom())});
}

void TimelineItem::addSymbol(QPointF center, int symbol, float radius, QColor color) {
    const float extent = radius + 2;
    const float xs[6] = {-1, 1, 1, -1, 1, -1}, ys[6] = {-1, -1, 1, -1, 1, 1};
    DotVertex v{0, 0, 0, 0, Rgba8::from(color), float(symbol), radius, 0, 0};
    for (int i = 0; i < 6; ++i) {
        v.lx = xs[i] * extent;
        v.ly = ys[i] * extent;
        v.x = float(center.x()) + v.lx;
        v.y = float(center.y()) + v.ly;
        symbols_.push_back(v);
    }
}

void TimelineItem::addText(int font, const QString &text, QPointF topLeft, QColor color) {
    const GlyphAtlas &atlas = atlases_[size_t(font)];
    auto &out = text_[size_t(font)];
    const Rgba8 c = Rgba8::from(color), o{0, 0, 0, 0};
    QPointF pen(topLeft.x(), topLeft.y() + atlas.ascent());
    for (QChar ch : text) {
        const auto &g = atlas.glyph(ch);
        const QRectF q = g.quad.translated(pen);
        auto v = [&](qreal px, qreal py, qreal u, qreal w) { return AtlasVertex{float(px), float(py), float(u), float(w), c, o}; };
        out.insert(out.end(), {v(q.left(), q.top(), g.uv.left(), g.uv.top()), v(q.right(), q.top(), g.uv.right(), g.uv.top()),
                               v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.top(), g.uv.left(), g.uv.top()),
                               v(q.right(), q.bottom(), g.uv.right(), g.uv.bottom()), v(q.left(), q.bottom(), g.uv.left(), g.uv.bottom())});
        pen.rx() += g.advance;
    }
}

void TimelineItem::buildContent() {
    fills_.clear();
    overlay_.clear();
    strokes_.clear();
    symbols_.clear();
    for (auto &t : text_) t.clear();
    ++contentBuilds_;
    const Palette p = palette(dark_);
    const double w = width();
    addRect(fills_, QRectF(0, 0, w, height()), p.surface);
    if (!bridge_ || w <= 10) return;

    QFont font(QStringLiteral("Inter"));
    font.setPixelSize(10);
    font.setFeature(QFont::Tag("tnum"), 1);
    atlases_[0].ensure(font, 0, dpr_);
    font.setWeight(QFont::DemiBold);
    atlases_[1].ensure(font, 0, dpr_);
    const qreal textHeight = atlases_[0].ascent() + atlases_[0].descent();

    // Lane backgrounds and separators.
    const QRectF wave = waveformRect();
    const QRectF anchors(0, wave.bottom(), w, anchorsLane), sets(0, anchors.bottom(), w, setsLane);
    addRect(fills_, wave, p.waveformLane);
    for (double y : {secondsLane, secondsLane + measuresLane, anchors.top(), sets.top()})
        addLine(strokes_, {0, y}, {w, y}, p.separator, 1);

    // Seconds ruler: the first step at least 60 px apart.
    const double candidates[] = {0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60};
    double step = 120;
    for (double c : candidates)
        if (c / secondsPerPoint_ >= 60) { step = c; break; }
    for (double t = std::floor(time(0) / step) * step; x(t) < w; t += step) {
        const double px = std::round(x(t)) + 0.5;
        addLine(strokes_, {px, secondsLane - 6}, {px, secondsLane}, alpha(p.secondary, 0.5), 1);
        addText(0, rulerTime(t, step), {px + 3, 2}, p.secondary);
    }

    // Measures (or every 8 counts), with beat ticks when there is room; mark lines continue
    // faintly through the waveform.
    const auto &beats = bridge_->beats();
    const double beatSpacing = beats.size() > 1 ? x(beats[1].seconds) - x(beats[0].seconds) : 0;
    if (beatSpacing > 5)
        for (const auto &b : beats) {
            const double px = std::round(x(b.seconds)) + 0.5;
            if (px < 0 || px > w) continue;
            addLine(strokes_, {px, secondsLane + measuresLane - 4}, {px, secondsLane + measuresLane}, alpha(p.secondary, 0.35), 1);
        }
    double labelEnd = -std::numeric_limits<double>::infinity();
    for (const auto &m : bridge_->rulerMarks()) {
        const double px = std::round(x(m.seconds)) + 0.5;
        if (px < -40 || px > w) continue;
        addLine(strokes_, {px, secondsLane}, {px, secondsLane + measuresLane}, alpha(p.secondary, 0.7), 1);
        addLine(strokes_, {px, wave.top()}, {px, wave.bottom()}, alpha(p.grid, 0.25), 1);
        if (px + 3 > labelEnd + 8) {
            addText(1, m.label, {px + 3, secondsLane + 2}, p.primary);
            labelEnd = px + 3 + atlases_[1].width(m.label);
        }
    }

    // Waveform from the decoded peaks, one column per pixel.
    const double audio = bridge_->audioSeconds();
    if (bridge_->hasAudio() && audio > 0 && !bridge_->waveform().empty()) {
        const auto &peaks = bridge_->waveform();
        const size_t n = peaks.size() / 2;
        const double mid = wave.center().y(), half = wave.height() / 2 - 4;
        const QColor ink = alpha(p.wave, 0.75);
        for (int column = int(std::max(0.0, std::floor(x(0)))); column < int(w); ++column) {
            const double t0 = time(column), t1 = time(column + 1);
            if (t0 >= audio) break;
            if (t1 <= 0) continue;
            const size_t i0 = size_t(std::clamp(t0 / audio, 0.0, 1.0) * double(n));
            const size_t i1 = std::min(n, std::max(i0 + 1, size_t(std::clamp(t1 / audio, 0.0, 1.0) * double(n))));
            float lo = 0, hi = 0;
            for (size_t i = i0; i < i1; ++i) {
                lo = std::min(lo, peaks[i * 2]);
                hi = std::max(hi, peaks[i * 2 + 1]);
            }
            const double px = column + 0.5;
            addLine(strokes_, {px, mid - hi * half}, {px, mid - lo * half + 0.01}, ink, 1);
        }
    }

    // Audio pins: a line through the waveform, a dot and its musical position.
    const auto &pins = bridge_->anchors();
    for (size_t i = 0; i < pins.size(); ++i) {
        const auto &a = pins[i];
        const double px = x(int(i) == draggingAnchor_ ? dragAnchorTime_ : a.seconds);
        if (px < -60 || px > w + 8) continue;
        addLine(strokes_, {px, wave.top()}, {px, anchors.bottom() - 4}, p.accent, 1.5f);
        addSymbol({px, anchors.top() + 9}, 0, 5, p.accent);
        addText(0, a.label, {px + 7, anchors.top() + 3}, p.accent);
    }

    // Set arrivals and the move bars into them. Markers shrink when sets are close together and
    // colliding labels are left out (the selected set's label always shows).
    struct Marker { double x; QString label; bool selected; };
    std::vector<Marker> markers;
    const auto setList = bridge_->sets();
    arrivals_.clear();
    for (const auto &set : setList) arrivals_.push_back(set.toMap().value(QStringLiteral("seconds")).toDouble());
    highlighted_ = highlightedSet();
    for (int i = 0; i < setList.size(); ++i) {
        const auto set = setList[i].toMap();
        const QString mark = set.value(QStringLiteral("rehearsalMark")).toString();
        const QString label = set.value(QStringLiteral("label")).toString();
        markers.push_back({x(set.value(QStringLiteral("seconds")).toDouble()),
                           mark.isEmpty() ? label : label + QStringLiteral(" · ") + mark, i == highlighted_});
    }
    const double midY = sets.top() + 10;
    for (size_t i = 1; i < markers.size(); ++i) {
        const double px = markers[i].x, previous = markers[i - 1].x;
        if (px < 0 || previous > w || px - previous <= 6) continue;
        const QColor color = markers[i].selected ? alpha(p.accent, 0.45) : alpha(p.secondary, 0.22);
        // A 4 px line with round caps is the Mac's rounded bar from previous + 3 to px - 3.
        addLine(strokes_, {previous + 5, midY}, {std::max(previous + 5, px - 5), midY}, color, 4);
    }
    const double inf = std::numeric_limits<double>::infinity();
    for (size_t i = 0; i < markers.size(); ++i) {
        const double px = markers[i].x;
        if (px < -8 || px > w + 8) continue;
        const double gap = std::min(i > 0 ? px - markers[i - 1].x : inf, i + 1 < markers.size() ? markers[i + 1].x - px : inf);
        const float half = markers[i].selected ? 6 : gap >= 16 ? 5 : gap >= 8 ? 3.5f : 0;
        const QColor color = markers[i].selected ? p.accent : p.primary;
        if (half > 0) addSymbol({px, midY}, 4, half, color);
        else addLine(strokes_, {px, midY - 4}, {px, midY + 4}, alpha(color, 0.6), 1);
    }
    std::vector<std::pair<double, double>> taken;
    const auto overlaps = [&](double a, double b) {
        return std::any_of(taken.begin(), taken.end(), [&](const auto &r) { return a <= r.second && b >= r.first; });
    };
    for (size_t i = 0; i < markers.size(); ++i) {
        if (!markers[i].selected) continue;
        const double left = markers[i].x + 8, right = left + atlases_[1].width(markers[i].label);
        addRect(overlay_, QRectF(left - 3, midY - textHeight / 2, right - left + 6, textHeight), p.surface);
        addText(1, markers[i].label, {left, midY - textHeight / 2}, p.accent);
        taken.push_back({left - 6, right + 6});
    }
    for (size_t i = 0; i < markers.size(); ++i) {
        if (markers[i].selected || markers[i].x < -40 || markers[i].x > w) continue;
        const double left = markers[i].x + 8, right = left + atlases_[0].width(markers[i].label);
        const double next = i + 1 < markers.size() ? markers[i + 1].x : inf;
        // A label must end before the next marker and clear every label already drawn.
        if (right + 4 >= next || overlaps(left - 6, right + 6)) continue;
        addText(0, markers[i].label, {left, midY - textHeight / 2}, alpha(p.primary, 0.85));
        taken.push_back({left, right});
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
        root->fills = makeNode(root, QSGGeometry::defaultAttributes_ColoredPoint2D(), new QSGVertexColorMaterial);
        root->strokes = makeNode(root, strokeAttributes(), new StrokeMaterial);
        root->symbols = makeNode(root, dotAttributes(), new DotMaterial);
        root->overlay = makeNode(root, QSGGeometry::defaultAttributes_ColoredPoint2D(), new QSGVertexColorMaterial);
        for (auto &node : root->text) node = makeNode(root, atlasAttributes(), new AtlasMaterial);
        root->playhead = new QSGTransformNode;
        root->appendChildNode(root->playhead);
        // Stroke vertices carry their segment's endpoints, which batching would leave untranslated
        // while it moves the positions; with the full matrix the playhead keeps its own batch and
        // the shader sees both in the line's own coordinates.
        auto *playheadMaterial = new StrokeMaterial;
        playheadMaterial->setFlag(QSGMaterial::RequiresFullMatrix);
        root->playheadLine = makeNode(root->playhead, strokeAttributes(), playheadMaterial);
    }
    for (auto *node : {root->strokes, root->symbols, root->text[0], root->text[1], root->playheadLine}) {
        auto *material = static_cast<CanvasMaterial *>(node->material());
        if (material->dpr != float(dpr_)) {
            material->dpr = float(dpr_);
            node->markDirty(QSGNode::DirtyMaterial);
        }
    }
    if (!contentUploaded_) {
        upload(root->fills, fills_);
        upload(root->strokes, strokes_);
        upload(root->symbols, symbols_);
        upload(root->overlay, overlay_);
        for (size_t f = 0; f < 2; ++f) {
            const GlyphAtlas &atlas = atlases_[f];
            if (!atlas.image().isNull() && root->generations[f] != atlas.generation()) {
                delete root->textures[f];
                root->textures[f] = window()->createTextureFromImage(atlas.image());
                root->textures[f]->setFiltering(QSGTexture::Linear);
                root->generations[f] = atlas.generation();
                static_cast<AtlasMaterial *>(root->text[f]->material())->texture = root->textures[f];
                root->text[f]->markDirty(QSGNode::DirtyMaterial);
            }
            upload(root->text[f], text_[f]);
        }
        // The playhead geometry is drawn at x = 0 and positioned by its transform only.
        std::vector<StrokeVertex> line;
        addLine(line, {0, 0}, {0, height()}, palette(dark_).playhead, 1.5f);
        upload(root->playheadLine, line);
        contentUploaded_ = true;
        playheadDirty_ = true;
    }
    if (playheadDirty_ && bridge_) {
        const double px = std::round(x(bridge_->seconds()) * dpr_) / dpr_;
        if (px != playheadX_ || root->playhead->matrix().isIdentity()) {
            QMatrix4x4 m;
            m.translate(float(px), 0);
            root->playhead->setMatrix(m);
            playheadX_ = px;
            ++playheadMoves_;
        }
        playheadDirty_ = false;
    }
    return root;
}

int TimelineItem::anchorAt(double px) const {
    int best = -1;
    double bestDistance = 8;
    const auto &pins = bridge_->anchors();
    for (size_t i = 0; i < pins.size(); ++i) {
        const double d = std::abs(x(pins[i].seconds) - px);
        if (d < bestDistance) bestDistance = d, best = int(i);
    }
    return best;
}

void TimelineItem::mousePressEvent(QMouseEvent *event) {
    if (!bridge_) return;
    const QPointF p = event->position();
    const QRectF wave = waveformRect();
    const bool menu = event->button() == Qt::RightButton || (event->modifiers() & Qt::ControlModifier);
    if (p.y() >= wave.bottom() && p.y() < wave.bottom() + anchorsLane) {
        // The anchors lane: drag a pin, or open its menu.
        const int hit = anchorAt(p.x());
        if (hit >= 0) {
            if (menu) {
                emit anchorMenuRequested(hit, bridge_->anchors()[size_t(hit)].label, p.x(), p.y());
            } else if (bridge_->editable()) {
                draggingAnchor_ = hit;
                dragAnchorTime_ = bridge_->anchors()[size_t(hit)].seconds;
            }
        }
        return;
    }
    if (event->button() != Qt::LeftButton) return;
    if (p.y() >= wave.bottom() + anchorsLane) {
        // The sets lane selects the nearest set within 10 px.
        const auto list = bridge_->sets();
        int best = -1;
        double bestDistance = 10;
        for (int i = 0; i < list.size(); ++i) {
            const double d = std::abs(x(list[i].toMap().value(QStringLiteral("seconds")).toDouble()) - p.x());
            if (d < bestDistance) bestDistance = d, best = i;
        }
        if (best >= 0) bridge_->setCurrentSet(best);
        return;
    }
    scrubbing_ = true;
    bridge_->seekSeconds(time(p.x()));
}

void TimelineItem::mouseMoveEvent(QMouseEvent *event) {
    if (!bridge_) return;
    if (draggingAnchor_ >= 0) {
        dragAnchorTime_ = std::max(0.0, time(event->position().x()));
        invalidateContent();
    } else if (scrubbing_) {
        bridge_->seekSeconds(time(event->position().x()));
    }
}

void TimelineItem::mouseReleaseEvent(QMouseEvent *) {
    scrubbing_ = false;
    if (draggingAnchor_ < 0 || !bridge_) return;
    const int index = draggingAnchor_;
    draggingAnchor_ = -1;
    const auto &pins = bridge_->anchors();
    // One undoable move on release; a contradiction becomes the timing conflict prompt.
    if (size_t(index) < pins.size() && std::abs(pins[size_t(index)].seconds - dragAnchorTime_) > 1e-4)
        bridge_->intent({{QStringLiteral("type"), QStringLiteral("moveAnchor")}, {QStringLiteral("anchor"), index},
                         {QStringLiteral("seconds"), dragAnchorTime_}});
    invalidateContent();
}

void TimelineItem::wheelEvent(QWheelEvent *event) {
    const QPointF angle = event->angleDelta();
    if (event->modifiers() & Qt::ControlModifier) {
        zoomBy(std::exp(angle.y() / 120.0 * 0.2), event->position().x());
    } else {
        const QPoint pixels = event->pixelDelta();
        const double delta = !pixels.isNull() ? (std::abs(pixels.x()) > std::abs(pixels.y()) ? pixels.x() : pixels.y())
                                              : (std::abs(angle.x()) > std::abs(angle.y()) ? angle.x() : angle.y()) / 120.0 * 40;
        visibleStart_ -= delta * secondsPerPoint_;
        constrainViewport();
        invalidateContent();
    }
    event->accept();
}

} // namespace fw::rendering

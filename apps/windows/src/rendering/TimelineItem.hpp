#pragma once
// The timeline lanes, drawn like the Mac's TimelineCanvasView: a seconds ruler, a measures (or
// counts) ruler with beat ticks, the waveform, audio pins and the set arrivals with the move bars
// into them. The lanes are rebuilt when the content, size, zoom or scroll changes; the playhead
// is a transform node moved per frame without touching them. Counters in `stats` prove it.

#include "GlyphAtlas.hpp"
#include "Materials.hpp"
#include "models/EditorBridge.hpp"

#include <QPointer>
#include <QQuickItem>
#include <QSGGeometry>

#include <array>
#include <vector>

namespace fw::rendering {

class TimelineItem : public QQuickItem {
    Q_OBJECT
    QML_NAMED_ELEMENT(Timeline)
    Q_PROPERTY(fw::models::EditorBridge *bridge READ bridge WRITE setBridge NOTIFY bridgeChanged)
    Q_PROPERTY(bool dark READ dark WRITE setDark NOTIFY darkChanged)
    Q_PROPERTY(QString stats READ stats NOTIFY statsChanged)

public:
    /// Lane heights in device-independent pixels, as on the Mac.
    static constexpr qreal secondsLane = 18, measuresLane = 18, anchorsLane = 18, setsLane = 26;

    explicit TimelineItem(QQuickItem *parent = nullptr);

    models::EditorBridge *bridge() const { return bridge_; }
    void setBridge(models::EditorBridge *bridge);
    bool dark() const { return dark_; }
    void setDark(bool dark);
    QString stats() const;

    Q_INVOKABLE void fitAll();
    Q_INVOKABLE void zoomBy(double factor, double atX);

signals:
    void bridgeChanged();
    void darkChanged();
    void statsChanged();
    /// Right-click (or Ctrl-click) on a pin: QML shows its menu at (x, y).
    void anchorMenuRequested(int index, const QString &label, qreal x, qreal y);

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;

private:
    double x(double seconds) const { return (seconds - visibleStart_) / secondsPerPoint_; }
    double time(double px) const { return visibleStart_ + px * secondsPerPoint_; }
    std::pair<double, double> navigationRange() const;
    bool isFitted() const;
    void constrainViewport();
    void invalidateContent();
    void movePlayhead();
    /// The set marker to highlight: while playing, the set whose move the playhead is in (so the
    /// lane follows playback without changing the current set); otherwise the current set.
    int highlightedSet() const;
    int playingSet() const;
    void buildContent();
    QRectF waveformRect() const;

    void addLine(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width) const;
    void addRect(std::vector<QSGGeometry::ColoredPoint2D> &out, QRectF rect, QColor color) const;
    void addSymbol(QPointF center, int symbol, float radius, QColor color);
    void addText(int font, const QString &text, QPointF topLeft, QColor color);

    QPointer<models::EditorBridge> bridge_;
    bool dark_ = true;
    qreal dpr_ = 1;
    double playheadX_ = 0;
    double visibleStart_ = -1, secondsPerPoint_ = 0.05;
    bool scrubbing_ = false;
    int anchorAt(double px) const;
    int draggingAnchor_ = -1;
    double dragAnchorTime_ = 0;

    std::vector<QSGGeometry::ColoredPoint2D> fills_, overlay_;
    std::vector<StrokeVertex> strokes_;
    std::vector<DotVertex> symbols_;
    std::array<std::vector<AtlasVertex>, 2> text_; // regular, semibold
    std::array<GlyphAtlas, 2> atlases_;
    bool contentDirty_ = true, contentUploaded_ = false, playheadDirty_ = true;
    int contentBuilds_ = 0, playheadMoves_ = 0;
    int highlighted_ = -1; // the set marker drawn highlighted in the built content
    std::vector<double> arrivals_; // each set's arrival time, from the last content build
};

} // namespace fw::rendering

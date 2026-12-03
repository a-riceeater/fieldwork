#pragma once
// W0 timeline prototype (docs/WINDOWS_PLAN.md §8): ruler, set lane and waveform are built once per
// content, size or zoom change; the playhead is a transform node moved per frame without touching
// them. Counters in `stats` prove it during playback.

#include "GlyphAtlas.hpp"
#include "Materials.hpp"
#include "models/EditorBridge.hpp"

#include <QPointer>
#include <QQuickItem>
#include <QSGGeometry>

#include <vector>

namespace fw::rendering {

class TimelineItem : public QQuickItem {
    Q_OBJECT
    QML_NAMED_ELEMENT(Timeline)
    Q_PROPERTY(fw::models::EditorBridge *bridge READ bridge WRITE setBridge NOTIFY bridgeChanged)
    Q_PROPERTY(bool dark READ dark WRITE setDark NOTIFY darkChanged)
    Q_PROPERTY(QString stats READ stats NOTIFY statsChanged)

public:
    explicit TimelineItem(QQuickItem *parent = nullptr);

    models::EditorBridge *bridge() const { return bridge_; }
    void setBridge(models::EditorBridge *bridge);
    bool dark() const { return dark_; }
    void setDark(bool dark);
    QString stats() const;

signals:
    void bridgeChanged();
    void darkChanged();
    void statsChanged();

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;

private:
    double xForSeconds(double seconds) const;
    double secondsForX(double x) const;
    void invalidateContent();
    void movePlayhead();
    void buildContent();
    void addLine(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width) const;
    void addRect(QRectF rect, QColor color);
    void addText(const QString &text, QPointF pen, QColor color);

    QPointer<models::EditorBridge> bridge_;
    bool dark_ = true;
    qreal dpr_ = 1;
    double playheadX_ = 0;

    std::vector<QSGGeometry::ColoredPoint2D> fills_;
    std::vector<StrokeVertex> strokes_;
    std::vector<AtlasVertex> text_;
    std::vector<float> peaks_; // min/max pairs, synthetic until the audio prototype feeds real ones
    GlyphAtlas atlas_;
    bool contentDirty_ = true, contentUploaded_ = false, playheadDirty_ = true;
    int contentBuilds_ = 0, playheadMoves_ = 0;
};

} // namespace fw::rendering

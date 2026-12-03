#pragma once
// W0 scene-graph field canvas (docs/WINDOWS_PLAN.md §7): static field layers rebuilt only when the
// view, size, style or DPI change; dots, labels and paths rebuilt per frame on the GUI thread in
// updatePolish() and copied into batched geometry nodes in updatePaintNode().

#include "GlyphAtlas.hpp"
#include "Materials.hpp"
#include "models/EditorBridge.hpp"

#include <QElapsedTimer>
#include <QPointer>
#include <QQuickItem>
#include <QSGGeometry>

#include <array>
#include <vector>

namespace fw::rendering {

class FieldCanvasItem : public QQuickItem {
    Q_OBJECT
    QML_NAMED_ELEMENT(FieldCanvas)
    Q_PROPERTY(fw::models::EditorBridge *bridge READ bridge WRITE setBridge NOTIFY bridgeChanged)
    Q_PROPERTY(int fieldStyle READ fieldStyle WRITE setFieldStyle NOTIFY styleChanged)
    Q_PROPERTY(bool dark READ dark WRITE setDark NOTIFY styleChanged)
    Q_PROPERTY(bool showLabels READ showLabels WRITE setShowLabels NOTIFY styleChanged)
    Q_PROPERTY(bool showPaths READ showPaths WRITE setShowPaths NOTIFY styleChanged)
    Q_PROPERTY(double zoom READ zoom NOTIFY viewChanged)
    Q_PROPERTY(QString stats READ stats NOTIFY statsChanged)

public:
    enum FieldStyle { Standard = 0, Grass = 1, Paper = 2, TexturedGrass = 3 };
    Q_ENUM(FieldStyle)

    explicit FieldCanvasItem(QQuickItem *parent = nullptr);

    models::EditorBridge *bridge() const { return bridge_; }
    void setBridge(models::EditorBridge *bridge);
    int fieldStyle() const { return style_; }
    void setFieldStyle(int style);
    bool dark() const { return dark_; }
    void setDark(bool dark);
    bool showLabels() const { return showLabels_; }
    void setShowLabels(bool show);
    bool showPaths() const { return showPaths_; }
    void setShowPaths(bool show);
    double zoom() const { return scale_; }
    QString stats() const { return stats_; }

    Q_INVOKABLE void fit();
    Q_INVOKABLE void zoomBy(double factor);

signals:
    void bridgeChanged();
    void styleChanged();
    void viewChanged();
    void statsChanged();

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;
    void releaseResources() override;

private:
    QPointF toView(double x, double y) const;
    QPointF toWorld(QPointF view) const;
    double dotRadius() const;
    void invalidateField();
    void invalidateDynamic();
    void buildField();
    void buildDynamic();
    void addLine(std::vector<StrokeVertex> &out, QPointF a, QPointF b, QColor color, float width, float dash = 0) const;
    void addRect(QRectF rect, QColor color);
    void addText(std::vector<AtlasVertex> &out, const GlyphAtlas &atlas, const QString &text, QPointF pen, qreal scale,
                 QColor color, QColor outline, bool upsideDown = false) const;
    void drawPickerLines(QRectF fieldRect);
    void drawTurf(QRectF fieldRect);
    void recordStats();

    QPointer<models::EditorBridge> bridge_;
    int style_ = Standard;
    bool dark_ = true;
    bool showLabels_ = false;
    bool showPaths_ = true;

    double scale_ = 8;          // pixels per meter
    QPointF center_{0, 0};      // world point at the view center
    bool autoFit_ = true;
    qreal dpr_ = 1;

    enum Drag { None, Pointer, Pan } drag_ = None;
    QPointF lastPan_;

    // CPU geometry, rebuilt on the GUI thread and copied in updatePaintNode.
    std::vector<QSGGeometry::ColoredPoint2D> fieldFills_;
    std::vector<StrokeVertex> fieldStrokes_;
    std::vector<AtlasVertex> fieldText_;
    // Textured grass: the turf tile laid at 1, 4 and 16 yards (view rectangle, tile coordinates and
    // crossfade weight each), then a shade toward the sidelines.
    struct TurfLevel {
        QRectF rect, uv;
        float weight = 0;
    };
    std::array<TurfLevel, 3> turf_{};
    std::vector<QSGGeometry::ColoredPoint2D> fieldShade_;
    std::vector<StrokeVertex> paths_;
    std::vector<DotVertex> dots_;
    std::vector<AtlasVertex> labels_;
    GlyphAtlas labelAtlas_, numberAtlas_;
    bool fieldDirty_ = true, dynamicDirty_ = true;
    bool inPolish_ = false, playing_ = false;
    bool fieldUploaded_ = false, dynamicUploaded_ = false;
    quint64 builtSerial_ = 0;
    QColor ink_ = Qt::white;

    // Timing over the last second.
    QElapsedTimer statsClock_;
    double polishMicros_ = 0, paintMicros_ = 0, polishMax_ = 0, paintMax_ = 0;
    int frames_ = 0;
    int fieldBuilds_ = 0;
    QString stats_;
};

} // namespace fw::rendering

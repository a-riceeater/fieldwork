#pragma once
// Scene-graph materials for the field canvas (docs/WINDOWS_PLAN.md §7). Each draws one batched
// geometry node; positions arrive in item coordinates (device-independent pixels) and the shaders
// receive the device pixel ratio for exact antialiasing width.

#include <QColor>
#include <QSGGeometry>
#include <QSGMaterial>
#include <QSGTexture>

#include <cstdint>

namespace fw::rendering {

struct Rgba8 {
    uint8_t r, g, b, a;
    static Rgba8 from(const QColor &color, qreal alpha = 1.0) {
        return {uint8_t(color.red()), uint8_t(color.green()), uint8_t(color.blue()), uint8_t(qBound(0.0, color.alphaF() * alpha, 1.0) * 255 + 0.5)};
    }
};

struct DotVertex {
    float x, y;
    float lx, ly;
    Rgba8 color;
    float symbol, radius, halo, selected;
};

struct StrokeVertex {
    float x, y;
    float ax, ay, bx, by;
    Rgba8 color;
    float halfWidth, dash;
};

struct AtlasVertex {
    float x, y;
    float u, v;
    Rgba8 color;
    Rgba8 outline;
};

const QSGGeometry::AttributeSet &dotAttributes();
const QSGGeometry::AttributeSet &strokeAttributes();
const QSGGeometry::AttributeSet &atlasAttributes();

/// Shared uniform state: device pixel ratio and the ink color used by rings and edges.
class CanvasMaterial : public QSGMaterial {
public:
    float dpr = 1.0f;
    QColor ink = Qt::white;
    int compare(const QSGMaterial *other) const override;
};

class DotMaterial final : public CanvasMaterial {
public:
    DotMaterial() { setFlag(Blending); }
    QSGMaterialType *type() const override;
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
};

class StrokeMaterial final : public CanvasMaterial {
public:
    StrokeMaterial() { setFlag(Blending); }
    QSGMaterialType *type() const override;
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
};

class AtlasMaterial final : public CanvasMaterial {
public:
    AtlasMaterial() { setFlag(Blending); }
    QSGTexture *texture = nullptr; // owned by the node that owns the material
    QSGMaterialType *type() const override;
    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;
    int compare(const QSGMaterial *other) const override;
};

} // namespace fw::rendering

#include "Materials.hpp"

#include <QSGMaterialShader>

#include <cstring>

namespace fw::rendering {

namespace {

using Attribute = QSGGeometry::Attribute;

constexpr int uniformSize = 96; // mat4 + opacity + dpr + (pad) + vec4 ink

class CanvasShader : public QSGMaterialShader {
public:
    CanvasShader(const char *name) {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/%1.vert.qsb").arg(QLatin1String(name)));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/%1.frag.qsb").arg(QLatin1String(name)));
    }

    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *oldMaterial) override {
        QByteArray *buffer = state.uniformData();
        Q_ASSERT(buffer->size() >= uniformSize);
        char *data = buffer->data();
        bool changed = false;
        if (state.isMatrixDirty()) {
            const QMatrix4x4 m = state.combinedMatrix();
            std::memcpy(data, m.constData(), 64);
            changed = true;
        }
        if (state.isOpacityDirty()) {
            const float opacity = state.opacity();
            std::memcpy(data + 64, &opacity, 4);
            changed = true;
        }
        auto *material = static_cast<CanvasMaterial *>(newMaterial);
        auto *previous = static_cast<CanvasMaterial *>(oldMaterial);
        if (!previous || previous->dpr != material->dpr || previous->ink != material->ink) {
            std::memcpy(data + 68, &material->dpr, 4);
            const float ink[4] = {float(material->ink.redF()), float(material->ink.greenF()), float(material->ink.blueF()), float(material->ink.alphaF())};
            std::memcpy(data + 80, ink, 16);
            changed = true;
        }
        return changed;
    }
};

class AtlasShader final : public CanvasShader {
public:
    AtlasShader() : CanvasShader("atlas") {}
    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture, QSGMaterial *newMaterial, QSGMaterial *) override {
        if (binding != 1) return;
        auto *material = static_cast<AtlasMaterial *>(newMaterial);
        if (material->texture) material->texture->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
        *texture = material->texture;
    }
};

} // namespace

const QSGGeometry::AttributeSet &dotAttributes() {
    static const Attribute attributes[] = {
        Attribute::createWithAttributeType(0, 2, QSGGeometry::FloatType, QSGGeometry::PositionAttribute),
        Attribute::createWithAttributeType(1, 2, QSGGeometry::FloatType, QSGGeometry::TexCoordAttribute),
        Attribute::createWithAttributeType(2, 4, QSGGeometry::UnsignedByteType, QSGGeometry::ColorAttribute),
        Attribute::createWithAttributeType(3, 4, QSGGeometry::FloatType, QSGGeometry::UnknownAttribute),
    };
    static const QSGGeometry::AttributeSet set = {4, sizeof(DotVertex), attributes};
    return set;
}

const QSGGeometry::AttributeSet &strokeAttributes() {
    static const Attribute attributes[] = {
        Attribute::createWithAttributeType(0, 2, QSGGeometry::FloatType, QSGGeometry::PositionAttribute),
        Attribute::createWithAttributeType(1, 4, QSGGeometry::FloatType, QSGGeometry::UnknownAttribute),
        Attribute::createWithAttributeType(2, 4, QSGGeometry::UnsignedByteType, QSGGeometry::ColorAttribute),
        Attribute::createWithAttributeType(3, 2, QSGGeometry::FloatType, QSGGeometry::UnknownAttribute),
    };
    static const QSGGeometry::AttributeSet set = {4, sizeof(StrokeVertex), attributes};
    return set;
}

const QSGGeometry::AttributeSet &atlasAttributes() {
    static const Attribute attributes[] = {
        Attribute::createWithAttributeType(0, 2, QSGGeometry::FloatType, QSGGeometry::PositionAttribute),
        Attribute::createWithAttributeType(1, 2, QSGGeometry::FloatType, QSGGeometry::TexCoordAttribute),
        Attribute::createWithAttributeType(2, 4, QSGGeometry::UnsignedByteType, QSGGeometry::ColorAttribute),
        Attribute::createWithAttributeType(3, 4, QSGGeometry::UnsignedByteType, QSGGeometry::UnknownAttribute),
    };
    static const QSGGeometry::AttributeSet set = {4, sizeof(AtlasVertex), attributes};
    return set;
}

int CanvasMaterial::compare(const QSGMaterial *other) const {
    auto *o = static_cast<const CanvasMaterial *>(other);
    if (dpr != o->dpr) return dpr < o->dpr ? -1 : 1;
    if (ink != o->ink) return ink.rgba() < o->ink.rgba() ? -1 : 1;
    return 0;
}

QSGMaterialType *DotMaterial::type() const {
    static QSGMaterialType type;
    return &type;
}

QSGMaterialShader *DotMaterial::createShader(QSGRendererInterface::RenderMode) const { return new CanvasShader("dot"); }

QSGMaterialType *StrokeMaterial::type() const {
    static QSGMaterialType type;
    return &type;
}

QSGMaterialShader *StrokeMaterial::createShader(QSGRendererInterface::RenderMode) const { return new CanvasShader("stroke"); }

QSGMaterialType *AtlasMaterial::type() const {
    static QSGMaterialType type;
    return &type;
}

QSGMaterialShader *AtlasMaterial::createShader(QSGRendererInterface::RenderMode) const { return new AtlasShader(); }

int AtlasMaterial::compare(const QSGMaterial *other) const {
    auto *o = static_cast<const AtlasMaterial *>(other);
    if (texture != o->texture) return texture < o->texture ? -1 : 1;
    return CanvasMaterial::compare(other);
}

static_assert(sizeof(DotVertex) == 36);
static_assert(sizeof(StrokeVertex) == 36);
static_assert(sizeof(AtlasVertex) == 24);

} // namespace fw::rendering

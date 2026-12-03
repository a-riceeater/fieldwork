#pragma once
// Printable ASCII (plus a few typographic marks such as "·") rasterized once per font and device pixel ratio: red holds each glyph and green
// its outline (a halo that keeps labels readable over dots and lines). Labels become textured
// quads in one batched node instead of one text item per performer.

#include <QFont>
#include <QImage>
#include <QRectF>
#include <QString>

#include <array>
#include <iterator>

namespace fw::rendering {

class GlyphAtlas {
public:
    /// Characters beyond printable ASCII that labels use: middle dot, en dash, ellipsis, times.
    static constexpr char16_t extras[] = u"·–…×";
    static constexpr int glyphCount = 95 + int(std::size(extras)) - 1;

    struct Glyph {
        QRectF uv;       // normalized texture rectangle
        QRectF quad;     // device-independent pixels relative to the pen at the baseline
        qreal advance = 0;
    };

    /// Rebuilds the image when the font, outline or device pixel ratio changed; returns true if it did.
    bool ensure(const QFont &font, qreal outlineWidth, qreal dpr);

    const QImage &image() const { return image_; }
    const Glyph &glyph(QChar c) const;
    qreal width(const QString &text) const;
    qreal ascent() const { return ascent_; }
    qreal descent() const { return descent_; }
    quint64 generation() const { return generation_; }

private:
    QFont font_;
    qreal outline_ = -1;
    qreal dpr_ = 0;
    qreal ascent_ = 0, descent_ = 0;
    QImage image_;
    std::array<Glyph, glyphCount> glyphs_{};
    quint64 generation_ = 0;
};

} // namespace fw::rendering

#include "GlyphAtlas.hpp"

#include <QFontMetricsF>
#include <QPainter>
#include <QPainterPath>
#include <QPainterPathStroker>

#include <cmath>

namespace fw::rendering {

bool GlyphAtlas::ensure(const QFont &font, qreal outlineWidth, qreal dpr) {
    if (!image_.isNull() && font == font_ && outlineWidth == outline_ && dpr == dpr_) return false;
    font_ = font;
    outline_ = outlineWidth;
    dpr_ = dpr;
    ++generation_;

    // Rasterize at device resolution so text is exact on every monitor.
    QFont deviceFont = font;
    deviceFont.setPixelSize(qMax(1, int(std::lround(font.pixelSize() * dpr))));
    deviceFont.setHintingPreference(QFont::PreferNoHinting);
    const QFontMetricsF metrics(deviceFont);
    const qreal pad = std::ceil(outlineWidth * dpr) + 2;
    const int cellH = int(std::ceil(metrics.ascent() + metrics.descent() + 2 * pad));
    const int columns = 16, rows = (glyphCount + columns - 1) / columns;
    const auto character = [](int i) { return i < 95 ? QChar(32 + i) : QChar(extras[i - 95]); };
    int cellW = 0;
    for (int i = 0; i < glyphCount; ++i) cellW = qMax(cellW, int(std::ceil(metrics.horizontalAdvance(QString(character(i))) + 2 * pad)));

    image_ = QImage(columns * cellW, rows * cellH, QImage::Format_ARGB32_Premultiplied);
    image_.fill(Qt::transparent);
    QPainter painter(&image_);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.setCompositionMode(QPainter::CompositionMode_Plus);
    QPainterPathStroker stroker;
    stroker.setWidth(outlineWidth * 2 * dpr);
    stroker.setJoinStyle(Qt::RoundJoin);

    for (int i = 0; i < glyphCount; ++i) {
        const QChar c = character(i);
        const qreal x = (i % columns) * cellW, y = (i / columns) * cellH;
        const QPointF pen(x + pad, y + pad + metrics.ascent());
        QPainterPath path;
        path.addText(pen, deviceFont, QString(c));
        if (outlineWidth > 0) painter.fillPath(stroker.createStroke(path).united(path), QColor(0, 255, 0, 255));
        painter.fillPath(path, QColor(255, 0, 0, 255));

        Glyph &g = glyphs_[size_t(i)];
        g.uv = QRectF(x / image_.width(), y / image_.height(), qreal(cellW) / image_.width(), qreal(cellH) / image_.height());
        g.quad = QRectF(-pad / dpr, (-pad - metrics.ascent()) / dpr, cellW / dpr, cellH / dpr);
        g.advance = metrics.horizontalAdvance(QString(c)) / dpr; // shaped with the font's features, as the path is
    }
    ascent_ = metrics.ascent() / dpr;
    descent_ = metrics.descent() / dpr;
    return true;
}

const GlyphAtlas::Glyph &GlyphAtlas::glyph(QChar c) const {
    const ushort u = c.unicode();
    if (u >= 32 && u < 127) return glyphs_[u - 32];
    for (int i = 0; i + 1 < int(std::size(extras)); ++i)
        if (extras[i] == u) return glyphs_[size_t(95 + i)];
    return glyphs_['?' - 32];
}

qreal GlyphAtlas::width(const QString &text) const {
    qreal w = 0;
    for (QChar c : text) w += glyph(c).advance;
    return w;
}

} // namespace fw::rendering

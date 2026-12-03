import QtQuick

// A small drawing of a field preset from the catalog: its outline in proportion and its
// checkpoint lines (yard lines, hashes), for the New Show field cards.
Canvas {
    id: thumb
    property var field: null
    property color lineColor: Theme.textSecondary
    property color fillColor: Theme.primary(0.04)
    onFieldChanged: requestPaint()
    onLineColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        if (!field || !field.length || !field.width) return
        const scale = Math.min((width - 2) / field.length, (height - 2) / field.width)
        const w = field.length * scale, h = field.width * scale
        const ox = (width - w) / 2, oy = (height - h) / 2
        ctx.fillStyle = fillColor
        ctx.fillRect(ox, oy, w, h)
        ctx.lineWidth = 1
        for (const c of field.checkpoints || []) {
            ctx.globalAlpha = c.prominence === "major" ? 0.75 : c.prominence === "minor" ? 0.35 : 0.5
            ctx.strokeStyle = lineColor
            ctx.beginPath()
            if (c.axis === "x") {
                const x = Math.round(ox + (c.position + field.length / 2) * scale) + 0.5
                ctx.moveTo(x, oy); ctx.lineTo(x, oy + h)
            } else {
                const y = Math.round(oy + (c.position + field.width / 2) * scale) + 0.5
                if (c.prominence === "hash") {
                    for (let x = ox; x < ox + w; x += 4) { ctx.moveTo(x, y); ctx.lineTo(x + 2, y) }
                } else {
                    ctx.moveTo(ox, y); ctx.lineTo(ox + w, y)
                }
            }
            ctx.stroke()
        }
        ctx.globalAlpha = 1
        ctx.strokeStyle = lineColor
        ctx.strokeRect(ox + 0.5, oy + 0.5, w - 1, h - 1)
    }
}

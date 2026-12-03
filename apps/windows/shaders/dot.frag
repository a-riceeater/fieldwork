#version 440
// Signed-distance symbols with analytic antialiasing, so edges stay crisp at any zoom and DPI.
layout(location = 0) in vec2 vLocal;
layout(location = 1) in vec4 vColor;
layout(location = 2) flat in vec4 vParams;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dpr;
    vec4 ink;
};

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

float box(vec2 p, float halfSize) {
    vec2 d = abs(p) - vec2(halfSize);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Distance in pixels to the symbol's edge; negative inside. y grows downward.
float symbolDistance(int symbol, vec2 p, float r) {
    float stroke = max(1.5 * min(1.0, r / 3.5), r * 0.35) * 0.5;
    if (symbol == 1) // cross
        return min(segment(p, vec2(-r, -r), vec2(r, r)), segment(p, vec2(-r, r), vec2(r, -r))) - stroke;
    if (symbol == 2) // square
        return box(p, 0.9 * r);
    if (symbol == 3) { // triangle, apex toward the back of the field (up)
        vec2 a = vec2(0.0, -r), b = vec2(r, 0.8 * r), c = vec2(-r, 0.8 * r);
        vec2 n1 = normalize(vec2(b.y - a.y, a.x - b.x));
        vec2 n2 = normalize(vec2(c.y - b.y, b.x - c.x));
        vec2 n3 = normalize(vec2(a.y - c.y, c.x - a.x));
        return max(max(dot(p - a, n1), dot(p - b, n2)), dot(p - c, n3));
    }
    if (symbol == 4) // diamond
        return (abs(p.x) + abs(p.y) - r) * 0.70710678;
    if (symbol == 5) // slash
        return segment(p, vec2(-r, r), vec2(r, -r)) - stroke;
    return length(p) - r; // circle
}

void main() {
    int symbol = int(vParams.x + 0.5);
    float r = vParams.y;
    float halo = vParams.z;
    float aa = 0.5 / dpr;
    float d = symbolDistance(symbol, vLocal, r);
    float fill = clamp(0.5 - d * dpr, 0.0, 1.0);

    // Under the symbol: a soft dark halo (grass) or a crisp ink edge (light fields), from params.
    vec4 under = vec4(0.0);
    if (halo > 0.0) {
        float a = 0.7 * (1.0 - smoothstep(0.0, halo, d));
        under = vec4(0.0, 0.0, 0.0, a);
    } else if (halo < 0.0) {
        float a = clamp(0.5 - (d + halo) * dpr, 0.0, 1.0);
        under = vec4(ink.rgb * a, a);
    }
    vec4 color = vec4(vColor.rgb * vColor.a, vColor.a) * fill;
    vec4 result = color + under * (1.0 - color.a);

    if (vParams.w > 0.5) { // selection ring: 2 px wide, 4 px outside the symbol
        float ring = abs(length(vLocal) - (r + 4.0)) - 1.0;
        float a = clamp(0.5 - ring * dpr, 0.0, 1.0) * ink.a;
        result = vec4(ink.rgb * a, a) + result * (1.0 - a);
    }
    fragColor = result * qt_Opacity;
}

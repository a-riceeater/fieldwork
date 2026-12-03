#version 440
// Performer symbols: one quad per performer in item coordinates (device-independent pixels).
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 local;     // pixels from the symbol center
layout(location = 2) in vec4 color;     // straight alpha
layout(location = 3) in vec4 params;    // symbol, radius px, halo px, selected

layout(location = 0) out vec2 vLocal;
layout(location = 1) out vec4 vColor;
layout(location = 2) flat out vec4 vParams;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dpr;
    vec4 ink;
};

void main() {
    vLocal = local;
    vColor = color;
    vParams = params;
    gl_Position = qt_Matrix * vec4(position, 0.0, 1.0);
}

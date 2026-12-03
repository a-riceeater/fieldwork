#version 440
// Antialiased line segments: one quad per segment, expanded on the CPU by the half width + 1 px.
layout(location = 0) in vec2 position;
layout(location = 1) in vec4 segment;   // endpoints a.xy, b.xy in item coordinates
layout(location = 2) in vec4 color;     // straight alpha
layout(location = 3) in vec2 params;    // half width px, dash period px (0 = solid)

layout(location = 0) out vec2 vPosition;
layout(location = 1) flat out vec4 vSegment;
layout(location = 2) out vec4 vColor;
layout(location = 3) flat out vec2 vParams;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dpr;
    vec4 ink;
};

void main() {
    vPosition = position;
    vSegment = segment;
    vColor = color;
    vParams = params;
    gl_Position = qt_Matrix * vec4(position, 0.0, 1.0);
}

#version 440
// Text from a glyph atlas: red holds the glyph, green its outline.
layout(location = 0) in vec2 position;
layout(location = 1) in vec2 uv;
layout(location = 2) in vec4 color;     // fill, straight alpha
layout(location = 3) in vec4 outline;   // outline, straight alpha

layout(location = 0) out vec2 vUv;
layout(location = 1) out vec4 vColor;
layout(location = 2) out vec4 vOutline;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dpr;
    vec4 ink;
};

void main() {
    vUv = uv;
    vColor = color;
    vOutline = outline;
    gl_Position = qt_Matrix * vec4(position, 0.0, 1.0);
}

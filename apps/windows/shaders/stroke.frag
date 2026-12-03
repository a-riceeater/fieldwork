#version 440
layout(location = 0) in vec2 vPosition;
layout(location = 1) flat in vec4 vSegment;
layout(location = 2) in vec4 vColor;
layout(location = 3) flat in vec2 vParams;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float dpr;
    vec4 ink;
};

void main() {
    vec2 a = vSegment.xy, b = vSegment.zw;
    vec2 ba = b - a;
    float len = length(ba);
    vec2 dir = len > 0.0 ? ba / len : vec2(1.0, 0.0);
    float along = dot(vPosition - a, dir);
    float h = clamp(along, 0.0, len);
    float d = length(vPosition - (a + dir * h));
    // Lines thinner than a device pixel fade instead of breaking up.
    float halfWidth = max(vParams.x, 0.5 / dpr);
    float coverage = clamp((halfWidth - d) * dpr + 0.5, 0.0, 1.0) * min(1.0, vParams.x * 2.0 * dpr);
    if (vParams.y > 0.0 && mod(along, vParams.y) > vParams.y * 0.5)
        coverage = 0.0;
    float alpha = vColor.a * coverage * qt_Opacity;
    fragColor = vec4(vColor.rgb * alpha, alpha);
}

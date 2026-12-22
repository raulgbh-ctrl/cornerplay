#version 440
// The window's light on a panel (PanelLight.qml): its edges catch it, its face takes a little of the colour.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lit; float reach; float radius; vec2 size; vec2 light; vec4 glow; };
float box(vec2 p, vec2 s, float r) { vec2 q = abs(p - s * 0.5) - s * 0.5 + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 p = qt_TexCoord0 * size; float d = box(p, size, radius);
    vec2 v = (p - light) / reach; float n = exp(-dot(v, v)), wide = exp(-dot(v, v) * 0.6);
    vec2 o = vec2(box(p + vec2(1, 0), size, radius) - box(p - vec2(1, 0), size, radius), box(p + vec2(0, 1), size, radius) - box(p - vec2(0, 1), size, radius));
    float facing = max(dot(o / max(length(o), 0.001), normalize(light - p + 0.001)), 0.0);
    float rim = smoothstep(-1.8, -0.4, d) * (0.15 + 0.85 * facing) * wide;
    fragColor = vec4(glow.rgb * lit * (n * 0.09 + rim * 0.75), 0.0) * (1.0 - smoothstep(-0.5, 0.5, d)) * qt_Opacity;
}

#version 440
// The window's light on a grid of covers (CoverLight.qml): one rectangle over the whole grid works out
// which cover each pixel is on, so 600 games cost what one does. Colour is added; alpha only darkens.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float lit; float reach; float shade; float radius; float gap; float foot; float columns; float count; float skip;
    vec2 size; vec2 light; vec2 cell; vec2 origin;
    vec4 glow;
};
float box(vec2 p, vec2 s, float r) { vec2 q = abs(p - s * 0.5) - s * 0.5 + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
void main() {
    vec2 px = qt_TexCoord0 * size, g = px - origin, at = floor(g / cell);
    float i = at.y * columns + at.x;
    if (g.y < 0.0 || g.x < 0.0 || at.x >= columns || i >= count || abs(i - skip) < 0.5) { fragColor = vec4(0.0); return; }
    vec2 s = cell - vec2(gap * 2.0, gap + foot), p = g - at * cell - gap;
    float d = box(p, s, radius);
    if (d > 0.5) { fragColor = vec4(0.0); return; }
    float edge = 1.0 - smoothstep(-0.5, 0.5, d);
    vec2 v = (px - light) / reach; float n = exp(-dot(v, v)), wide = exp(-dot(v, v) * 0.55);
    // which way this edge faces, from the same distance a pixel along
    vec2 out_ = vec2(box(p + vec2(1, 0), s, radius) - box(p - vec2(1, 0), s, radius), box(p + vec2(0, 1), s, radius) - box(p - vec2(0, 1), s, radius));
    float facing = max(dot(out_ / max(length(out_), 0.001), normalize(light - px + 0.001)), 0.0);
    float rim = smoothstep(-3.0, -0.4, d) * (0.15 + 0.85 * facing) * wide;
    vec3 add = glow.rgb * lit * (n * 0.10 + rim * 0.95);
    fragColor = vec4(add, shade * lit * (1.0 - n)) * edge * qt_Opacity;
}

#version 440
// The window's light on the page behind the covers: a soft pool, while an achievement lights the room.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lit; float reach; vec2 size; vec2 light; vec4 glow; };
void main() {
    vec2 v = (qt_TexCoord0 * size - light) / (reach * 1.9);
    float a = lit * 0.15 * exp(-dot(v, v));
    a += a * (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * 0.12;
    fragColor = vec4(glow.rgb * a, 0.0) * qt_Opacity;
}

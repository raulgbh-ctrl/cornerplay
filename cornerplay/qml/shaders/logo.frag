#version 440
// A logo too dark for the stage (LogoTitle.qml; lettering.py says which). lift: its letters are dark, so
// what is dark and grey turns light and what has a colour is lit in that colour. gain: only dim, so brighter.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float lift; float gain; };
layout(binding=1) uniform sampler2D source;
void main() {
    vec4 t = texture(source, qt_TexCoord0);
    vec3 c = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    float v = max(c.r, max(c.g, c.b)), s = v > 0.0 ? (v - min(c.r, min(c.g, c.b))) / v : 0.0;
    float hue = smoothstep(0.35, 0.65, s) * smoothstep(0.10, 0.25, v);        // near black has no colour to speak of
    vec3 grey = vec3(max(v, 0.96 - 0.45 * v)), lit = c / max(v, 0.001) * max(v, 0.92);
    vec3 bright = min(c * gain, vec3(1.0)); bright += (1.0 - bright) * 0.12 * step(1.001, gain);
    c = mix(bright, mix(grey, lit, hue), lift);
    fragColor = vec4(c * t.a, t.a) * qt_Opacity;
}

#version 440
// A picture cut to a rounded rectangle (RoundCut.qml). One small program for every cover: a mask
// needed a second texture, and Qt's general effect (MultiEffect), for each of them.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf { mat4 qt_Matrix; float qt_Opacity; float radius; float px; float inset; vec2 size; };
layout(binding=1) uniform sampler2D source;
void main() {
    vec2 q = abs(qt_TexCoord0 * size - size * 0.5) - size * 0.5 + radius;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;   // logical pixels outside the edge
    fragColor = texture(source, qt_TexCoord0) * clamp(0.5 - inset - d * px, 0.0, 1.0) * qt_Opacity;
}

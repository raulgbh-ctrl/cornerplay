#version 440
// A game's name while the game starts: dim, and light goes across it (LaunchCard.qml).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float at;       // how far the light has come, 0 .. 1
    float shape;    // width / height
    vec4 key;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float x = qt_TexCoord0.x + (0.5 - qt_TexCoord0.y) * 0.30 / shape;   // the edge leans a little
    float d = x - mix(-0.25, 1.25, at);
    float lit = smoothstep(0.10, -0.10, d), edge = exp(-d * d * 180.0);
    vec3 dim = mix(vec3(dot(c.rgb, vec3(0.299, 0.587, 0.114))), c.rgb, 0.5) * 0.34;
    vec3 warm = mix(key.rgb, vec3(1.0), 0.55) * c.a;
    fragColor = vec4(mix(dim, c.rgb, lit) + warm * edge * 0.55, c.a) * qt_Opacity;
}

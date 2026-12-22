#version 440
// How a game's name comes up on its stage: once, about a second, in the manner of its world (StageWords.qml).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float way;
    float at;       // 0 .. 1
    vec2 size;      // of the picture, in its own heights: (width / height, 1)
    vec4 key;
};
layout(binding = 1) uniform sampler2D source;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float cloud(vec2 p) { return noise(p) * 0.6 + noise(p * 2.3 + 7.0) * 0.27 + noise(p * 5.1 + 3.0) * 0.13; }
vec4 ink(vec2 p) { return p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0 ? vec4(0.0) : texture(source, p); }
bool is(float n) { return abs(way - n) < 0.5; }
float outBack(float x) { x = clamp(x, 0.0, 1.0) - 1.0; return 1.0 + 2.2 * x * x * x + 1.2 * x * x; }

void main() {
    vec2 p = qt_TexCoord0, q = p * size; float left = 1.0 - at, wide = size.x;
    vec4 c = ink(p);
    if (is(1.0)) {            // burnt in, from below
        float e = at * 1.75 - (1.0 - p.y) * 0.55 - cloud(q * vec2(3.0, 4.0) + vec2(0.0, at * 2.0)) * 0.85;
        c = ink(p + vec2(noise(q * 9.0 + vec2(0.0, at * 12.0)) - 0.5, 0.0) * 0.03 * left);
        vec3 hot = mix(vec3(0.95, 0.22, 0.03), vec3(1.0, 0.86, 0.45), smoothstep(0.02, 0.14, e));
        c.rgb = mix(hot * c.a, c.rgb, smoothstep(0.10, 0.42, e)); c *= smoothstep(0.0, 0.03, e);
    } else if (is(2.0)) {     // frost grows over it
        float f = abs(noise(q * 7.0) - noise(q * 7.0 + 11.0)) + abs(noise(q * 19.0) - 0.5) * 0.5, e = at * 1.55 - f * 0.9 - abs(p.x - 0.5) * 0.45;
        c.rgb = mix(vec3(0.80, 0.94, 1.0) * c.a, c.rgb, smoothstep(0.08, 0.55, e)); c *= smoothstep(0.0, 0.05, e);
    } else if (is(3.0)) {     // one stroke of a brush
        float row = noise(vec2(3.0, q.y * 34.0)) * 0.16 + noise(vec2(q.x * 1.5, q.y * 90.0)) * 0.08, e = at * 1.35 - p.x - row;
        c *= smoothstep(0.0, 0.05, e);
    } else if (is(4.0)) {     // a signal that settles
        float step_ = floor(at * 16.0), row = floor(q.y * 14.0), jump = (hash(vec2(row, step_)) - 0.5) * step(0.45, hash(vec2(row + 5.0, step_))) * left * 0.5, split = 0.03 * left;
        vec4 a = ink(p + vec2(jump + split, 0.0)), b = ink(p + vec2(jump, 0.0)), d = ink(p + vec2(jump - split, 0.0));
        c = vec4(a.r, b.g, d.b, max(b.a, max(a.a, d.a) * 0.6)); c *= step(hash(vec2(step_, 2.0)), at * 2.2 + 0.25);
    } else if (is(5.0)) {     // from big pixels to small ones
        float n = exp2(floor(3.0 + at * 5.0)); vec2 cell = floor(q * n) + 0.5; vec4 big = ink(cell / n / size);
        c = at > 0.9 ? c : big; c *= step(hash(cell), at * 2.4);
    } else if (is(6.0)) {     // it runs down, wet
        float col = noise(vec2(q.x * 9.0, 2.0)) * 0.5 + noise(vec2(q.x * 26.0, 5.0)) * 0.2, e = at * 1.75 - p.y - col;
        c = ink(p + vec2(sin(q.y * 16.0 + at * 9.0), cos(q.x * 12.0 + at * 7.0)) * 0.018 * left * left);
        c.rgb += c.a * 0.55 * exp(-pow((e - 0.06) * 16.0, 2.0)); c *= smoothstep(0.0, 0.025, e);
    } else if (is(7.0)) {     // piece by piece, dropped into place
        float n = floor(max(3.0, wide * 3.0)), col = floor(p.x * n), k = clamp(at * 1.8 - 0.8 * hash(vec2(col, 4.0)), 0.0, 1.0);
        c = ink(p + vec2(0.0, 1.0 - outBack(k))) * step(0.001, k);
    } else if (is(8.0)) {     // turned over like cards
        float n = floor(max(3.0, wide * 2.4)), col = floor(p.x * n), k = clamp(at * 1.7 - 0.7 * col / n, 0.0, 1.0), turn = -cos(k * 3.1416), x = (fract(p.x * n) - 0.5) / max(0.03, turn);
        c = turn > 0.0 && abs(x) <= 0.5 ? ink(vec2((col + 0.5 + x) / n, p.y)) : vec4(0.0); c.rgb *= 0.5 + 0.5 * turn;
    } else if (is(9.0)) {     // forged: it glows, a light runs over it, it cools
        float e = at * 1.7 - 0.35 - p.x * 0.6 + (p.y - 0.5) * 0.15; c.rgb = mix(mix(key.rgb, vec3(1.0, 0.95, 0.8), 0.45) * c.a, c.rgb, smoothstep(0.0, 0.55, e));
        c.rgb += c.a * 0.9 * exp(-pow(e * 8.0, 2.0)); c *= smoothstep(0.0, 0.3, at) * smoothstep(-0.45, 0.0, e);
    } else if (is(10.0)) {    // thrown at you
        float k = 1.0 - pow(1.0 - min(1.0, at * 2.4), 3.0), z = mix(1.9, 1.0, k); vec2 v = (p - 0.5) / z + 0.5; c = vec4(0.0);
        for (int i = 0; i < 6; i++) c += ink(v + vec2(float(i) * 0.035 * (1.0 - k), 0.0)) / 6.0;
        c.rgb += c.a * 0.8 * exp(-pow((at - 0.42) * 9.0, 2.0)); c *= smoothstep(0.0, 0.18, at);
    } else if (is(11.0)) {    // out of the smoke
        vec2 v = (vec2(cloud(q * 3.0 + vec2(at, 0.0)), cloud(q * 3.0 + vec2(9.0, -at))) - 0.5) * 0.16 * left * left; c = vec4(0.0);
        for (int i = 0; i < 5; i++) c += ink(p + v * (0.6 + 0.2 * float(i))) / 5.0; c *= smoothstep(0.0, 0.5, at * 1.5 - cloud(q * 2.0 + vec2(0.0, at)) * 0.9 + 0.1 * at);
    } else if (is(12.0)) {    // it grows from the ground
        float saw = abs(fract((q.x + q.y * 0.6) * 9.0) - 0.5) * 0.14, e = at * 1.55 - (1.0 - p.y) * 0.9 - noise(vec2(q.x * 3.0, 1.0)) * 0.4 - saw;
        c.rgb = mix(mix(key.rgb, vec3(0.45, 0.80, 0.30), 0.5) * c.a, c.rgb, smoothstep(0.02, 0.30, e)); c *= smoothstep(0.0, 0.02, e);
    } else if (is(13.0)) {    // blown together, grain by grain
        float grain = hash(floor(q * 150.0)), k = clamp(at * 1.9 - p.x * 0.45 - grain * 0.45, 0.0, 1.0), f = pow(1.0 - k, 3.0);
        c = ink(p + vec2(f * (0.5 + grain) * 0.5, (noise(q * 5.0 + at * 3.0) - 0.5) * f * 0.35)); c *= smoothstep(0.0, 0.35, k);
    } else if (is(14.0)) {    // chalk, rubbed in with quick strokes
        vec2 v = vec2(q.x + q.y, q.x - q.y); float line_ = floor(v.y * 26.0), e = at * 1.9 - p.x * 0.7 - hash(vec2(line_, 1.0)) * 0.5, dust = smoothstep(0.25, 0.6, noise(q * 120.0));
        c *= smoothstep(0.0, 0.08, e) * mix(dust, 1.0, smoothstep(0.55, 1.0, at)); c.rgb = mix(vec3(c.a) * 0.95, c.rgb, smoothstep(0.45, 1.0, at));
    } else if (is(15.0)) {    // up with the beat, bar by bar
        float n = floor(wide * 9.0), col = floor(p.x * n), k = clamp(at * 1.7 - 0.7 * abs(col / n - 0.5) - 0.2 * hash(vec2(col, 1.0)), 0.0, 1.0), high = outBack(k);
        c = high > 0.02 ? ink(vec2(p.x, 1.0 - (1.0 - p.y) / high)) : vec4(0.0); c.rgb += c.a * key.rgb * 0.6 * (1.0 - k);
    } else if (is(17.0)) {    // drawn first, then filled in
        vec2 e = vec2(0.012 / wide, 0.012); float pen = clamp(abs(ink(p + vec2(e.x, 0.0)).a - ink(p - vec2(e.x, 0.0)).a) + abs(ink(p + vec2(0.0, e.y)).a - ink(p - vec2(0.0, e.y)).a), 0.0, 1.0);
        float go = smoothstep(0.0, 0.05, at * 2.0 - p.x), full = smoothstep(0.0, 0.12, at * 2.2 - 1.05 - (1.0 - p.y)); c = mix(vec4(0.85, 0.94, 1.0, 1.0) * pen * go, c, full);
    } else if (is(18.0)) {    // a blade of light goes across and leaves it there
        float e = at * 1.35 - 0.12 - p.x + (p.y - 0.5) * 0.12; c.rgb = mix(vec3(c.a), c.rgb, smoothstep(0.0, 0.40, e)); c *= smoothstep(-0.005, 0.005, e);
        c += vec4(mix(key.rgb, vec3(1.0), 0.75), 1.0) * smoothstep(0.012, 0.004, abs(e)) * step(at, 0.92) + vec4(key.rgb, 0.5) * exp(-abs(e) * 26.0) * 0.6 * step(at, 0.92);
    } else if (is(19.0)) {    // it drops out of a great speed
        float k = pow(left, 2.5); c = vec4(0.0); for (int i = 0; i < 10; i++) { float z = 1.0 + k * float(i) * 0.35; c += ink((p - 0.5) / vec2(z, 1.0 + (z - 1.0) * 0.15) + 0.5) / 10.0; }
        c.rgb += c.a * vec3(0.7, 0.85, 1.0) * k; c *= smoothstep(0.0, 0.25, at);
    } else if (is(20.0)) {    // sparks that settle into letters
        float cell = hash(floor(q * 46.0)), e = at * 1.7 - p.x * 0.45 - cell * 0.55; vec2 v = fract(q * 46.0) - 0.5; float spark = (1.0 - smoothstep(0.05, 0.34, length(v))) * smoothstep(0.0, 0.12, e) * smoothstep(0.45, 0.15, e);
        float a = ink(p + (vec2(cell, hash(floor(q * 46.0) + 3.0)) - 0.5) * 0.10 * left).a; c = c * smoothstep(0.10, 0.45, e) + vec4(mix(key.rgb, vec3(1.0, 0.95, 0.75), 0.6), 1.0) * spark * max(a, 0.12 * left);
    } else if (is(21.0)) {    // the tape finds its track
        float row = floor(q.y * 60.0), f = floor(at * 22.0), band = exp(-pow((p.y - fract(at * 2.4)) * 7.0, 2.0)), jump = (noise(vec2(row * 0.6, f)) - 0.5) * (0.10 * left + 0.35 * band * left);
        c = vec4(ink(p + vec2(jump + 0.012 * left, 0.0)).r, ink(p + vec2(jump, 0.0)).g, ink(p + vec2(jump - 0.012 * left, 0.0)).b, ink(p + vec2(jump, 0.0)).a); c.rgb *= 1.0 - 0.6 * left * step(0.6, hash(vec2(floor(q.x * 90.0), row) + f)); c *= smoothstep(0.0, 0.25, at);
    } else if (is(22.0)) {    // ink that spreads in the paper
        vec2 g = q * 2.2; float near = 9.0; for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { vec2 o = floor(g) + vec2(float(x), float(y)); near = min(near, length(g - o - vec2(hash(o), hash(o + 9.0))) + 0.35 * hash(o + 4.0)); }
        float e = at * 1.75 - near - 0.45 * noise(q * 13.0) - 0.12; c.rgb = mix(vec3(0.02) * c.a, c.rgb, smoothstep(0.10, 0.55, e)); c *= smoothstep(0.0, 0.03, e);
    } else if (is(23.0)) {    // a sign whose tubes come on one after another
        float n = floor(max(3.0, wide * 1.8)), col = floor(p.x * n), go = at * 1.6 - 0.55 * hash(vec2(col, 2.0)), on = step(0.0, go) * (go < 0.35 ? step(0.45, hash(vec2(col, floor(go * 26.0)))) : 1.0);
        c.rgb = mix(c.rgb, vec3(c.a), 0.7 * on * exp(-max(0.0, go) * 5.0)); c *= 0.10 * smoothstep(0.0, 0.1, at) + 0.90 * on;
    } else if (is(24.0)) {    // torn free by a claw
        float x = q.x + q.y * 0.55, w = 0.42, id = floor(x / w), k = clamp(at * 1.8 - 0.35 * hash(vec2(id, 3.0)) - 0.35 * p.x, 0.0, 1.0), d = abs(fract(x / w) - 0.5) * 2.0 + (noise(vec2(q.y * 11.0, id)) - 0.5) * 0.25, e = k * 1.35 - d;
        c.rgb = mix(vec3(0.55, 0.02, 0.03) * c.a, c.rgb, smoothstep(0.02, 0.35, e)); c *= smoothstep(0.0, 0.03, e);
    } else {                  // splinters that find each other
        vec2 g = q * 4.0, best = vec2(0.0); float near = 9.0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { vec2 o = floor(g) + vec2(float(x), float(y)), m = o + 0.5 + 0.8 * (vec2(hash(o), hash(o + 9.0)) - 0.5); float d = length(g - m); if (d < near) { near = d; best = o; } }
        float k = clamp(at * 1.5 - 0.5 * hash(best + 4.0), 0.0, 1.0), f = pow(1.0 - k, 3.0); c = ink(p + (vec2(hash(best + 1.0), hash(best + 2.0)) - 0.5) * f * 0.9); c.rgb += c.a * 0.5 * f; c *= smoothstep(0.0, 0.3, k);
    }
    c.rgb = min(c.rgb, vec3(c.a));
    fragColor = mix(c, texture(source, p), smoothstep(0.94, 1.0, at)) * qt_Opacity;
}

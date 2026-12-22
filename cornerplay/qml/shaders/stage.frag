#version 440
// The stage (LiveArt.qml): one picture as a layered space, and the way it opens. Once it is open only
// the light moves, with the pointer (look).
// depthMap: red how near, green what moves.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float amount; float dive; float lit; float fog; float occlude; float scrimSide; float scrim; float typed;
    float reveal; float mode; float wide; float px; float low; float gain; float moves; float seed; float entry;
    vec2 look; vec2 aim; vec2 span; vec2 anchor;
    vec4 key; vec4 rim; vec4 deep;
};
layout(binding=1) uniform sampler2D art;
layout(binding=2) uniform sampler2D depthMap;
layout(binding=3) uniform sampler2D typeLayer;
layout(binding=5) uniform sampler2D props;    // three more shapes that belong to it, side by side
layout(binding=4) uniform sampler2D emblem;   // the game's own (identity.py); moves < 0: it has none
// The art; one under a pale haze gets its contrast back (stage.washed).
vec4 far_(vec2 p, float lod) { vec4 v = textureLod(art, p, lod); return gain > 1.0 ? vec4(clamp((v.rgb - low) * gain + 0.04, 0.0, 1.0), v.a) : v; }   // the same out of focus
vec4 pic(vec2 p) { vec4 v = texture(art, p); return gain > 1.0 ? vec4(clamp((v.rgb - low) * gain + 0.04, 0.0, 1.0), v.a) : v; }
float mov(vec2 p) { return texture(depthMap, clamp(p, 0.004, 0.996)).g; }
float dep(vec2 p) { return texture(depthMap, clamp(p, 0.004, 0.996)).r; }
// mode: its world (LiveArt.qml); 200 more for pixel art, whose sparks are pixels too.
bool is(float m) { return abs(mod(mode, 100.0) - m) < 0.5; }
bool by(float m) { return abs(entry - m) < 0.5; }   // the way in, which need not be the world's own: games of one world open differently
// A line w thick (in heights of the picture) at distance d, its edges one pixel soft.
float line(float d, float w) { return 1.0 - smoothstep(w * 0.5 - px * 0.5, w * 0.5 + px * 0.5 + 0.0001, abs(d)); }
float hash(vec2 p) { p = fract(p * vec2(0.1031, 0.1130)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x); }
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float own(float k) { return hash(vec2(seed * 0.137 + k, k * 3.71 + 1.0)); }   // this game's own number k, 0..1: no two games do a thing the same way
float cloud(vec2 p) { return noise(p) * 0.5 + noise(p * 2.03 + 7.1) * 0.27 + noise(p * 4.1 + 3.7) * 0.15 + noise(p * 8.3) * 0.08; }
float puff_(vec2 p) { return abs(noise(p) * 2.0 - 1.0); }
float billow(vec2 p) { vec2 q = mat2(0.8, 0.6, -0.6, 0.8) * p; return 0.10 + 0.42 * cloud(p * 0.8) + 0.62 * (puff_(p * 1.1) * 0.40 + puff_(q * 2.3 + 5.0) * 0.30 + puff_(p * 4.7 + 9.0) * 0.18 + puff_(q * 9.5) * 0.12); }   // rounder: steam, clouds, dust
vec2 turned(vec2 v, float a) { return vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)); }
// A leaf or a petal of half-length z, tumbling.
float leaf(vec2 v, float a, float z) { v = turned(v, a); v.y *= 1.0 + 0.6 * sin(a * 2.7); return length(vec2(v.x, abs(v.y) + z * 0.75)) - z * 1.25; }
float slab(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r; }
float fill(float d) { return 1.0 - smoothstep(-px, px, d); }
// The emblem, z from its middle to its edge; soft: how blurred. In a world of blocks it is made of them.
float mark(vec2 v, float z, float soft) {
    vec2 u = v / (z * 2.0) + 0.5; bool built = mode >= 200.0 || is(63.0); float lod = max(0.0, log2(128.0 * px / max(z, 0.001))) + soft;
    if (built) { float n_ = is(63.0) ? 20.0 : 28.0; u = (floor(u * n_) + 0.5) / n_; lod = max(3.2, soft); }
    float a = textureLod(emblem, clamp(u, 0.0, 1.0), lod).a; if (built && soft < 2.9) a = step(0.30, a);
    vec2 e = 0.5 - abs(v / (z * 2.0)); return a * smoothstep(0.0, 0.02 + 0.03 * soft, min(e.x, e.y));   // no edge of the picture shows in the glow
}
// One of its other shapes (k 1..3), or the emblem (0).
float prop(vec2 v, float z, float soft, float k) {
    if (k < 0.5) return mark(v, z, soft);
    vec2 u = v / (z * 2.0) + 0.5; float lod = max(0.0, log2(128.0 * px / max(z, 0.001))) + soft; bool built = mode >= 200.0 || is(63.0); if (built) { u = (floor(u * 24.0) + 0.5) / 24.0; lod = max(2.6, soft); }
    vec2 e = 0.5 - abs(v / (z * 2.0)); if (min(e.x, e.y) <= 0.0) return 0.0;
    float a = textureLod(props, vec2((clamp(u.x, 0.01, 0.99) + k - 1.0) / 3.0, clamp(u.y, 0.0, 1.0)), min(lod, 4.0)).a; if (built && soft < 2.9) a = step(0.30, a); return a * smoothstep(0.0, 0.03 + 0.02 * soft, min(e.x, e.y));
}
float glow(vec2 v, float k) { return exp(-dot(v, v) * k); }
// A bat with its wings out to z.
float bat(vec2 v, float z, float flap) {
    v /= z; float x = abs(v.x); v.y += x * (0.45 * flap - 0.10); float top = -0.30 * sin(min(x, 1.0) * 2.6), low_ = 0.10 - 0.16 * abs(sin(x * 7.8)) * step(0.16, x) + 0.05 * step(x, 0.10);
    float ears = max(abs(abs(v.x) - 0.06) - 0.035, abs(v.y + 0.14) - 0.09); return min(max(max(top - v.y, v.y - low_), x - 1.0), ears) * z * 0.6;
}
// The sphere a creature is caught in, r large, rolled by a: rgb and how much of it is there.
vec4 sphere(vec2 v, float r, float a, float beat) {
    float q = length(v) / r; if (q > 1.0 + 3.0 * px / r) return vec4(0.0);
    vec2 u = turned(v / r, a); float z = sqrt(max(0.0, 1.0 - min(q, 1.0) * min(q, 1.0))); vec2 s = u * (1.0 + 0.25 * (1.0 - z));
    float core = abs(s.x) * 1.15 + abs(s.y), groove = 9.0;
    groove = min(groove, abs(s.y - 0.10 + 0.22 * s.x * s.x)); if (s.y < 0.0) groove = min(groove, abs(s.x)); else groove = min(groove, abs(abs(s.x) - 0.42 * s.y - 0.05 * s.y * s.y));
    groove = core < 0.46 ? abs(core - 0.40) : groove; float soft = px / r + 0.012;
    vec3 n = vec3(v / r, z); float lamp = max(0.0, dot(n, normalize(vec3(-0.45, -0.65, 0.62)))), edge_ = pow(1.0 - z, 2.5);
    vec3 shell = mix(vec3(0.05, 0.22, 0.38), vec3(0.32, 0.78, 0.94), lamp) + vec3(0.9, 1.0, 1.0) * pow(lamp, 22.0) * 0.85 + vec3(0.25, 0.80, 0.95) * edge_ * 0.6;
    shell = mix(shell, vec3(0.62, 0.97, 1.0) * (0.75 + 0.5 * beat), 1.0 - smoothstep(0.040, 0.040 + soft, groove));
    shell = mix(shell, mix(vec3(0.75, 0.96, 1.0), vec3(1.0), beat), 1.0 - smoothstep(0.31, 0.31 + soft, core)); return vec4(shell, 1.0 - smoothstep(1.0 - px / r, 1.0 + px / r, q));
}
// What flies out as it opens, seen from the middle of the emblem, go 0..1: kind 0 sparks, 1 dust and snow, 2 petals and
// paper, 3 bubbles, 4 pixels, 5 stars. Three rings of them, the nearer the larger and the faster; one in each slice.
vec4 burst(vec2 v, float go, float kind) {
    vec4 sum = vec4(0.0); float seen = smoothstep(0.0, 0.08, go) * (1.0 - smoothstep(0.50, 1.0, go)), out_ = 1.0 - pow(1.0 - go, 2.4);
    float sinks = kind < 0.5 ? -0.16 : kind < 1.5 ? 0.10 : kind < 2.5 ? 0.20 : kind < 3.5 ? -0.22 : 0.05;
    vec3 warm = mix(key.rgb, vec3(1.0, 0.86, 0.62), 0.45), pale = mix(key.rgb, vec3(1.0), 0.70);
    for (int j = 0; j < 3; j++) {
        float k = float(j), n = 26.0 - 6.0 * k; vec2 w = turned(v - vec2(0.0, sinks * go * go), own(20.0 + k) * 6.28 + (own(23.0) - 0.5) * 0.9 * out_);
        float q = length(w), an = (atan(w.y, w.x) / 6.2832 + 0.5) * n, id = floor(an), h1 = hash(vec2(id + 57.0 * k, seed + 1.0)), h2 = hash(vec2(id + 57.0 * k, seed + 2.0)), h3 = hash(vec2(id + 57.0 * k, seed + 3.0));
        float at = 0.06 + (0.22 + 0.95 * h1) * (0.75 + 0.45 * k) * out_, room = 3.1416 * max(q, 0.001) / n;         // half a slice wide, here
        vec2 u = vec2(q - at, (fract(an) - 0.5 - (h2 - 0.5) * 0.4) * room * 2.0); float z = min((0.0045 + 0.0075 * h3) * (1.0 + 0.55 * k), room * 0.55), turn_ = h2 * 6.28 + go * (4.0 + 5.0 * h3);
        float blink = 0.65 + 0.35 * sin(go * 30.0 * (0.5 + h3) + h1 * 6.28), lit_ = seen * step(0.18, h3);
        if (kind < 0.5) { float tail = u.x < 0.0 ? 9.0 - 6.0 * go : 1.3; sum.rgb += mix(warm, vec3(1.0, 0.95, 0.85), h1 * 0.6) * lit_ * blink * exp(-dot(u / vec2(z * tail, z * 0.55), u / vec2(z * tail, z * 0.55))) * 1.3; }
        else if (kind < 1.5) sum.rgb += pale * lit_ * 0.75 * exp(-dot(u, u) / (z * z) * (k > 1.5 ? 0.7 : 1.4));
        else if (kind < 2.5) { float a_ = fill(leaf(u, turn_, z * 1.25)) * lit_; vec3 tint = mix(key.rgb, h1 < 0.5 ? vec3(1.0, 0.97, 0.92) : rim.rgb, 0.25 + 0.45 * h2) * (0.70 + 0.45 * abs(cos(turn_ * 1.3))); sum = mix(sum, vec4(tint, 1.0), a_); }
        else if (kind < 3.5) { float o = length(u); z *= 1.3; sum.rgb += pale * lit_ * (0.70 * line(o - z, 0.0022) + 0.10 * step(o, z) + 0.8 * (1.0 - smoothstep(0.0, z * 0.30, length(u + z * 0.4)))); }
        else if (kind < 4.5) { vec2 b = abs(turned(u, -(an / n) * 6.2832)); float a_ = step(max(b.x, b.y), z * 0.95) * lit_; sum = mix(sum, vec4(mix(key.rgb, vec3(1.0), h1 * 0.65) * (0.6 + 0.6 * blink), 1.0), a_); }
        else { vec2 b = abs(turned(u, 0.4)); z *= 1.5; sum.rgb += mix(pale, vec3(1.0), 0.4) * lit_ * blink * (exp(-dot(u, u) / (z * z * 0.10)) + 0.9 * exp(-(b.x / z * 1.1 + b.y / z * 14.0)) + 0.9 * exp(-(b.y / z * 1.1 + b.x / z * 14.0))); }
    }
    return sum;
}
void main() {
    vec2 tc = qt_TexCoord0;
    vec2 at_ = tc * vec2(wide, 1.0);                                  // in heights of the picture
    float from = scrimSide > 0.0 ? 1.0 - tc.x : tc.x;                 // 0 on the words' side
    float cut = from + (tc.y - 0.5) * 0.25 / wide * (scrimSide > 0.0 ? -1.0 : 1.0);
    float piece = 0.0;      // shards: which piece of the picture this is
    if (by(4.0)) piece = cut < 0.42 ? 0.0 : cut - 0.02 * (tc.y - 0.5) < 0.49 ? 1.0 : cut + 0.05 * (tc.y - 0.5) < 0.63 ? 2.0 : cut - 0.04 * (tc.y - 0.5) < 0.88 ? 3.0 : 4.0;
    // The camera draws back as the picture opens: near things faster than far ones. Near things lean a little as the light moves.
    vec2 base = anchor + (tc - 0.5) * span, p = base;
    for (int i = 0; i < 7; i++) p = mix(p, aim + (base - aim) / (1.0 + dive * (0.55 + mov(p) * 0.25)) - look * amount * (mov(p) - 0.35), 0.7);
    p = clamp(p, 0.001, 0.999);
    float d = dep(p);
    vec3 c = pic(p).rgb;
    float l = dot(c, vec3(.299, .587, .114));
    c = mix(c, mix(deep.rgb, c, 0.35 + 0.65 * d), fog);
    // The light comes round to the front as it opens, over the shapes in the depth map; then it is where the pointer is.
    vec2 lamp = look + vec2(own(15.0) < 0.5 ? 1.7 : -1.7, -0.7) * (1.0 - reveal) * (1.0 - reveal);
    vec2 e = vec2(0.012, 0.024);
    float facing = dot(vec2(dep(p + vec2(e.x, 0)) - dep(p - vec2(e.x, 0)), dep(p + vec2(0, e.y)) - dep(p - vec2(0, e.y))), -lamp);
    vec2 away = (tc - 0.5 - lamp * 0.42) * vec2(1.5, 1.0);
    float fall = exp(-dot(away, away) * 4.5);
    c += lit * (rim.rgb * max(facing, 0.0) * 1.6 * (0.25 + l) + key.rgb * fall * (0.05 + l * 0.45) * (0.35 + d));
    c *= 1.0 - lit * 0.35 * clamp(-facing, 0.0, 1.0) - lit * 0.16 * (1.0 - fall);
    // and once it is open a wave of light rolls through it, from the back to the front
    if (reveal < 1.0) {
        float at = mix(-0.35, 1.35, smoothstep(0.42, 0.98, reveal)), wave = exp(-pow((d - at) * 6.0, 2.0));
        c += mix(key.rgb, vec3(1.0), 0.45) * wave * (0.10 + 0.75 * l) * smoothstep(0.40, 0.55, reveal) * smoothstep(1.0, 0.88, reveal);
    }
    // the big title stands between the subject and the background
    if (typed > 0.0) { vec4 t = texture(typeLayer, tc + look * amount * 0.12) * typed; c = mix(c, t.rgb / max(t.a, 0.001), t.a * (1.0 - occlude * smoothstep(0.42, 0.6, d))); }
    vec2 hub = 0.5 + (aim - anchor) / span, h = (tc - hub) * vec2(wide, 1.0);   // where the subject is; from there, in heights
    // room for the words
    float side = scrimSide == 0.0 ? 0.0 : smoothstep(0.62, 0.0, scrimSide < 0.0 ? tc.x : 1.0 - tc.x);
    float under_ = smoothstep(0.45, 1.0, tc.y);
    c = mix(c, deep.rgb, clamp(side * 0.86 + under_ * (scrimSide == 0.0 ? 0.92 : 0.55), 0.0, 0.94) * scrim);
    // the way in, one for each style
    float a = 1.0;
    vec3 scene = c; vec2 hub_ = hub, at0 = at_;
    if (reveal < 1.0) {
        if (own(1.0) < 0.5) { tc.x = 1.0 - tc.x; at_.x = wide - at_.x; hub.x = 1.0 - hub.x; h.x = -h.x; from = 1.0 - from; }   // half of the games come in from the other side
        if (by(0.0)) {          // slash: a cut runs across, its edge in the game's colour
            float x = (scrimSide > 0.0 ? 1.0 - tc.x : tc.x) + (tc.y - 0.5) * 0.25 / wide * (scrimSide > 0.0 ? -1.0 : 1.0);
            float at = reveal * 1.4 - 0.2;
            a = smoothstep(at, at - 0.004, x);
            c = mix(c, key.rgb, smoothstep(at - 0.05 * (1.0 - reveal) - 0.012, at - 0.05 * (1.0 - reveal) - 0.008, x));
        } else if (by(1.0)) {   // hush: light blooms out of the subject
            float r = length((tc - 0.5 - (aim - anchor) / span) * vec2(wide, 1.0)) / (wide + 0.6);
            a = smoothstep(reveal * 1.6, reveal * 1.6 - 0.6, r);
            c += key.rgb * (1.0 - reveal) * 0.55 * a;
        } else if (by(2.0)) {   // monolith: two doors
            float x = abs(tc.x - 0.5) * 2.0;
            a = smoothstep(reveal, reveal - 0.003, x);
            c = mix(c, key.rgb, smoothstep(reveal - 0.012, reveal - 0.009, x) * (1.0 - reveal));
            c *= 0.35 + 0.65 * reveal;
        } else if (by(4.0)) {      // the pieces come from above and below in turn
            float t = clamp(reveal * 1.8 - piece * 0.2, 0.0, 1.0);
            a = step(mod(piece, 2.0) < 0.5 ? tc.y : 1.0 - tc.y, t * t * (3.0 - 2.0 * t));
            c = mix(key.rgb, c, smoothstep(0.0, 0.5, t));
        } else if (by(9.0)) {      // tile after tile, each growing into its place
            vec2 g = floor(at_ / 0.25), q = abs(fract(at_ / 0.25) - 0.5);
            float t_ = clamp(reveal * 1.9 - from * 0.55 - hash(g) * 0.35, 0.0, 1.0);
            a = step(max(q.x, q.y), t_ * 0.5) * step(0.001, t_);
        } else if (by(5.0)) {      // a scan runs out from the subject; the picture sets, cell by cell
            float z = 0.026; vec2 id = floor(at_ / z), mid = (id + 0.5) * z - hub * vec2(wide, 1.0); float at = pow(reveal, 1.5) * (wide + 0.55), q = length(mid) + 0.16 * hash(id) * (1.0 - reveal), r = length(h), an = atan(h.y, h.x) / 6.2832, k = clamp((at - q) / 0.10, 0.0, 1.0); vec2 v = abs(fract(at_ / z) - 0.5);
            vec3 ink = mix(key.rgb, vec3(0.72, 0.95, 1.0), 0.5); float rings = line(r - at, 0.0035) + 0.7 * line(r - at - 0.035, 0.0025) * step(0.45, fract(an * 9.0 + reveal * 2.0)) + 0.5 * line(r - at - 0.060, 0.010) * step(0.86, fract(an * 40.0 - reveal * 3.0)); rings *= smoothstep(1.0, 0.75, reveal);
            float in_ = step(0.001, k) * step(max(v.x, v.y), 0.16 + 0.36 * k); vec3 night = scene * vec3(0.10, 0.15, 0.20) + ink * 0.10 * line(0.5 - max(v.x, v.y), 0.05); c = mix(night, mix(ink * (0.35 + l), c, smoothstep(0.2, 1.0, k)), in_) + ink * rings; a = smoothstep(0.0, 0.14, reveal);
        } else if (by(11.0)) {     // a blow lands, and the picture bursts out of it
            float r = length(h), an = atan(h.y, h.x) / 6.2832 + 0.5, n = 13.0 + floor(own(4.0) * 8.0), cell = floor(an * n), tooth = 1.0 - abs(fract(an * n) - 0.5) * 2.0, at = (0.10 * smoothstep(0.0, 0.12, reveal) + pow(max(0.0, reveal - 0.12) / 0.88, 1.7) * (wide + 0.5)) * (0.72 + tooth * (0.35 + 0.45 * hash(vec2(cell, 2.0 + seed)))), e_ = r - at; float seen = 1.0 - smoothstep(0.55, 0.95, reveal);
            float ray_ = noise(vec2(an * 130.0, 3.0)), lines = smoothstep(0.60, 0.60 + max(0.04, 1.5 * px * 130.0 / max(r, 0.02) * 0.16), ray_) * smoothstep(0.02, 0.35, e_) * smoothstep(0.0, 0.1, reveal); vec3 hot = mix(key.rgb, vec3(1.0, 0.95, 0.75), 0.35); vec3 out_c = scene * 0.10 + hot * lines * 0.55 * (0.5 + 0.5 * hash(vec2(floor(an * 130.0), floor(reveal * 18.0))));
            float s_ = clamp(fwidth(e_), px, 0.03); c = mix(out_c, c + hot * 0.9 * exp(-reveal * 7.0), 1.0 - smoothstep(-s_, s_, e_)); c = mix(c, hot, seen * smoothstep(-s_, s_, e_) * (1.0 - smoothstep(0.026 - s_, 0.026 + s_, e_))); c = mix(c, vec3(1.0, 0.98, 0.92), seen * smoothstep(-0.016 - s_, -0.016 + s_, e_) * (1.0 - smoothstep(-s_, s_, e_))); a = smoothstep(0.0, 0.08, reveal);
        } else if (false) {
            float r = length(h) / (wide + 0.4), at = reveal * 1.15;
            a = 1.0 - smoothstep(at - 0.004, at, r);
            c = mix(c, key.rgb, smoothstep(at - 0.05 * (1.0 - reveal) - 0.006, at - 0.05 * (1.0 - reveal), r));
        } else if (by(7.0)) {      // the bars part
            float e = abs(tc.y - 0.5) * 2.0;
            a = smoothstep(reveal, reveal - 0.003, e);
            c = mix(c, key.rgb, smoothstep(reveal - 0.014, reveal - 0.010, e) * (1.0 - reveal));
        } else if (by(8.0)) {      // dots that grow until they are the picture
            vec2 g = mat2(0.7071, -0.7071, 0.7071, 0.7071) * at_ / 0.05;
            float size = clamp((reveal * 1.9 - from * 0.9) * 0.9, 0.0, 0.9);
            a = 1.0 - smoothstep(size - px / 0.05, size, length(fract(g) - 0.5) + 0.02);
            c = mix(key.rgb, c, smoothstep(0.35, 0.8, size));
        } else if (by(10.0)) {     // the blind opens
            float slat = abs(fract((at_.y + at_.x * (scrimSide > 0.0 ? 0.22 : -0.22)) / 0.105) - 0.5) * 2.0;
            a = smoothstep(1.0 - reveal * 1.1 - 0.05, 1.0 - reveal * 1.1, slat);
        } else if (by(12.0)) {     // it comes out of the dark in patches
            a = smoothstep(0.0, 0.25, reveal * 1.3 - cloud(seed * 0.7 + at_ * 3.2) - length(h) * 0.05);
        } else if (by(13.0)) {     // rows that switch on
            a = step(hash(vec2(floor(tc.y * 46.0), floor(reveal * 9.0))), reveal * 1.25);
            c += vec3(0.0, 0.5, 0.55) * (1.0 - reveal) * a;
        } else if (by(14.0)) {     // blocks that switch on
            a = step(hash(floor(at_ / 0.060) + 5.0) * 0.6 + from * 0.4, reveal * 1.05);
        } else if (by(15.0)) {     // it rushes in
            float at = reveal * 1.3 + (hash(vec2(floor(tc.y * 40.0), 2.0)) - 0.5) * 0.35 * (1.0 - reveal);
            a = step(from, at);
            c = mix(c, key.rgb, smoothstep(at - 0.05, at, from) * (1.0 - reveal));
        } else if (by(6.0)) {      // a page of a book is turned, its emblem printed on it
            float k = smoothstep(0.10, 1.0, reveal), R = 0.17, lean = 0.10 * (at_.y - 0.5) * sin(k * 3.1416), f = (wide + 0.30) * (1.0 - k) - 0.02 + lean, x = at_.x - f; a = smoothstep(0.0, 0.10, reveal);
            vec3 paper = mix(vec3(0.80, 0.70, 0.52), key.rgb, 0.10) * (0.80 + 0.12 * cloud(seed * 0.7 + at_ * 7.0) + 0.08 * noise(at_ * vec2(220.0, 90.0))) * 0.86; vec2 q = min(at_, vec2(wide, 1.0) - at_); float rim_ = min(q.x, q.y); vec3 ink = mix(vec3(0.20, 0.11, 0.06), deep.rgb, 0.25);
            float print_ = max(line(rim_ - 0.050, 0.0045), 0.7 * line(rim_ - 0.064, 0.0020)); print_ = max(print_, 0.85 * line(length(q - 0.052) - 0.030, 0.0030)); vec2 m_ = at0 - vec2(0.5 * wide, 0.5); print_ = max(print_, moves < 0.0 ? 0.0 : 0.88 * mark(m_, 0.19, 0.0)); print_ = max(print_, 0.8 * line(length(m_) - 0.27, 0.0035)); print_ = max(print_, 0.7 * line(length(m_) - 0.285, 0.0016));
            for (int i = 0; i < 4; i++) { float n = float(i); vec2 w = m_ - vec2((mod(n, 2.0) < 0.5 ? -1.0 : 1.0) * (0.42 + 0.04 * wide), n < 1.5 ? -0.20 : 0.20); print_ = max(print_, moves < 0.0 ? 0.0 : 0.70 * prop(w, 0.062, 0.0, mod(n, 3.0) + 1.0)); }
            vec3 page = mix(paper, ink, print_ * (0.75 + 0.2 * noise(at_ * 150.0))) * (1.0 - 0.45 * smoothstep(0.30, 0.0, -x - R)); float u = clamp(-x / R, 0.0, 1.0); vec3 under = paper * (0.42 + 0.85 * sin(u * 2.6 + 0.25));
            c *= 1.0 - 0.72 * exp(-max(0.0, x) * 8.0) * smoothstep(1.0, 0.9, reveal); c = mix(c, x < -R ? page : under, fill(x));
        } else if (by(16.0)) {     // a map is unfolded, fold by fold
            float n = 3.0 + floor(own(4.0) * 2.0), w_ = wide * 0.5 / n, x = abs(at_.x - wide * 0.5), id = floor(x / w_); float k = clamp(reveal * 2.3 - 0.22 - id * 0.40, 0.0, 1.0), open_ = sin(k * 1.5708), u = fract(x / w_) / max(open_, 0.001); a = smoothstep(0.0, 0.10, reveal) * (id < 0.5 ? 1.0 : step(0.001, k)) * step(fract(x / w_), max(open_, 0.001));
            u = min(u, 1.0); vec3 paper = vec3(0.80, 0.69, 0.48) * (0.82 + 0.25 * cloud(seed * 0.7 + at_ * 5.0)); float land = cloud(vec2(at_.x, at_.y) * 2.6 + seed), coast = line(land - 0.50, 0.012) + 0.5 * line(land - 0.56, 0.006) + 0.35 * line(land - 0.62, 0.005), grid_ = 0.35 * max(line((fract(at_.x / 0.16) - 0.5) * 0.16, 0.0016), line((fract(at_.y / 0.16) - 0.5) * 0.16, 0.0016)); paper = mix(paper, vec3(0.30, 0.17, 0.09), clamp(coast + grid_, 0.0, 1.0) * 0.8);
            float draw_ = smoothstep(0.0, 0.5, reveal * 2.0 - 0.75 - 0.25 * id / n - 0.35 * cloud(seed * 0.7 + at_ * 4.0)); c = mix(paper, c, draw_); float side_ = mod(id, 2.0) < 0.5 ? 1.0 : -1.0; c *= 1.0 - (1.0 - open_) * (0.45 + 0.25 * side_) - 0.22 * exp(-max(0.0, min(u, 1.0 - u)) * w_ * 60.0) * (1.0 - smoothstep(0.75, 1.0, reveal));
        } else if (by(17.0)) {     // wet colour runs into the paper, drop by drop
            float best = -9.0; for (int i = 0; i < 11; i++) { float n = float(i); vec2 p = vec2((hash(vec2(n, 41.0 + seed)) * 1.1 - 0.05) * wide, hash(vec2(n, 42.0 + seed))); float go = max(0.0, reveal * 1.25 - 0.045 * n - 0.03); best = max(best, 1.15 * sqrt(go) * (0.35 + 0.30 * hash(vec2(n, 43.0))) * (0.5 + 1.1 * go) - length(at_ - p)); }
            float wet = best + 0.10 * (cloud(seed * 0.7 + at_ * 7.0) - 0.5) + 0.03 * (noise(at_ * 38.0) - 0.5) + smoothstep(0.80, 1.0, reveal); vec3 paper = vec3(0.90, 0.87, 0.80) * (0.60 + 0.07 * noise(at_ * 190.0)); a = smoothstep(0.0, 0.12, reveal);
            float edge_ = exp(-abs(wet - 0.012) * 55.0) * smoothstep(1.0, 0.8, reveal); c = mix(mix(paper, c * 1.15 + 0.05, 0.75), c, smoothstep(0.05, 0.30, wet)); c = mix(paper, c, smoothstep(-0.006, 0.010, wet)); c *= 1.0 - 0.50 * edge_ * step(-0.004, wet);
        } else if (by(18.0)) {     // an old poster is torn off it
            float go = max(0.0, reveal * 1.9 - 0.18 - 0.75 * tc.y), gap = go * go * wide * 0.75, rip = at_.x - hub.x * wide - 0.10 * (noise(vec2(at_.y * 5.0, seed)) - 0.5) - 0.022 * (noise(vec2(at_.y * 34.0, seed + 3.0)) - 0.5) - 0.006 * noise(vec2(at_.y * 160.0, 1.0)), e_ = abs(rip) - gap, fibre = 0.014 + 0.012 * noise(vec2(at_.y * 60.0, 5.0 + sign(rip)));
            vec2 q = min(at_, vec2(wide, 1.0) - at_); vec3 paper = vec3(0.60, 0.47, 0.30) * (0.70 + 0.35 * cloud(seed * 0.7 + at_ * 4.0) + 0.10 * noise(at_ * vec2(60.0, 200.0))); paper = mix(paper, vec3(0.17, 0.09, 0.05), 0.8 * max(line(min(q.x, q.y) - 0.055, 0.007), line(min(q.x, q.y) - 0.072, 0.003))); vec2 nail = q - 0.03; paper = mix(paper, vec3(0.08), fill(length(nail) - 0.008)); a = smoothstep(0.0, 0.10, reveal);
            c *= 1.0 - 0.65 * exp(min(0.0, e_) * 14.0) * smoothstep(1.0, 0.8, reveal); c = mix(c, vec3(0.88, 0.82, 0.70) * (0.8 + 0.25 * noise(at_ * 180.0)), step(0.0, e_) * step(0.001, go)); c = mix(c, paper, step(fibre * step(0.001, go), e_));
        } else if (false) {   // ink that spreads over paper
            float at = reveal * 1.5 - 0.25 - cloud(seed * 0.7 + at_ * 4.0) * 0.25;
            a = smoothstep(at + 0.02, at - 0.02, from) ;
            c = mix(c, key.rgb * 0.8, smoothstep(at - 0.05, at, from) * (1.0 - reveal) * 0.8);
        } else if (by(19.0)) {     // the ice on it melts away from the middle
            float at = reveal * 1.5 - length(h) / (wide * 0.62) * 0.75 - cloud(seed * 0.7 + at_ * 5.0) * 0.40 + 0.12;
            a = smoothstep(-0.16, -0.12, at);
            vec3 rime = vec3(0.70, 0.86, 1.0) * (0.40 + 0.25 * cloud(seed * 0.7 + at_ * 9.0) + 0.55 * pow(1.0 - abs(noise(at_ * vec2(30.0, 26.0) + cloud(seed * 0.7 + at_ * 8.0) * 6.0) - 0.5) * 2.0, 4.0)); a = smoothstep(0.0, 0.10, reveal); c = mix(rime, c, smoothstep(-0.12, 0.12, at)); c += vec3(0.8, 0.95, 1.0) * 0.5 * exp(-abs(at) * 26.0) * (1.0 - reveal);
        } else if (by(20.0)) {     // it goes under
            float at = reveal * 1.16 - 0.06 + (0.018 * sin(at_.x * 7.0 + reveal * 9.0) + 0.010 * sin(at_.x * 17.0 - reveal * 14.0)) * (1.0 - reveal * 0.5);
            float under = smoothstep(1.0 - at - px, 1.0 - at + px, tc.y); a = smoothstep(0.0, 0.14, reveal); vec3 night = scene * vec3(0.16, 0.24, 0.30) + vec3(0.01, 0.03, 0.05); float deep_ = clamp(tc.y - 1.0 + at, 0.0, 1.0);
            c = mix(night, mix(c, c * vec3(0.55, 0.95, 1.0) + vec3(0.0, 0.05, 0.06), (1.0 - reveal) * 0.8), under); c += vec3(0.6, 1.0, 1.0) * (line(tc.y - 1.0 + at, 0.008) + 0.35 * under * exp(-deep_ * 16.0) + 0.5 * under * exp(-deep_ * 5.0) * smoothstep(0.55, 0.9, noise(vec2(at_.x * 26.0 + 3.0 * sin(at_.y * 20.0), at_.y * 30.0 + reveal * 22.0)))) * (1.0 - reveal);
        } else if (by(21.0)) {     // the wind blows the sand off it
            float at = reveal * 1.7 - (1.0 - from) * 0.75 - cloud(vec2(at_.x * 2.0 - reveal * 3.0, at_.y * 18.0)) * 0.75;
            a = smoothstep(-0.05, 0.05, at); c = mix(vec3(0.88, 0.66, 0.40), c, smoothstep(0.0, 0.30, at));
        } else if (by(22.0)) {     // strokes of a wide brush, one after the other
            float row = floor(tc.y * 6.0), dir = mod(row, 2.0) < 0.5 ? tc.x : 1.0 - tc.x;
            float at = reveal * 2.1 - row * 0.15 - dir - noise(vec2(at_.x * 3.0, at_.y * 70.0)) * 0.12;
            a = smoothstep(0.0, 0.015, at); c = mix(vec3(0.03, 0.025, 0.03), c, smoothstep(0.02, 0.22, at));
        } else if (by(23.0)) {     // an iris of iron plates
            float n = 8.0, a_ = atan(h.y, h.x) + reveal * 1.4, k = 6.2832 / n; a_ = mod(a_, k) - k * 0.5;
            float e_ = length(h) * cos(a_ - 0.25) - reveal * reveal * (wide + 0.5);
            float leaf_ = floor(mod(atan(h.y, h.x) + reveal * 1.4, 6.2832) / k); vec3 iron = mix(vec3(0.15, 0.125, 0.11), vec3(0.30, 0.20, 0.12), 0.5 * hash(vec2(leaf_, seed))) * (0.65 + 0.5 * noise(vec2(e_ * 60.0, leaf_ * 7.0)) + 0.6 * smoothstep(-0.4, 0.4, sin(a_ * 1.0 + leaf_ * 0.8))); iron *= 1.0 - 0.6 * smoothstep(0.03, 0.0, k * 0.5 - abs(a_)); iron = mix(iron, vec3(0.80, 0.55, 0.28), max(line(e_ - 0.012, 0.006), fill(length(vec2(e_ - 0.055, mod(a_ * length(h), 0.09) - 0.045)) - 0.0065) * 0.7)); iron += vec3(1.0, 0.72, 0.35) * 0.5 * exp(-max(0.0, e_) * 16.0) * (1.0 - reveal); a = smoothstep(0.0, 0.08, reveal); c *= 1.0 - 0.6 * exp(min(0.0, e_) * 18.0) * (1.0 - reveal); c = mix(c, iron, 1.0 - fill(e_));
        } else if (by(24.0)) {     // somebody lights a lantern
            float glow = smoothstep(0.0, 0.25, reveal) * (0.75 + 0.25 * noise(vec2(reveal * 22.0, 1.0)));
            a = smoothstep(0.0, 0.35, reveal * 1.5 * (wide * 0.5 + 0.6) * glow - length(h)); c *= 0.35 + 0.65 * reveal; c += vec3(1.0, 0.55, 0.18) * (1.0 - reveal) * 0.35 * a;
        } else if (by(25.0)) {     // light comes down on it
            float at = reveal * 1.45 - tc.y - 0.12 * noise(vec2(at_.x * 6.0, 1.0));
            a = smoothstep(0.0, 0.35, at); c += vec3(1.0, 0.86, 0.55) * (1.0 - reveal) * 1.1 * (1.0 - smoothstep(0.0, 0.5, at)) * a;
        } else if (by(26.0)) {     // a door opens: a slit of light that widens
            float x = (tc.x - hub.x) * wide, w_ = pow(reveal, 1.9) * (wide + 0.12), e_ = abs(x) - w_, turn_ = 1.0 - 0.62 * sin(min(1.0, reveal * 1.3) * 1.5708), u = max(0.0, e_) / turn_, y = 0.5 + (tc.y - 0.5) * (1.0 + 0.16 * (1.0 - turn_) * (0.6 - u)); a = smoothstep(0.0, 0.10, reveal);
            vec2 cell_ = vec2(mod(u, 0.62) - 0.31, y < 0.56 ? y - 0.30 : y - 0.80), half_ = vec2(0.215, y < 0.56 ? 0.205 : 0.145); vec2 q = abs(cell_) - half_; float box = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
            vec3 wood = mix(vec3(0.085, 0.060, 0.055), vec3(0.150, 0.100, 0.080), noise(vec2(u * 46.0 + 2.0 * noise(vec2(u * 6.0, y * 2.0)), y * 3.0))); float groove = line(box, 0.007) + 0.7 * line(box + 0.030, 0.004), lift = smoothstep(0.030, 0.0, abs(box + 0.015)) * (q.x > q.y ? -sign(cell_.x) : -sign(cell_.y) * 0.8);
            wood *= 1.0 - 0.7 * groove; wood += vec3(0.16, 0.18, 0.24) * max(0.0, lift) * 0.35; vec3 moon_ = vec3(0.62, 0.76, 1.0); wood += moon_ * (0.42 * exp(-max(0.0, e_) * 16.0) + 0.05 * exp(-max(0.0, e_) * 3.0)) * (1.0 - 0.6 * reveal);
            float knob = length(vec2(u - 0.055, y - 0.54)) - 0.019; wood = mix(wood, mix(vec3(0.45, 0.33, 0.16), vec3(1.0, 0.92, 0.70), smoothstep(0.012, -0.018, knob + 0.35 * (y - 0.54))), fill(knob)); c = mix(c, moon_ * (0.25 + l), 0.65 * (1.0 - smoothstep(0.0, 0.75, reveal))) * (1.0 - 0.6 * exp(min(0.0, e_) * 14.0) * (1.0 - reveal)); c = mix(c, wood, 1.0 - fill(e_));
        } else if (by(27.0)) {     // a flare
            a = smoothstep(0.0, 0.10, reveal); vec2 at = vec2(wide * (0.30 + 0.40 * own(4.0)) + 0.16 * reveal, 0.02 + 0.30 * reveal + 0.012 * sin(reveal * 26.0)), v = at_ - at; float r = length(v), burn_ = smoothstep(0.04, 0.16, reveal) * (0.86 + 0.14 * noise(vec2(reveal * 46.0, 3.0))), day = smoothstep(0.55, 1.0, reveal);
            vec3 hot = vec3(1.0, 0.62, 0.36); float lit_ = burn_ * exp(-r * r * (3.4 - 3.0 * smoothstep(0.15, 0.75, reveal))); c = mix(scene * vec3(0.05, 0.07, 0.11) + scene * hot * lit_ * 1.5 + hot * lit_ * 0.10 * cloud(seed * 0.7 + at_ * 3.0 + vec2(-reveal, reveal * 2.0)), scene, day);
            float smoke = exp(-pow((v.x + 0.35 * v.y * v.y + 0.03 * (noise(vec2(at_.y * 9.0, reveal * 5.0)) - 0.5)) * (26.0 + 30.0 * v.y), 2.0)) * smoothstep(0.0, -0.05, v.y); c += (hot * 0.35 * smoke + hot * glow(v, 26.0) * 1.1 + vec3(1.0, 0.95, 0.85) * glow(v, 240.0) * 1.6) * burn_ * (1.0 - day);
        } else if (by(28.0)) {     // it burns through
            float at = reveal * 1.35 - cloud(seed * 0.7 + at_ * 3.6) * 0.95 - length(h) * 0.12 + 0.05;
            a = smoothstep(0.0, 0.006, at); c = mix(vec3(1.0, 0.45, 0.10) * 1.3, c, smoothstep(0.0, 0.035, at)); c *= mix(0.25 + 0.75 * smoothstep(0.02, 0.14, at), 1.0, reveal);
        } else if (by(29.0)) {     // the sun comes up between the trees
            vec2 v = turned(at_ - vec2(hub.x * wide, -0.25), 0.35); float beam = noise(vec2(v.x * 5.0 / (0.5 + max(0.0, v.y)), seed)) * 0.7 + noise(vec2(v.x * 14.0 / (0.5 + max(0.0, v.y)), seed + 3.0)) * 0.3;
            float at = reveal * 1.9 - 0.45 * length(h) / wide - 0.40 * tc.y - 0.45 * (1.0 - beam); a = smoothstep(0.0, 0.10, reveal);
            c = mix(scene * vec3(0.05, 0.07, 0.06), c, smoothstep(0.0, 0.65, at)); c += vec3(1.0, 0.90, 0.58) * 0.55 * beam * beam * smoothstep(0.0, 0.40, at) * (1.0 - reveal) * smoothstep(1.2, 0.0, tc.y);
        } else if (by(30.0)) {     // a wiper clears the window
            vec2 v = vec2(tc.x - 0.5, 1.15 - tc.y) * vec2(wide, 1.0); float a_ = atan(v.y, v.x) / 3.1416, at = reveal * 1.25 - 0.10;
            vec3 wet = vec3(0.0); vec2 bend = vec2(0.0); float shine_ = 0.0;
            for (int i = 0; i < 3; i++) { float n = float(i), z = 0.030 + 0.034 * n; vec2 q = at_ / z + n * 7.3, g = floor(q), f = fract(q) - 0.5 - (vec2(hash(g + n), hash(g + 5.0 + n)) - 0.5) * 0.45; f.y *= 0.82; float r = 0.13 + 0.16 * hash(g + 9.0 + n), drop = smoothstep(r, r - 0.06, length(f)) * step(0.42 + 0.12 * n, hash(g + 3.0 + n)); bend = mix(bend, -f * 0.55, drop); shine_ = max(shine_ * (1.0 - drop), drop * (0.35 + 1.3 * smoothstep(0.10, 0.0, length(f + r * 0.38)) + 0.5 * smoothstep(0.0, r, f.y))); }
            for (int i = 0; i < 8; i++) { float n = float(i) * 0.7854, k = mod(float(i), 2.0) * 0.5 + 0.5; wet += far_(clamp(base + (vec2(cos(n) / wide, sin(n)) * 0.034 * k * (shine_ > 0.0 ? 0.2 : 1.0) + bend) * span, 0.002, 0.998), shine_ > 0.0 ? 2.0 : 4.0).rgb / 8.0; }
            wet = wet * mix(vec3(0.32, 0.38, 0.46), vec3(0.62, 0.70, 0.80), min(1.0, shine_ * 2.0)) + vec3(0.55, 0.68, 0.80) * 0.16 * shine_;
            a = smoothstep(0.0, 0.10, reveal); c = mix(c, wet, smoothstep(at, at + 0.003, a_)); c = mix(c, vec3(0.03), line(a_ - at, 0.012) * (1.0 - reveal)); c += vec3(0.5, 0.7, 0.9) * 0.25 * (1.0 - reveal) * smoothstep(0.10, 0.0, at - a_) * step(a_, at);
        } else if (by(31.0)) {     // the flash, then the wave
            float far = length((tc - vec2(hub.x, 0.8)) * vec2(wide, 1.0)), at = reveal * reveal * (wide + 0.6); a = smoothstep(0.0, 0.08, reveal);
            c = mix(vec3(1.0, 0.98, 0.80), c, smoothstep(0.10, 0.75, reveal) * mix(0.55, 1.0, step(far, at))); c += vec3(1.0, 0.85, 0.45) * exp(-pow((far - at) * 13.0, 2.0)) * (1.0 - reveal);
        } else if (by(32.0)) {     // sheets of cut paper fall away, one after the other
            float col = floor(at_.x / 0.16), at = clamp(reveal * 1.9 - 0.75 * hash(vec2(col, 3.0)), 0.0, 1.0), e_ = tc.y - (1.0 - at * at) * 1.12 + 0.055 * abs(sin(at_.x / 0.16 * 9.42)); float hue = mod(col, 5.0);
            vec3 paper = hue < 0.5 ? vec3(0.95, 0.16, 0.50) : hue < 1.5 ? vec3(0.10, 0.72, 0.74) : hue < 2.5 ? vec3(1.0, 0.72, 0.10) : hue < 3.5 ? vec3(0.62, 0.22, 0.74) : vec3(0.98, 0.42, 0.12);
            float hole = step(length(fract(at_ / 0.08) - 0.5), 0.20); a = smoothstep(0.0, 0.10, reveal * 2.0 - 0.3 * hash(vec2(col, 5.0))); c = mix(c, paper * 0.85, (1.0 - step(0.0, e_)) * (1.0 - hole));
        } else if (by(33.0)) {     // a wave comes over the rail and runs off
            float at = reveal * 1.75 - 0.10 - from * 0.75 + 0.10 * (tc.y - 0.5) - 0.045 * sin(at_.y * 7.0 + reveal * 5.0) - 0.05 * cloud(vec2(at_.x * 3.0, at_.y * 5.0)), lace = noise(vec2(at_.x * 7.0 - reveal * 9.0, at_.y * 26.0)) * 0.6 + noise(vec2(at_.x * 18.0 - reveal * 16.0, at_.y * 60.0)) * 0.4;
            a = smoothstep(0.0, 0.012, at - 0.02 * lace); vec3 sea = mix(vec3(0.02, 0.13, 0.16), vec3(0.08, 0.38, 0.40), smoothstep(0.25, 0.0, at) * (0.5 + 0.5 * lace));
            sea = mix(sea, vec3(0.86, 0.95, 0.93), max(smoothstep(0.075, 0.0, at - 0.05 * lace), 0.75 * smoothstep(0.58, 0.80, lace) * smoothstep(0.42, 0.10, at))); c = mix(sea, c, smoothstep(0.14, 0.42, at + 0.14 * (lace - 0.5)));
        } else if (by(34.0)) {     // the lights sweep over it
            float at = reveal * 1.6 - tc.y * 0.55 - 0.45 * noise(vec2(at_.x * 4.0 + reveal * 2.0, 3.0)); a = smoothstep(0.0, 0.20, at); c += mix(vec3(0.10, 0.95, 0.52), vec3(0.45, 0.25, 0.90), tc.y) * (1.0 - smoothstep(0.05, 0.60, at)) * a * (1.0 - reveal) * 1.3;
        } else if (by(35.0)) {     // fire climbs, and leaves it standing
            float at = reveal * 1.9 - (1.0 - tc.y) * 0.85 - cloud(vec2(at_.x * 4.0, at_.y * 3.0 + reveal * 3.0)) * 0.80; float lick = noise(vec2(at_.x * 15.0, at_.y * 8.0 + reveal * 14.0)); a = smoothstep(0.0, 0.03, at); c = mix(mix(vec3(0.55, 0.05, 0.01), mix(vec3(1.0, 0.36, 0.05), vec3(1.0, 0.80, 0.34), lick), smoothstep(0.0, 0.10, at)), c, smoothstep(0.06, 0.26, at + 0.10 * (lick - 0.5)));
        } else if (by(36.0)) {     // the mist lifts
            float puff = billow(vec2(at_.x * 1.5 - reveal * 0.5 + seed, at_.y * 2.2 + reveal * 0.6)), at = reveal * 2.1 - 0.55 * length(h) / wide - 0.85 * puff - 0.25 * tc.y; a = smoothstep(0.0, 0.14, reveal);
            vec3 mist = mix(deep.rgb, vec3(0.46, 0.56, 0.48), 0.45) * (0.45 + 0.65 * puff); c = mix(mix(mist, scene, 0.10), c, smoothstep(0.0, 0.75, at));
        } else if (by(37.0)) {     // photographs are laid down until they are the picture
            vec2 size = vec2(0.30, 0.25), g = floor(at_ / size), q = abs(fract(at_ / size) - 0.5) * size; float at = clamp((reveal * 1.6 - hash(g + 3.0) * 0.6 - from * 0.35) * 5.0, 0.0, 1.0); a = step(0.02, at); float white = step(min(size.x * 0.5 - q.x, size.y * 0.5 - q.y), 0.010 * (1.0 - smoothstep(0.75, 1.0, reveal)));
            c = mix(c, vec3(0.90, 0.87, 0.80), white * step(reveal, 0.995)); c += (1.0 - at) * vec3(1.0, 0.96, 0.88);
        } else if (by(38.0)) {     // dealt, card by card, and turned over
            vec2 size = vec2(0.215, 0.334), g = floor(at_ / size), v = (fract(at_ / size) - 0.5) * size; float at = clamp((reveal * 1.8 - (g.x * 0.09 + g.y * 0.16) * 1.1) * 2.2, 0.0, 1.0), turn_ = cos(at * 3.1416); v.x /= max(0.02, abs(turn_)); float round_ = 0.016 * (1.0 - smoothstep(0.8, 1.0, reveal)), e_ = slab(v, size * 0.5 - 0.0015 * step(reveal, 0.98), round_);
            a = step(0.001, at) * fill(e_); vec2 q = abs(fract(vec2(v.x + v.y, v.x - v.y) / 0.040) - 0.5); if (turn_ > 0.0) c = mix(mix(key.rgb * 0.8, deep.rgb, step(0.34, max(q.x, q.y))), vec3(0.95, 0.93, 0.88), step(-0.013, e_)); c *= 0.55 + 0.45 * abs(turn_);
        } else if (by(39.0)) {     // the sun comes up
            float far = length((tc - vec2(hub.x, 1.15)) * vec2(wide, 1.0)), at = reveal * (wide * 0.7 + 1.0); a = smoothstep(at, at - 0.25, far); c = mix(c, c * 0.4 + vec3(1.0, 0.66, 0.26) * (0.30 + l), (1.0 - reveal) * 0.9); c += vec3(1.0, 0.80, 0.40) * exp(-pow((far - at + 0.12) * 7.0, 2.0)) * (1.0 - reveal) * 0.8 * a;
        } else if (by(40.0)) {     // the lid comes off, and the steam clears
            float at = reveal * 1.7 - 0.55 * tc.y - (0.35 * billow(vec2(at_.x * 2.6, at_.y * 2.6 + reveal * 2.0)) + 0.65 * cloud(vec2(at_.x * 2.6, at_.y * 2.6 + reveal * 2.0))) * 0.95; a = smoothstep(0.0, 0.12, reveal); c = mix(vec3(0.95, 0.92, 0.87), c, smoothstep(-0.15, 0.35, at + reveal * 0.25));
        } else if (by(41.0)) {     // it is built, brick on brick
            vec2 size = vec2(0.16, 0.088); float row = floor((1.0 - at_.y) / size.y), col = floor(at_.x / size.x + mod(row, 2.0) * 0.5), at = clamp((reveal * 1.75 - row * size.y * 0.85 - hash(vec2(col, row)) * 0.32) * 5.0, 0.0, 1.0); a = step(0.001, at); float hue = floor(hash(vec2(row, col * 3.0)) * 4.0); vec3 plastic = hue < 0.5 ? vec3(0.84, 0.10, 0.10) : hue < 1.5 ? vec3(0.98, 0.78, 0.08) : hue < 2.5 ? vec3(0.06, 0.36, 0.76) : vec3(0.10, 0.60, 0.24);
            vec2 v = vec2(fract(at_.x / size.x + mod(row, 2.0) * 0.5) - 0.5, fract((1.0 - at_.y) / size.y) - 0.5) * size; float stud = length(vec2(abs(v.x) - 0.040, v.y)) - 0.018; plastic *= 0.85 + 0.25 * line(stud, 0.004) + 0.10 * step(stud, 0.0) - 0.35 * step(size.y * 0.5 - 0.002, abs(v.y)) - 0.35 * step(size.x * 0.5 - 0.002, abs(v.x)); c = mix(plastic, c, smoothstep(0.35, 1.0, at));
        } else if (by(42.0)) {     // wiped off the board with a wet cloth
            float row = floor(tc.y * 5.0), dir = mod(row, 2.0) < 0.5 ? tc.x : 1.0 - tc.x, at = reveal * 2.0 - row * 0.17 - dir * 0.95 + 0.03 * sin(at_.y * 60.0); a = smoothstep(0.0, 0.15, reveal); vec3 board = vec3(0.045, 0.115, 0.085) + 0.16 * cloud(seed * 0.7 + at_ * vec2(2.0, 9.0)); c = mix(board, c, smoothstep(0.0, 0.10, at));
        } else if (by(43.0)) {     // it rises with the bars
            float col = floor(at_.x / 0.060), at = reveal * 1.5 - 0.5 * (1.0 - reveal) * noise(vec2(col * 0.9, reveal * 7.0)) - (1.0 - tc.y); a = step(0.0, at) * max(step(abs(fract(at_.x / 0.060) - 0.5), 0.40), smoothstep(0.75, 0.95, reveal)); c = mix(c, key.rgb * 1.1, smoothstep(0.05, 0.0, at) * (1.0 - reveal));
        } else if (by(44.0)) {     // an eye opens
            float x = (tc.x - 0.5) * 2.0, lids = reveal * reveal * 1.25 * (1.0 + 0.9 * reveal - x * x * (1.0 - 0.65 * reveal)), e_ = abs(tc.y - 0.5) * 2.0 - lids; a = 1.0 - smoothstep(-0.02, 0.0, e_); c = mix(c * vec3(0.5, 0.9, 0.6), c, smoothstep(0.4, 1.0, reveal)); c *= smoothstep(0.0, -0.35 * (1.05 - reveal), e_);
        } else if (by(45.0)) {     // the circle is drawn, and opens
            float q = length((tc - hub) * vec2(wide, 1.0)), at = reveal * reveal * (wide + 0.4), an = fract(atan(tc.y - hub.y, (tc.x - hub.x) * wide) / 6.2832 + reveal * 1.3); vec3 light = mix(vec3(1.0, 0.80, 0.42), key.rgb, 0.4); a = 1.0 - smoothstep(at, at + 0.004, q); float seen = smoothstep(0.0, 0.10, reveal) * (1.0 - reveal);
            c += light * (1.3 * line(q - at, 0.010) + 0.7 * exp(-abs(q - at) * 18.0)) * seen; float spark = step(0.90, hash(floor(vec2(an * 90.0, q * 40.0 - reveal * 30.0)))) * exp(-abs(q - at) * 9.0) * seen; float ring = line(q - at - 0.05, 0.004) * step(0.3, fract(an * 24.0)); c = mix(c, light, (1.0 - a) * (ring + spark)); a = max(a, (ring + spark + exp(-abs(q - at) * 18.0) * 0.6) * seen);
        } else if (by(46.0)) {     // the gate goes up
            float n_ = 0.088 + 0.070 * own(20.0);
            float up = 1.0 - (1.0 - reveal) * (1.0 - reveal), y = at_.y + up * 1.12; vec2 q = abs(fract(vec2(at_.x / n_, y / n_)) - 0.5) * n_; float iron = min((n_ * 0.5) - q.x, (n_ * 0.5) - q.y) - (0.0075 + 0.0060 * own(21.0)), tip = 1.12 - 0.055 * (1.0 - abs(fract(at_.x / n_) - 0.5) * 2.0) * 0.0 - y; float in_ = step(0.0, tip + 0.06 * smoothstep(0.012, 0.0, (n_ * 0.5) - q.x)); a = smoothstep(0.0, 0.18, reveal); c *= 0.35 + 0.65 * reveal; vec3 metal = (own(22.0) < 0.4 ? vec3(0.085, 0.080, 0.085) : own(22.0) < 0.7 ? vec3(0.17, 0.085, 0.045) : vec3(0.15, 0.115, 0.055)) * (0.8 + 0.6 * noise(at_ * 70.0)) + 0.16 * line(iron + 0.004, 0.003); c = mix(c, metal, in_ * fill(iron)); 
        } else if (by(47.0)) {     // the doors of the church
            float open_ = reveal * reveal * (wide * 0.5 + 0.12), x = abs(at_.x - wide * 0.5), q = x - open_; a = smoothstep(0.0, 0.06, reveal); float n_ = 0.070 + 0.070 * own(20.0), rail = own(21.0) < 0.4 ? abs(abs(at_.y - 0.5) - 0.28) : own(21.0) < 0.7 ? abs(abs(at_.y - 0.5) - 0.40) : min(abs(abs(at_.y - 0.5) - 0.36), abs(at_.y - 0.5)); vec2 cut_ = vec2(q * sign(at_.x - wide * 0.5), at_.y - 0.5); float board = line((fract(q / n_) - 0.5) * n_, 0.0040), band = step(rail, 0.012 + 0.014 * own(23.0)), carved = moves < 0.0 ? 0.0 : mark(cut_, 0.27, 0.6), lip = moves < 0.0 ? 0.0 : carved - mark(cut_ + vec2(0.004, 0.006), 0.27, 0.6), stud = fill(length(vec2((fract(q / 0.047) - 0.5) * 0.047, rail)) - 0.008); float kind_ = own(22.0); vec3 wood = (kind_ < 0.25 ? vec3(0.115, 0.070, 0.042) : kind_ < 0.45 ? vec3(0.090, 0.085, 0.080) : kind_ < 0.65 ? vec3(0.130, 0.040, 0.030) : kind_ < 0.82 ? vec3(0.045, 0.070, 0.058) : vec3(0.055, 0.050, 0.075)) * (0.65 + 0.7 * noise(vec2(q * 90.0, at_.y * 5.0))) * (1.0 - 0.6 * board); wood = wood * (1.0 - 0.55 * carved) + vec3(0.30, 0.24, 0.16) * max(0.0, -lip) + vec3(0.02) * carved; wood = mix(wood, vec3(0.06, 0.06, 0.065) + 0.12 * stud, band * (1.0 - carved)); wood += vec3(1.0, 0.88, 0.62) * exp(-max(0.0, q) * 26.0) * 0.55; c += vec3(1.0, 0.92, 0.72) * 0.7 * (1.0 - reveal) * (1.0 - reveal); c = mix(c, wood, fill(-q));
        } else if (by(48.0)) {     // the scroll is unrolled
            float open_ = (1.0 - pow(1.0 - reveal, 2.4)) * (wide * 0.5 + 0.09), x = abs(at_.x - wide * 0.5), q = x - open_; a = fill(q - 0.045); vec3 paper = vec3(0.86, 0.78, 0.60) * (0.92 + 0.12 * noise(at_ * 60.0)); c = mix(mix(paper, c, smoothstep(0.02, 0.22, reveal * (1.0 + 0.3 * wide) - x * 0.6 - 0.12 * cloud(seed * 0.7 + at_ * 5.0))), c, smoothstep(0.7, 1.0, reveal)); float roll = clamp(q / 0.045, 0.0, 1.0); c = mix(c, (abs(at_.y - 0.5) > 0.455 ? vec3(0.80, 0.58, 0.20) : vec3(0.60, 0.08, 0.06)) * (0.35 + 0.95 * sin(roll * 3.1416)), step(0.0, q));
        } else if (by(49.0)) {     // out of hyperspace
            vec2 v = (tc - hub) * vec2(wide, 1.0); float q = length(v), an = atan(v.y, v.x), lane = floor(an * 34.0), n = hash(vec2(lane, 3.0)), run_ = fract(n * 5.0 + 1.0 / max(q, 0.05) * 0.12 + reveal * 2.4), streak = smoothstep(0.55, 1.0, run_) * smoothstep(0.5, 0.1, abs(fract(an * 34.0) - 0.5)) * step(0.35, n) * smoothstep(0.02, 0.3, q); float k = smoothstep(0.45, 0.85, reveal); vec3 far = vec3(0.012, 0.016, 0.040) + mix(vec3(0.62, 0.78, 1.0), key.rgb, 0.3) * streak * 1.5; a = smoothstep(0.0, 0.12, reveal); c = mix(far, c, k) + vec3(0.85, 0.93, 1.0) * exp(-pow((reveal - 0.55) * 11.0, 2.0)) * (0.35 + 0.9 * exp(-q * 2.5));
        } else if (by(50.0)) {     // the dust of a landing
            float q = length((tc - vec2(hub.x, 0.9)) * vec2(wide * 0.8, 1.2)), puff = billow(vec2(at_.x * 2.6 - (at_.x - hub.x * wide) * reveal * 1.4, at_.y * 3.0 - reveal)), at = reveal * 2.1 - q * 0.75 - puff * 0.75; a = smoothstep(0.0, 0.14, reveal); c = mix(vec3(0.72, 0.38, 0.22) * (0.5 + 0.9 * puff), c, smoothstep(-0.05, 0.40, at)); c += vec3(1.0, 0.72, 0.35) * exp(-q * 4.0) * (1.0 - reveal) * (1.0 - reveal);
        } else if (by(51.0)) {     // the wipe everybody knows, with a blade for its edge
            float at = reveal * (wide + 0.5) - 0.2 - (scrimSide > 0.0 ? wide - at_.x : at_.x) - (at_.y - 0.5) * 0.25; a = smoothstep(-0.006, 0.006, at); float e_ = abs(at), seen = smoothstep(1.0, 0.92, reveal); vec3 col = mix(vec3(0.18, 0.50, 1.0), key.rgb, 0.15); c += col * (exp(-e_ * 40.0) + 0.5 * exp(-e_ * 9.0)) * seen; c = mix(c, vec3(1.0), smoothstep(0.010, 0.004, e_) * seen); a = max(a, seen * exp(-e_ * 26.0));
        } else if (by(52.0)) {     // the hatch turns open
            vec2 v = turned((tc - 0.5) * vec2(wide, 1.0), (1.0 - reveal) * 1.5); float an = atan(v.y, v.x), seg = 6.2832 / 6.0, k = mod(an, seg) - seg * 0.5, q = length(v) * cos(k), at = reveal * reveal * (wide * 0.62 + 0.2); vec2 b = turned(v, floor(an / seg) * -seg); a = smoothstep(0.0, 0.05, reveal); vec3 steel = vec3(0.17, 0.19, 0.21) * (0.75 + 0.35 * noise(vec2(length(v) * 90.0, floor(an / seg)))) + 0.10 * line(b.y - 0.02, 0.004); steel *= 0.75 + 0.35 * hash(vec2(floor(an / seg), 2.0)); steel = mix(steel, mix(vec3(0.05), vec3(0.92, 0.70, 0.10), step(0.5, fract(k * length(v) / 0.05 + q * 4.0))), step(q - at, 0.030)); steel += vec3(1.0, 0.2, 0.08) * 0.25 * exp(-(q - at) * 7.0); c = mix(c, steel, fill(at - q));
        } else if (by(53.0)) {     // the shutter is thrown up
            float up = 1.0 - pow(1.0 - reveal, 2.0) + 0.012 * sin(reveal * 60.0) * (1.0 - reveal), y = at_.y + up * 1.08, s_ = fract(y / 0.048); a = smoothstep(0.0, 0.06, reveal); vec3 tin = vec3(0.30, 0.31, 0.34) * (0.45 + 0.75 * sin(s_ * 3.1416)) * (0.9 + 0.15 * noise(vec2(at_.x * 5.0, floor(y / 0.048)))); tin += (vec3(1.0, 0.06, 0.08) * step(fract(reveal * 4.0), 0.5) * exp(-at_.x * 1.4) + vec3(0.06, 0.2, 1.0) * step(0.5, fract(reveal * 4.0)) * exp(-(wide - at_.x) * 1.4)) * 0.45; tin = mix(tin, vec3(0.05), step(1.045, y)); c = mix(c, tin, step(y, 1.08));
        } else if (by(54.0)) {     // panel by panel
            float x = at_.x + (at_.y - 0.5) * -0.22, w_ = wide / 4.0, id = floor(x / w_), k = clamp(reveal * 1.9 - 0.30 * mod(id + 8.0, 4.0), 0.0, 1.0), go = 1.0 - pow(1.0 - k, 3.0), y = mod(id + 8.0, 2.0) < 0.5 ? at_.y : 1.0 - at_.y; a = step(1.0 - go, y) * step(0.001, k); float gutter = min(fract(x / w_), 1.0 - fract(x / w_)) * w_; c = mix(c, vec3(0.97), step(gutter, 0.013 * (1.0 - smoothstep(0.75, 1.0, reveal)))); c = mix(c, vec3(0.03), step(abs(gutter - 0.016), 0.003) * (1.0 - smoothstep(0.75, 1.0, reveal))); c += (1.0 - go) * 0.5;
        } else if (by(55.0)) {     // lines first, then it is there
            vec2 e = vec2(px * 1.6 / wide, px * 1.6); vec2 at = base; vec3 lm = vec3(0.299, 0.587, 0.114); float gx = dot(pic(at + vec2(e.x, 0.0) * span).rgb - pic(at - vec2(e.x, 0.0) * span).rgb, lm), gy = dot(pic(at + vec2(0.0, e.y) * span).rgb - pic(at - vec2(0.0, e.y) * span).rgb, lm), pen = smoothstep(0.025, 0.14, length(vec2(gx, gy))); float g_ = max(line((fract(at_.x / 0.056) - 0.5) * 0.056, 0.0015), line((fract(at_.y / 0.056) - 0.5) * 0.056, 0.0015)) * 0.20;
            float drawn_ = smoothstep(0.0, 0.10, reveal * 2.2 - from - 0.10 * hash(floor(at_ / 0.056))), solid = smoothstep(0.0, 0.25, reveal * 2.3 - 0.95 - (1.0 - tc.y) * 0.9); a = smoothstep(0.0, 0.10, reveal); c = mix(mix(vec3(0.035, 0.145, 0.36), key.rgb * 0.3, 0.2) + g_ + vec3(0.80, 0.90, 1.0) * pen * drawn_, c, solid);
        } else if (by(56.0)) {     // torn open, with nails
            float x = at_.x - hub.x * wide * 0.4 + (at_.y - 0.5) * 0.35, w_ = 0.17, id = floor(x / w_), k = clamp(reveal * 1.8 - 0.10 * abs(id - 1.0) - 0.2 * tc.y, 0.0, 1.0), q = abs(fract(x / w_) - 0.5) * w_, open_ = w_ * 0.53 * k * k * (0.55 + 0.9 * sin(min(1.0, tc.y * 0.9 + 0.1) * 3.1416) + k) + 0.010 * (noise(vec2(at_.y * 34.0, id)) - 0.5) * step(0.01, k); a = fill(q - open_); c = mix(c, vec3(0.42, 0.01, 0.015), smoothstep(0.016, 0.0, open_ - q) * (1.0 - smoothstep(0.7, 0.95, reveal)));
        } else if (by(57.0)) {     // the plates part
            float y = at_.y - 0.5 - 0.10 * (abs(fract(at_.x / 0.5) - 0.5) * 4.0 - 1.0) * step(0.25, abs(fract(at_.x / 0.5) - 0.5)) , open_ = reveal * reveal * 0.72, q = abs(y) - open_; a = smoothstep(0.0, 0.05, reveal); vec3 steel = mix(vec3(0.15, 0.165, 0.18), key.rgb * 0.4, 0.3) * (0.8 + 0.35 * noise(vec2(at_.x * 6.0, at_.y * 140.0))) + 0.12 * line((fract(at_.x / 0.25) - 0.5) * 0.25, 0.004); steel = mix(steel, mix(vec3(0.05), vec3(0.92, 0.70, 0.10), step(0.5, fract((at_.x + at_.y) / 0.05))), step(q, 0.030)); steel += vec3(1.0, 0.75, 0.40) * step(0.93, hash(floor(vec2(at_.x * 90.0, q * 60.0 - reveal * 40.0)))) * exp(-max(0.0, q) * 16.0); c = mix(c, steel, fill(-q)); c += vec3(1.0, 0.70, 0.35) * exp(-abs(q) * 60.0) * (1.0 - reveal);
        } else if (by(58.0)) {     // bank after bank of lights goes on
            float bank = floor(tc.x * 4.0), go = reveal * 1.5 - bank * 0.22, on = step(0.0, go) * (go < 0.10 ? step(0.5, fract(go * 40.0)) : 1.0), near_ = 0.0; a = smoothstep(0.0, 0.10, reveal); for (int i = 0; i < 4; i++) { float g_ = reveal * 1.5 - float(i) * 0.22; near_ += step(0.0, g_) * (g_ < 0.10 ? step(0.5, fract(g_ * 40.0)) : 1.0) * exp(-pow((tc.x * 4.0 - float(i) - 0.5) * 0.95, 2.0)); } c = mix(c * 0.05, c, min(1.0, near_ + smoothstep(0.75, 1.0, reveal))); c += vec3(1.0, 0.98, 0.90) * on * exp(-max(0.0, go) * 9.0) * exp(-tc.y * 1.6) * 0.8;
        } else if (by(59.0)) {     // the set is switched on
            float y = abs(tc.y - 0.5), x = abs(tc.x - 0.5), wide_ = smoothstep(0.0, 0.22, reveal) * 0.52, tall = 0.004 + 0.50 * smoothstep(0.20, 0.42, reveal); a = step(x, wide_) * step(y, tall); float snow_ = hash(floor(at_ / px / 3.0) + mod(floor(reveal * 40.0), 37.0)); c = mix(vec3(snow_) * vec3(0.85, 0.92, 0.95), c, smoothstep(0.42, 0.72, reveal + 0.12 * (noise(vec2(at_.y * 20.0, floor(reveal * 26.0))) - 0.5))); c += vec3(0.8, 0.95, 1.0) * (1.0 - smoothstep(0.20, 0.50, reveal)) * 0.9;
        } else if (by(60.0)) {     // an iris, as in the first cartoons
            vec2 v = (tc - hub) * vec2(wide, 1.0); float an = atan(v.y, v.x), at = (reveal < 0.45 ? 0.26 * smoothstep(0.0, 0.22, reveal) : 0.26 + (reveal - 0.45) * (reveal - 0.45) * 3.4 * (wide + 0.3)) + 0.010 * sin(an * 9.0 + reveal * 20.0) + 0.006 * sin(an * 23.0); a = 1.0; c = mix(vec3(0.022, 0.016, 0.016), c, fill(length(v) - at)); a = max(fill(length(v) - at), smoothstep(0.0, 0.10, reveal));
        } else if (by(61.0)) {     // the chest springs open
            float y = tc.y - 0.5, open_ = pow(reveal, 1.6) * 0.62, q = abs(y) - open_, x = at_.x; a = smoothstep(0.0, 0.05, reveal); vec3 lid = mix(vec3(0.62, 0.30, 0.07), key.rgb * 0.6, 0.35) * (0.80 + 0.25 * noise(at_ * 24.0)); float pen = max(line((fract(x / 0.30) - 0.5) * 0.30, 0.012), max(line(q - 0.055, 0.010), line((fract((x + at_.y) / 0.022) - 0.5) * 0.022, 0.004) * step(0.6, noise(at_ * 4.0)))); lid = mix(lid, vec3(0.03, 0.02, 0.02), pen); lid += vec3(1.0, 0.72, 0.22) * exp(-max(0.0, q) * 9.0) * 0.8; c += vec3(1.0, 0.72, 0.24) * (1.0 - reveal) * (1.0 - reveal) * 1.2; c = mix(c, lid, fill(-q));
        } else if (by(62.0)) {     // the storm draws back
            float q = length((tc - hub) * vec2(wide, 1.0)) + 0.02 * noise(at_ * 9.0 + reveal * 6.0), at = reveal * (wide + 0.3); vec3 volt = mix(vec3(0.42, 0.22, 1.0), key.rgb, 0.3); a = smoothstep(0.0, 0.10, reveal); c = mix(c, c * volt * 0.5 + volt * 0.22 * cloud(seed * 0.7 + at_ * 4.0 + vec2(0.0, reveal * 3.0)), smoothstep(at - 0.004, at + 0.004, q)); c += mix(volt, vec3(1.0), 0.5) * (exp(-abs(q - at) * 70.0) + 0.5 * exp(-abs(q - at) * 14.0)) * (0.7 + 0.5 * noise(vec2(q * 40.0, reveal * 30.0))) * smoothstep(1.0, 0.85, reveal);
        } else if (by(63.0)) {     // it is placed, block by block
            float z = 0.0835; vec2 id = floor(vec2(at_.x, 1.0 - at_.y) / z), v = (fract(vec2(at_.x, 1.0 - at_.y) / z) - 0.5) * z; float k = clamp((reveal * 1.7 - id.y * z * 0.75 - hash(id) * 0.28) * 4.5, 0.0, 1.0), s_ = z * 0.5 * (1.0 - pow(1.0 - k, 3.0)); a = step(max(abs(v.x), abs(v.y)), s_ + (k >= 1.0 ? 1.0 : 0.0)) * step(0.001, k); vec3 face = mix(vec3(0.42, 0.28, 0.17), vec3(0.34, 0.62, 0.20), step(v.y, s_) * step(s_ * 0.35, v.y)) * (0.75 + 0.35 * hash(floor(v / z * 8.0) + id * 9.0)); c = mix(face, c, smoothstep(0.55, 1.0, k)); c += 0.25 * step(s_ - 0.005, max(abs(v.x), abs(v.y))) * (1.0 - k);
        } else if (by(64.0)) {     // it blooms
            vec2 v = (tc - hub) * vec2(wide, 1.0); float q = length(v), an = atan(v.y, v.x) + reveal * 0.8, at = reveal * reveal * (wide + 0.5), pet = at * (0.72 + 0.28 * abs(cos(an * 2.5))), pet2 = at * 0.66 * (0.72 + 0.28 * abs(cos(an * 2.5 + 1.2))); a = fill(q - pet); vec3 col = mix(vec3(1.0, 0.70, 0.78), key.rgb, 0.45); c = mix(c, col * (0.70 + 0.4 * q / max(pet, 0.01)), smoothstep(pet2 - 0.02, pet2, q) * (1.0 - smoothstep(0.55, 0.95, reveal))); 
        } else if (by(65.0)) {     // the sand runs off it
            float col = noise(vec2(at_.x * 9.0, 1.0)) * 0.45 + noise(vec2(at_.x * 38.0, 2.0)) * 0.16, at = reveal * 1.75 - col - (1.0 - tc.y) * 0.0 - tc.y * 0.35, run_ = noise(vec2(at_.x * 260.0, at_.y * 16.0 - reveal * 26.0)); a = smoothstep(0.0, 0.10, reveal); vec3 sand_ = vec3(0.80, 0.60, 0.34) * (0.62 + 0.5 * run_) * (0.8 + 0.3 * cloud(seed * 0.7 + at_ * 5.0)); c = mix(sand_, c, smoothstep(0.0, 0.16, at + 0.10 * (run_ - 0.5)));
        } else if (by(66.0)) {     // it comes into focus, as rings on water
            vec2 v = (tc - hub) * vec2(wide, 1.0); float q = length(v), wave = sin(q * 26.0 - reveal * 22.0) * (1.0 - reveal) * (1.0 - reveal); vec2 off = v / max(q, 0.01) * wave * 0.05 / vec2(wide, 1.0); vec3 soft = vec3(0.0); for (int i = 0; i < 6; i++) { float n = float(i) * 1.0472; soft += pic(clamp(base + (off + vec2(cos(n) / wide, sin(n)) * 0.030 * (1.0 - reveal)) * span, 0.002, 0.998)).rgb / 6.0; } a = smoothstep(0.0, 0.40, reveal * 1.3 - q * 0.25); c = mix(soft + mix(key.rgb, vec3(1.0), 0.5) * (0.35 * (1.0 - reveal) + 0.20 * max(0.0, wave)), c, smoothstep(0.55, 1.0, reveal));
        } else if (by(67.0)) {     // the bats leave
            float left_ = 1.0; for (int k = 0; k < 2; k++) { float n = float(k), z = 0.17 - 0.05 * n; vec2 q = at_ / z + n * 0.5 + vec2(0.0, reveal * 0.9), id = floor(q); float go = clamp(reveal * 1.9 - 0.75 * hash(id + n * 3.0) - 0.25 * (1.0 - tc.y), 0.0, 1.0), size = z * (1.35 * (1.0 - go)); vec2 v = (fract(q) - 0.5) * z; left_ = min(left_, size < 0.004 ? 1.0 : bat(v, size, sin(reveal * 40.0 + hash(id) * 9.0))); } float dark_ = 1.0 - smoothstep(0.05, 0.50, reveal); a = smoothstep(0.0, 0.05, reveal); c = mix(c, vec3(0.030, 0.008, 0.014), max(dark_, fill(left_))); c += vec3(0.7, 0.05, 0.06) * (1.0 - reveal) * 0.20;
        } else if (by(68.0)) {     // up through the clouds
            float puff = billow(vec2(at_.x * 2.2, at_.y * 2.6 - reveal * 3.4)), puff2 = billow(vec2(at_.x * 1.1 + 5.0, at_.y * 1.4 - reveal * 5.0)), at = reveal * 1.9 - puff * 0.75 - puff2 * 0.55; a = smoothstep(0.0, 0.10, reveal); c = mix(mix(mix(rim.rgb, vec3(0.58, 0.67, 0.80), 0.7), vec3(0.98), smoothstep(0.22, 0.55, puff)), c, smoothstep(0.0, 0.42, at));
        } else if (by(69.0)) {     // a sphere is thrown in, it lands, rocks three times, and opens
            vec2 start = vec2(scrimSide > 0.0 ? wide + 0.15 : -0.15, 0.95), land = mix(vec2(0.5 * wide, 0.56), hub * vec2(wide, 1.0), 0.6); float dir = scrimSide > 0.0 ? 1.0 : -1.0, k = clamp(reveal / 0.26, 0.0, 1.0), hop = clamp((reveal - 0.26) / 0.12, 0.0, 1.0), rock = clamp((reveal - 0.38) / 0.24, 0.0, 1.0), open_ = clamp((reveal - 0.62) / 0.38, 0.0, 1.0), r = 0.085;
            float tick = pow(max(0.0, sin(rock * 9.4248)), 2.0) * step(0.001, rock) * step(rock, 0.999); vec2 v = at_ - land; float q = length(v);
            vec3 air = (vec3(0.03, 0.09, 0.13) + vec3(l) * vec3(0.10, 0.24, 0.32) + c * 0.07) * smoothstep(0.0, 0.22, reveal) + vec3(0.10, 0.42, 0.55) * (0.30 + 0.35 * tick) * exp(-q * q * 9.0) * smoothstep(0.10, 0.30, reveal); air += vec3(0.20, 0.55, 0.65) * 0.25 * smoothstep(0.05, 0.0, abs(v.y - r - 0.012) * 6.0) * exp(-v.x * v.x * 30.0) * smoothstep(0.22, 0.28, reveal);
            for (int i = 10; i >= 0; i--) { float g = k - float(i) * 0.020; if (g <= 0.0 || (k >= 1.0 && i > 0) || open_ > 0.0) continue; vec2 p = mix(start, land, g) - vec2(0.0, 0.62 * sin(g * 3.1416) * (1.0 - g * 0.45)); p.y -= 0.075 * sin(hop * 3.1416) * step(1.0, k); p.x += 0.020 * sin(rock * 18.85) * (1.0 - 0.4 * rock);
                if (i == 0) { vec4 o = sphere(at_ - p, r, -dir * (1.0 - k) * 11.0 + 0.24 + 0.30 * sin(rock * 18.85) * (1.0 - 0.4 * rock), tick); air = mix(air, o.rgb, o.a); } else air += vec3(0.25, 0.80, 1.0) * 0.13 * (1.0 - float(i) / 11.0) * smoothstep(r, 0.0, length(at_ - p)); }
            float R = r * smoothstep(0.0, 0.05, open_) + pow(open_, 1.8) * (wide + 0.55), an = atan(v.y, v.x), jag = R * (1.0 + 0.05 * sin(an * 9.0 + open_ * 6.0) * (1.0 - open_)), in_ = step(0.0001, open_) * fill(q - jag), f = (1.0 - open_);
            air += vec3(0.45, 0.93, 1.0) * step(0.0001, open_) * f * f * (0.9 * exp(-max(0.0, q - jag) * 9.0) + 0.55 * pow(abs(cos(an * 5.0 + 0.4)), 24.0) * exp(-max(0.0, q - jag) * 2.4));
            if (open_ > 0.0) for (int i = 0; i < 2; i++) { float up = i == 0 ? -1.0 : 1.0; vec2 w = turned(v - vec2(0.10 * dir * up * open_, up * (0.02 + 1.7 * open_)), up * dir * open_ * 2.5); vec4 o = sphere(w, r * (1.0 + 0.8 * open_), 0.24, 1.0); float half_ = step(0.0, turned(w, 0.24).y * up); air = mix(air, o.rgb, o.a * half_); c = mix(c, o.rgb, o.a * half_ * in_); }
            c = mix(c, vec3(0.80, 0.98, 1.0), in_ * clamp(f * f * f * 1.5 + 0.7 * exp(-abs(q - jag) * 40.0) * f, 0.0, 1.0));
            c = mix(air, c, in_); a = max(in_, smoothstep(0.0, 0.06, reveal));
        } else {                   // poster: a flat block of colour slides over and leaves the picture
            float x = scrimSide > 0.0 ? 1.0 - tc.x : tc.x;
            a = step(x, min(1.0, reveal * 2.0));
            c = mix(key.rgb, c, step(x, reveal * 2.0 - 1.0));
        }
    }
    vec2 heart = by(44.0) || by(47.0) || by(48.0) || by(52.0) || by(57.0) || by(59.0) || by(61.0) ? vec2(0.5) : clamp(hub_, vec2(0.22, 0.34), vec2(0.78, 0.62));   // where the emblem comes up
    // The way in, whatever the world: the game's emblem arrives in its own manner, turns to glass, and the way leads through it.
    if (moves >= 0.0 && reveal < 0.62 && !by(2.0) && !by(6.0) && !by(69.0)) {
        tc = qt_TexCoord0;
        float k = smoothstep(0.0, 0.20, reveal), left_ = 1.0 - k, grow = pow(max(0.0, reveal - 0.24) / 0.76, 1.9), z = 0.165 + 0.02 * k + 3.4 * grow, manner = floor(own(3.0) * 7.0), lean = (own(6.0) - 0.5) * 2.0; vec2 v = (tc - heart) * vec2(wide, 1.0); float seen = smoothstep(0.0, 0.10, reveal) * (1.0 - smoothstep(0.40, 0.60, reveal)), m = 0.0, spin = grow * lean * 1.2;
        float soft_ = 0.0, shown = 1.0;       // the emblem is looked up once, whichever way it comes
        if (manner < 0.5) { v = turned(v, spin + left_ * left_ * 3.0 * sign(lean)); z *= 0.25 + 0.75 * k; }                                                                // it spins up
        else if (manner < 1.5) { v = turned(v, spin); float half_ = sign(v.x + v.y * lean); v += half_ * vec2(0.5, lean * 0.4) * left_ * left_; shown = step(0.0, half_ * (v.x + v.y * lean)); }   // its halves meet
        else if (manner < 2.5) { v = turned(v, spin); shown = smoothstep(0.0, 0.10, k * 1.5 - 0.25 - (v.x * sign(lean) / z * 0.5 + 0.5)); }                                // a light draws it
        else if (manner < 3.5) { float fall = k < 0.7 ? 1.0 - (k / 0.7) * (k / 0.7) : 0.10 * sin((k - 0.7) / 0.3 * 3.1416); v = turned(v + vec2(0.0, 0.75 * fall), spin + 0.5 * lean * fall); }   // it drops, and settles
        else if (manner < 4.5) { v = turned(v, spin); float row = floor((v.y / z * 0.5 + 0.5) * 9.0); v.x += (mod(row, 2.0) < 0.5 ? 1.0 : -1.0) * (0.35 + 0.4 * hash(vec2(row, seed))) * left_ * left_; }   // strip by strip
        else if (manner < 5.5) { v = turned(v, spin); shown = smoothstep(0.6, 1.0, k); if (k < 1.0) for (int i = 0; i < 5; i++) { float an = float(i) * 1.2566 + left_ * 2.5 * sign(lean) + own(7.0) * 6.0; m = max(m, prop(v - vec2(cos(an), sin(an)) * 0.36 * left_, z * (0.30 + 0.70 * k * k), 0.0, i > 2 ? 0.0 : float(i) + 1.0) * (1.0 - smoothstep(0.75, 1.0, k))); } }   // what belongs to the game runs together into it
        else { v = turned(v, spin); z *= 1.0 + 1.3 * left_ * left_; soft_ = 3.5 * left_; }                                                                                  // out of a blur, from close by
        m = max(m, mark(v, z, soft_) * shown);
        m *= seen; float edge_ = max(0.0, m - mark(v + vec2(0.030, 0.045) * z, z, 1.2) * seen), g_ = mark(v, z, 4.0) * seen * k, through = smoothstep(0.17, 0.38, reveal), shine = exp(-pow((v.x + v.y * 0.6 - (k * 3.4 - 1.9) * z) / (z * 0.20), 2.0));
        vec3 light = mix(key.rgb, vec3(1.0), 0.55), face = mix(key.rgb, vec3(1.0), clamp(0.42 - 0.45 * v.y / z, 0.05, 0.95)) + shine * 0.6; vec3 glass = mix(face, scene * 1.10 + light * 0.05, through) + light * edge_ * (0.55 + 0.6 * through);
        // light shines out through its shape, in rays from its middle
        float rays = 0.0, stir = 0.5 * hash(gl_FragCoord.xy * 0.37); for (int i = 0; i < 9; i++) { float q = (float(i) + stir) / 9.0; rays += mark(v * (1.0 - 0.72 * q), z, 1.2 + 1.6 * q) * (1.0 - q) * (1.0 - q); }
        rays *= 0.30 * seen * smoothstep(0.35, 1.0, k) * (1.0 - 0.75 * through) * (1.0 - m);
        c = mix(c * a, glass, m) + light * (g_ * 0.30 * (1.0 - m) * (1.0 - 0.7 * through) + rays); a = max(a, max(m, max(g_ * 0.35, min(1.0, rays * 1.2)))); c /= max(a, 0.001);
    }
    if (reveal > 0.18 && reveal < 1.0) {    // and what flies out as it goes through
        float kind = 5.0;
        if (is(35.0) || is(28.0) || is(27.0) || is(31.0) || is(23.0) || is(46.0) || is(57.0) || is(61.0) || is(62.0) || is(56.0) || is(40.0) || is(0.0) || is(15.0) || is(4.0)) kind = 0.0;
        else if (is(19.0) || is(34.0) || is(21.0) || is(18.0) || is(24.0) || is(65.0) || is(10.0) || is(26.0) || is(47.0) || is(12.0) || is(59.0) || is(60.0) || is(29.0) || is(36.0) || is(7.0) || is(30.0) || is(1.0) || is(2.0)) kind = 1.0;
        else if (is(22.0) || is(32.0) || is(64.0) || is(39.0) || is(38.0) || is(37.0) || is(42.0) || is(16.0) || is(17.0) || is(67.0)) kind = 2.0;
        else if (is(20.0) || is(44.0) || is(33.0) || is(66.0) || is(69.0)) kind = 3.0;
        else if (is(63.0) || is(14.0) || is(13.0) || is(5.0) || is(41.0) || is(9.0) || is(55.0)) kind = 4.0;
        if (mode >= 200.0) kind = 4.0;
        vec4 fly = burst((qt_TexCoord0 - heart) * vec2(wide, 1.0), (reveal - 0.18) / 0.82, kind);
        c = mix(c * a, fly.rgb, min(1.0, fly.a)) + fly.rgb * (1.0 - step(0.001, fly.a)); a = max(a, max(fly.a, min(1.0, max(fly.r, max(fly.g, fly.b))))); c /= max(a, 0.001);
    }
    c += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 200.0;   // no banding in the dark
    fragColor = vec4(clamp(c, 0.0, 1.0) * a, a) * qt_Opacity;
}

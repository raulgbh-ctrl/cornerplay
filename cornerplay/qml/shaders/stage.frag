#version 440
// The living stage (LiveArt.qml): one picture as a layered space. depthMap: red how near, green what moves.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140, binding=0) uniform buf {
    mat4 qt_Matrix; float qt_Opacity;
    float amount; float dive; float lit; float fog; float occlude; float scrimSide; float scrim; float typed;
    float reveal; float mode; float wide; float px; float t;
    vec2 look; vec2 aim; vec2 span; vec2 anchor;
    vec4 key; vec4 rim; vec4 deep;
};
layout(binding=1) uniform sampler2D art;
layout(binding=2) uniform sampler2D depthMap;
layout(binding=3) uniform sampler2D typeLayer;
float mov(vec2 p) { return texture(depthMap, clamp(p, 0.004, 0.996)).g; }
float dep(vec2 p) { return texture(depthMap, clamp(p, 0.004, 0.996)).r; }
// t: seconds this picture has been moving (LiveArt.qml); it stops when nobody is there, wherever it is.
// mode: how it is dressed (LiveArt.qml); 100 more for horror, which takes the light away wherever it is,
// 200 more for pixel art, whose weather is pixels too.
bool is(float m) { return abs(mod(mode, 100.0) - m) < 0.5; }
// A line w thick (in heights of the picture) at distance d, its edges one pixel soft.
float line(float d, float w) { return 1.0 - smoothstep(w * 0.5 - px * 0.5, w * 0.5 + px * 0.5 + 0.0001, abs(d)); }
float hash(vec2 p) { p = fract(p * vec2(0.1031, 0.1130)); p += dot(p, p.yx + 33.33); return fract((p.x + p.y) * p.x); }
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float cloud(vec2 p) { return noise(p) * 0.5 + noise(p * 2.03 + 7.1) * 0.27 + noise(p * 4.1 + 3.7) * 0.15 + noise(p * 8.3) * 0.08; }
// One soft dot in each cell of a grid: snow, dust, bubbles.
float motes(vec2 q, float size) {
    q = vec2(q.x * 0.94 + q.y * 0.34, q.y * 0.94 - q.x * 0.34); q.x += hash(vec2(floor(q.y), 5.0)) * 9.0;
    vec2 i = floor(q), o = (vec2(hash(i + 1.3), hash(i + 7.9)) - 0.5) * 0.8; float r = size * (0.45 + 0.75 * hash(i + 2.7));
    return (1.0 - smoothstep(r * 0.5, r, length(fract(q) - 0.5 - o))) * step(0.55, hash(i + 4.1));
}
vec2 turned(vec2 v, float a) { return vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a)); }
// A leaf or a petal of half-length z, tumbling.
float leaf(vec2 v, float a, float z) { v = turned(v, a); v.y *= 1.0 + 0.6 * sin(a * 2.7); return length(vec2(v.x, abs(v.y) + z * 0.75)) - z * 1.25; }
// A gear of radius r with n teeth; below 0 inside.
float gear(vec2 v, float r, float n, float a) {
    float d = length(v), w = atan(v.y, v.x) * n + a * n;
    float body = d - r * (1.0 + 0.075 * clamp(sin(w) * 3.0, -1.0, 1.0)), spokes = min(abs(sin((atan(v.y, v.x) + a) * 2.5)) * d - r * 0.10, 1.0);
    return max(body, min(max(r * 0.74 - d, -(d - r * 0.30)), 1.0) > 0.0 && d < r * 0.74 && d > r * 0.30 ? spokes : -1.0);
}
void main() {
    vec2 tc = qt_TexCoord0;
    vec2 at_ = tc * vec2(wide, 1.0);                                  // in heights of the picture
    float still = scrim * (1.0 - min(1.0, max(0.0, dive) * 2.0));     // the graphics go as the camera moves in
    float drawn = smoothstep(0.55, 1.0, reveal) * still;
    float from = scrimSide > 0.0 ? 1.0 - tc.x : tc.x;                 // 0 on the words' side
    float cut = from + (tc.y - 0.5) * 0.25 / wide * (scrimSide > 0.0 ? -1.0 : 1.0);
    // pieces of the picture that stand a little apart
    vec2 apart = vec2(0.0);
    float piece = 0.0, torn = 0.0;
    if (is(4.0)) {          // war, shooters: shards
        piece = cut < 0.42 ? 0.0 : cut - 0.02 * (tc.y - 0.5) < 0.49 ? 1.0 : cut + 0.05 * (tc.y - 0.5) < 0.63 ? 2.0 : cut - 0.04 * (tc.y - 0.5) < 0.88 ? 3.0 : 4.0;
        apart.y = piece < 0.5 ? 0.0 : piece < 1.5 ? 0.075 : piece < 2.5 ? -0.030 : piece < 3.5 ? 0.0 : 0.045;
        apart.y += step(0.5, piece) * 0.010 * sin(t * 0.55 + piece * 1.9);
    } else if (is(8.0)) {   // comics: three panels, each with its own view
        piece = cut < 0.46 ? 0.0 : tc.y + (tc.x - 0.5) * 0.16 < 0.60 ? 1.0 : 2.0;
        apart = piece < 0.5 ? vec2(0.05, 0.03) : piece < 1.5 ? vec2(0.0) : vec2(0.03 * sin(t * 0.3), -0.06);
    } else if (is(9.0)) {   // puzzles: tiles, some still out of place; now and then one slides
        vec2 g = floor(at_ / 0.25);
        float odd = step(0.42, hash(g + 2.0)) * (1.0 - smoothstep(0.50, 0.62, (scrimSide > 0.0 ? wide - (g.x + 0.5) * 0.25 : (g.x + 0.5) * 0.25) / wide));
        float turn = smoothstep(0.35, 0.65, 0.5 + 0.5 * sin(t * 0.35 + hash(g) * 6.28));
        apart = (hash(g + 5.0) < 0.5 ? vec2(0.25 / wide, 0.0) : vec2(0.0, 0.25)) * odd * (hash(g + 8.0) < 0.5 ? -1.0 : 1.0) * (1.0 - turn);
        piece = odd * (1.0 - turn);
    } else if (is(13.0)) {  // cyberpunk: a signal that slips
        float beat = floor(t * 11.0), burst = step(0.80, hash(vec2(floor(t * 0.9), 31.0))) * step(fract(t * 0.9), 0.34);
        float row = floor(tc.y * 46.0), r = hash(vec2(row, 3.0 + burst * beat));
        torn = step(0.84 - 0.12 * burst, r) * (1.0 - smoothstep(0.62, 0.95, from));
        apart.x = torn * (hash(vec2(row, 9.0 + burst * beat)) - 0.5) * (0.09 + 0.09 * burst);
    } else if (is(14.0)) {  // pixel art: blocks towards the words
        vec2 g = floor(at_ / 0.030);
        torn = step(hash(g) + 0.16 * sin(t * (0.6 + hash(g + 9.0)) + hash(g + 3.0) * 6.28), smoothstep(0.74, 0.34, from));
        apart = mix((floor(at_ / 0.0075) + 0.5) * 0.0075 / vec2(wide, 1.0) - tc, (g + 0.5) * 0.030 / vec2(wide, 1.0) - tc, torn);
    } else if (is(18.0)) {  // westerns, pirates, ruins: torn paper
        float rough = cloud(vec2(at_.y * 5.0, 1.0)) * 0.10 + noise(vec2(at_.y * 60.0, 5.0)) * 0.012 + cloud(at_ * 9.0) * 0.02 + 0.006 * sin(t * 1.1 + at_.y * 5.0) * at_.y;
        torn = from * wide - (0.47 * wide - 0.06 + rough);
        apart.y = torn < 0.0 ? 0.03 : 0.0;
    }
    // places that bend the light: water, heat, a wet window
    if (is(20.0)) apart = vec2(sin(at_.y * 9.0 + t * 1.1) + 0.5 * sin(at_.y * 21.0 - t * 1.7), cos(at_.x * 7.0 + t * 0.9)) * 0.0028;
    else if (is(21.0)) apart = vec2(noise(vec2(at_.x * 9.0, at_.y * 26.0 - t * 2.4)) - 0.5, noise(vec2(at_.x * 9.0 + 5.0, at_.y * 26.0 - t * 2.4)) - 0.5) * 0.011 * smoothstep(0.35, 1.0, tc.y);
    else if (is(30.0)) {
        for (int i = 0; i < 3; i++) {              // drops on the glass, some running down
            float n = float(i), size = 13.0 + 11.0 * n; vec2 q = at_ * size, g = vec2(floor(q.x), 0.0);
            q.y -= t * (0.10 + 0.55 * step(0.72, hash(g + n))) * (1.0 + hash(g + 2.0 + n)); g.y = floor(q.y);
            vec2 f = fract(q) - 0.5 - (vec2(hash(g + 1.0 + n), hash(g + 5.0 + n)) - 0.5) * 0.5; f.y *= 0.75;
            float drop = (1.0 - smoothstep(0.10, 0.20, length(f))) * step(0.74, hash(g + 9.0 + n));
            apart -= f * drop * 1.9 / size; torn = max(torn, drop);
        }
    }
    apart *= still;
    vec2 view = tc - 0.5;
    if (is(15.0)) {         // racing: the camera leans into the bend
        float lean_ = (scrimSide > 0.0 ? 1.0 : -1.0) * (0.060 + 0.008 * sin(t * 0.7)) * still;
        vec2 q = view * vec2(wide, 1.0);
        view = mix(view, vec2(q.x * cos(lean_) - q.y * sin(lean_), q.x * sin(lean_) + q.y * cos(lean_)) / vec2(wide, 1.0) * 0.90, still);
    }
    vec2 base = anchor + (view + apart) * span;
    float out_ = 0.0;       // horror: the light goes out, and when it is back everything is a step closer
    bool grim = mod(floor(mode / 100.0 + 0.001), 2.0) > 0.5 || is(12.0);
    if (grim) {
        float beat = t / 6.0, near = mod(floor(beat), 5.0) * 0.048, gone = min(fract(beat), 1.0 - fract(beat)) * 6.0;
        out_ = t < 3.0 ? 0.0 : max(1.0 - smoothstep(0.16, 0.24, gone), 0.45 * (1.0 - smoothstep(0.05, 0.12, abs(fract(beat) * 6.0 - 5.35))));
        base = aim + (base - aim) * (1.0 - near * still);
    }
    // the camera: near things grow a little faster than far ones as it moves in
    vec2 p = base;
    for (int i = 0; i < 7; i++) {
        float m = mov(p);
        vec2 q = aim + (base - aim) / (1.0 + dive * (0.55 + m * 0.25));
        p = mix(p, q - look * amount * (m - 0.35), 0.7);
    }
    p = clamp(p, 0.001, 0.999);
    float d = dep(p);
    vec3 c = texture(art, p).rgb;
    float l = dot(c, vec3(.299, .587, .114));
    c = mix(c, mix(deep.rgb, c, 0.35 + 0.65 * d), fog);
    // the light falls on the shape in the depth map
    vec2 e = vec2(0.012, 0.024);
    vec2 slope = vec2(dep(p + vec2(e.x, 0)) - dep(p - vec2(e.x, 0)), dep(p + vec2(0, e.y)) - dep(p - vec2(0, e.y)));
    float facing = dot(slope, -look);
    vec2 away = (tc - 0.5 - look * 0.42) * vec2(1.5, 1.0);
    float fall = exp(-dot(away, away) * 4.5);
    c += lit * (rim.rgb * max(facing, 0.0) * 1.6 * (0.25 + l) + key.rgb * fall * (0.05 + l * 0.45) * (0.35 + d));
    c *= 1.0 - lit * 0.35 * max(-facing, 0.0) - lit * 0.16 * (1.0 - fall);
    // the big title stands between the subject and the background
    if (typed > 0.0) {
        vec4 t = texture(typeLayer, tc + look * amount * 0.12) * typed;
        c = mix(c, t.rgb / max(t.a, 0.001), t.a * (1.0 - occlude * smoothstep(0.42, 0.6, d)));
    }
    // the four that follow the picture: a light that breathes, a gleam over the title, a slow band of light
    if (is(1.0)) c += key.rgb * drawn * 0.10 * (0.5 - 0.5 * cos(t * 0.6)) * exp(-dot(away, away) * 3.0) * (0.3 + l);
    if (is(2.0) && typed > 0.0) c += vec3(1.0) * drawn * 0.55 * texture(typeLayer, tc + look * amount * 0.12).a * (1.0 - smoothstep(0.42, 0.6, d)) * exp(-pow((tc.x + tc.y * 0.3 - fract(t * 0.11) * 2.6 + 0.6) * 9.0, 2.0));
    if (is(3.0)) c += (key.rgb * 0.5 + 0.5) * drawn * 0.16 * (0.25 + l) * exp(-pow((cut - fract(t * 0.07) * 2.0 + 0.5) * 5.0, 2.0));
    // How each kind of game is dressed. front: what stands before the graphics, when the picture has a clear subject
    float front = occlude > 0.0 ? smoothstep(0.44, 0.60, d) : 0.0, behind = drawn * (1.0 - front);
    vec2 hub = 0.5 + (aim - anchor) / span, h = (tc - hub) * vec2(wide, 1.0);   // where the subject is; from there, in heights
    if (is(4.0)) {
        c = mix(c, c * 0.55 + key.rgb * (0.18 + l * 0.75), drawn * (abs(piece - 1.0) < 0.5 ? 0.85 : 0.0));
        float gap = min(abs(cut - 0.49 - 0.02 * (tc.y - 0.5)), min(abs(cut - 0.63 + 0.05 * (tc.y - 0.5)), abs(cut - 0.88 - 0.04 * (tc.y - 0.5)))) * wide;
        c = mix(c, deep.rgb * 0.35, drawn * (1.0 - smoothstep(0.007 - px, 0.007 + px, gap)));
        c += vec3(1.0, 0.97, 0.92) * drawn * 0.55 * line(gap - 0.0085, 0.0022);
        c = mix(c, key.rgb, drawn * line((cut - 0.42) * wide, 0.013));
        c += vec3(1.0, 0.95, 0.9) * drawn * 0.8 * line((cut - 0.42) * wide, 0.011) * exp(-pow((tc.y - fract(t * 0.16) * 2.4 + 0.7) * 6.0, 2.0));
    } else if (is(5.0)) {   // space, science fiction: a sight closes on the subject
        vec3 ink = mix(key.rgb, vec3(0.75, 0.95, 1.0), 0.45);
        float r = length(h), turn = atan(h.y, h.x) / 6.2832 + 0.5;
        float spin = t * 0.006;
        float tick = step(abs(fract((turn + spin) * 72.0) - 0.5), 0.09) * step(0.405, r) * step(r, fract((turn + spin) * 12.0 + 0.042) < 0.084 ? 0.435 : 0.418);
        float ring = line(r - 0.39, 0.004) * step(0.16, fract((turn - t * 0.018) * 2.0 + 0.1)) + line(r - 0.47, 0.0022) * step(0.55, fract((turn + t * 0.03) * 3.0));
        float swept = pow(1.0 - fract(t * 0.11 - turn), 9.0) * (1.0 - smoothstep(0.386, 0.39, r));
        vec2 q = abs(h) - 0.30;                                       // four corners inside it
        float corner = max(line(q.x, 0.006) * step(q.y, 0.0) * step(-0.05, q.y), line(q.y, 0.006) * step(q.x, 0.0) * step(-0.05, q.x));
        float reach = max(line(h.y, 0.0018) * step(0.47, abs(h.x)), line(h.x, 0.0018) * step(0.47, abs(h.y))) * 0.6;
        vec2 dots = abs(fract(at_ / 0.09) - 0.5) * 0.09;
        c *= 1.0 - behind * 0.22 * smoothstep(0.388, 0.392, r);
        c = mix(c, vec3(l) * vec3(0.55, 0.95, 1.10), 0.34 * still * (1.0 - front * 0.7));
        vec2 w = vec2(wide, 1.0) * 0.5 - abs(at_ - vec2(wide, 1.0) * 0.5) - 0.045;   // brackets in the window's corners
        tick += max(line(w.x, 0.005) * step(0.0, w.y) * step(w.y, 0.09), line(w.y, 0.005) * step(0.0, w.x) * step(w.x, 0.09));
        float side_ = (scrimSide > 0.0 ? at_.x : wide - at_.x) - 0.045;              // and a scale that runs along the edge
        float mark = floor((at_.y + t * 0.012) / 0.018);
        tick += line(fract((at_.y + t * 0.012) / 0.018) * 0.018 - 0.009, 0.0022) * step(0.0, side_) * step(side_, mod(mark, 5.0) < 0.5 ? 0.030 : 0.014) * step(0.16, at_.y) * step(at_.y, 0.84);
        c += ink * behind * 0.30 * swept;
        c = mix(c, ink, behind * clamp(tick + ring + corner + reach, 0.0, 1.0) * 0.95);
        c += ink * behind * 0.30 * (1.0 - smoothstep(0.0012, 0.0012 + px, length(dots)));
    } else if (is(6.0)) {   // fantasy: the border of an old book, that the subject steps out of
        vec2 half_ = vec2(wide, 1.0) * 0.5, q = abs(at_ - half_) - half_;   // from the edges inwards, negative
        float e = max(q.x, q.y);
        float bite = 0.085 - length(q + 0.045);                       // the corners cut out round
        float o1 = max(e + 0.045, bite), o2 = max(e + 0.060, bite + 0.012);
        vec3 gold = mix(key.rgb, vec3(0.93, 0.78, 0.50), 0.62);
        float flame = 0.92 + 0.08 * noise(vec2(t * 3.0, 2.0));
        c = mix(c, c * vec3(1.14, 1.0, 0.80), 0.7 * still);
        c *= mix(1.0, 0.45 + 0.70 * flame * smoothstep(0.95, 0.30, length((tc - hub) * vec2(1.05, 1.0))), still * 0.75);
        float gem = min(abs(q.x + 0.045) + abs(at_.y - 0.5), abs(q.y + 0.045) + abs(at_.x - half_.x));
        vec2 k_ = q + 0.045;                                          // scrolls in the corners
        float knot = min(abs(length(k_ + 0.013) - 0.016), min(abs(length(k_ + vec2(0.125, 0.030)) - 0.018), abs(length(k_ + vec2(0.030, 0.125)) - 0.018)));
        knot = min(knot, min(abs(length(k_ + vec2(0.165, 0.022)) - 0.010), abs(length(k_ + vec2(0.022, 0.165)) - 0.010)));
        c *= 1.0 - 0.60 * behind * smoothstep(-px, px, o1);
        c = mix(c, gold, behind * max(line(o1, 0.0045), line(o2, 0.0020) * 0.8));
        float way = atan(at_.y - 0.5, at_.x - half_.x) / 6.2832, gleam = exp(-pow((fract(way - t * 0.07) - 0.5) * 16.0, 2.0));
        c += vec3(1.0, 0.86, 0.6) * behind * gleam * (line(o1, 0.0065) * 0.9 + smoothstep(0.03, 0.0, abs(o1)) * 0.12);
        for (int i = 0; i < 22; i++) {                                // embers
            float n = float(i), life = fract(t * (0.035 + 0.05 * hash(vec2(n, 4.0))) + hash(vec2(n, 6.0)));
            vec2 at = vec2(hash(vec2(n, 1.0)) * wide + 0.03 * sin(t * 0.8 + n * 2.0), 1.05 - life * 1.0);
            c += vec3(1.0, 0.55, 0.22) * drawn * min(1.0, t * 0.5) * sin(life * 3.1416) * 0.85 * (1.0 - smoothstep(0.0014, 0.0040 + 0.0050 * hash(vec2(n, 12.0)), length(at_ - at)));
        }
        c = mix(c, gold, behind * max(1.0 - smoothstep(0.015 - px, 0.015 + px, gem), line(knot, 0.0036)));
    } else if (is(7.0)) {   // stories: film
        float e = 0.5 - abs(tc.y - 0.5);
        c *= 1.0 + still * 0.045 * (noise(vec2(t * 9.0, 1.0)) - 0.5);
        float leak = exp(-pow((tc.x - 0.5 - 0.62 * sin(t * 0.13)) * 3.2, 2.0)) * smoothstep(0.75, 0.05, tc.y);
        c += mix(key.rgb, vec3(1.0, 0.62, 0.32), 0.6) * drawn * leak * 0.13;
        c = mix(c, deep.rgb * 0.55, behind * (1.0 - smoothstep(0.115 - px, 0.115 + px, e)));
        c = mix(c, key.rgb, behind * line(e - 0.115, 0.003));
        vec2 hole = abs(vec2(fract((at_.x + t * 0.022) / 0.072) * 0.072 - 0.036, e - 0.056)) - vec2(0.013, 0.017);
        float cutout = length(max(hole, 0.0)) + min(max(hole.x, hole.y), 0.0) - 0.006;
        c = mix(c, mix(key.rgb, vec3(1.0, 0.93, 0.82), 0.6) * 0.62, behind * 0.85 * (1.0 - smoothstep(-px, px, cutout)));
    } else if (is(8.0)) {   // comics, comedy: printed dots
        vec2 g = mat2(0.7071, -0.7071, 0.7071, 0.7071) * at_ / 0.021;
        c = mix(c, mix(vec3(l), floor(c * 5.0 + 0.5) / 5.0, 1.25), 0.60 * still);      // flat inks
        float size = 0.72 * smoothstep(0.86, 0.16, cut) * (0.55 + 0.45 * (1.0 - l)) * (1.0 + 0.24 * sin(length(h) * 13.0 - t * 1.7));
        c = mix(c, key.rgb * (0.55 + 0.45 * l), behind * 0.9 * (1.0 - smoothstep(size - px / 0.021, size + px / 0.021, length(fract(g) - 0.5))));
        float g1 = (cut - 0.46) * wide, g2 = (tc.y + (tc.x - 0.5) * 0.16 - 0.60) + (cut < 0.46 ? 9.0 : 0.0);
        float gutter = min(abs(g1), abs(g2));
        c = mix(c, vec3(0.03), drawn * (1.0 - smoothstep(0.0165 - px, 0.0165 + px, gutter)));
        c = mix(c, vec3(0.97, 0.95, 0.90), drawn * (1.0 - smoothstep(0.0095 - px, 0.0095 + px, gutter)));
    } else if (is(9.0)) {
        vec2 g = (0.5 - abs(fract(at_ / 0.25) - 0.5)) * 0.25; float gap = min(g.x, g.y);
        c *= 1.0 - drawn * 0.30 * piece;
        c += drawn * 0.16 * (1.0 - smoothstep(0.004, 0.011, gap)) * step(fract(at_.x / 0.25) + fract(at_.y / 0.25), 1.0);   // each has an edge that catches light
        c = mix(c, deep.rgb * 0.5, drawn * (1.0 - smoothstep(0.0035 - px, 0.0035 + px, gap)));
    } else if (is(10.0)) {  // detectives, crime: black and white, light through a blind
        float grey = smoothstep(0.03, 0.80, l), slat = abs(fract((at_.y + at_.x * (scrimSide > 0.0 ? 0.22 : -0.22)) / 0.105) - 0.5) * 2.0;
        vec3 bw = mix(deep.rgb * 0.4, vec3(1.0, 0.97, 0.92), grey);
        float light = smoothstep(0.42 - px * 14.0, 0.42 + px * 14.0, slat) * smoothstep(0.30, 0.50, from) * smoothstep(1.02, 0.70, from);
        float pass = exp(-pow((tc.x - (fract(t * 0.085) * 2.6 - 0.8)) * 4.0, 2.0));   // a car goes by outside
        light *= 0.85 + 0.9 * pass * min(1.0, t);
        bw *= mix(1.0, 0.42 + 0.95 * light, still * (0.85 - 0.45 * front));
        vec2 fall_ = vec2((at_.x + at_.y * 0.10) * 85.0, 0.0); float lane = floor(fall_.x), speed_ = 1.1 + 0.9 * hash(vec2(lane, 2.0));
        float drop = fract(at_.y * 0.8 - t * speed_ + hash(vec2(lane, 6.0)) * 7.0);
        bw += vec3(0.75, 0.82, 0.90) * drawn * 0.30 * (1.0 - 0.6 * front) * step(0.52, hash(vec2(lane, 14.0))) * smoothstep(0.86, 1.0, drop) * (1.0 - smoothstep(0.10, 0.22, abs(fract(fall_.x) - 0.5)));
        c = mix(c, mix(bw, c, front * 0.28 * smoothstep(0.35, 0.9, reveal)), 0.95 * still);
    } else if (is(11.0)) {  // fighters, heroes, anime: a burst behind them
        float r = length(h), ray = abs(fract(atan(h.y, h.x) / 6.2832 * 18.0 + 0.25 + t * 0.10) - 0.5) * 2.0, soft = px / max(0.02, r) * 6.0;
        c = mix(c, c * 0.45 + key.rgb * (0.30 + l * 0.5), behind * 0.72 * smoothstep(1.35, 0.25, r) * smoothstep(0.02, 0.16, r) * smoothstep(0.5 - soft, 0.5 + soft, ray));
        float a_ = atan(h.y, h.x) / 6.2832 * 150.0, spoke = floor(a_), jump = floor(t * 7.0);
        float reach = 0.50 + 0.34 * hash(vec2(mod(spoke, 150.0), 3.0 + mod(jump, 50.0)));
        float ink_ = step(0.45, hash(vec2(mod(spoke, 150.0), 8.0))) * (1.0 - smoothstep(0.0, 0.5, abs(fract(a_) - 0.5) / max(0.02, (r - reach) * 1.6)));
        c = mix(c, mix(key.rgb, vec3(1.0), 0.72), behind * step(reach, r) * ink_ * 0.62);
    } else if (is(13.0)) {
        float split = still * (0.0025 + 0.010 * torn) * (1.0 - front * 0.8);
        c.r = mix(c.r, texture(art, clamp(p + vec2(split, 0.0), 0.001, 0.999)).r, 0.9 * still);
        c.b = mix(c.b, texture(art, clamp(p - vec2(split, 0.0), 0.001, 0.999)).b, 0.9 * still);
        c = mix(c, mix(vec3(0.0, 0.95, 1.0), vec3(1.0, 0.05, 0.55), step(0.5, hash(vec2(floor(tc.y * 46.0), 21.0)))) * (0.25 + l), torn * still * 0.42);
        c += vec3(0.10, 0.22, 0.26) * drawn * exp(-pow((tc.y - fract(t * 0.13) * 1.4 + 0.2) * 22.0, 2.0)) * (1.0 - front * 0.5);
        vec3 neon = mix(vec3(0.02, 0.42, 0.62), vec3(0.72, 0.02, 0.48), smoothstep(0.25, 0.75, tc.x + (tc.y - 0.5) * 0.5));
        c = mix(c, neon * (0.12 + 1.35 * l), still * 0.52 * smoothstep(0.62, 0.08, l) * (1.0 - front * 0.35));
        vec2 b_ = vec2(at_.x, tc.y); float nb = floor(t * 0.5);
        for (int i = 0; i < 5; i++) {                                  // loose frames of light
            float n = float(i); vec2 o_ = vec2(hash(vec2(n, nb + 1.0)) * wide, hash(vec2(n, nb + 2.0))), z_ = vec2(0.03 + 0.12 * hash(vec2(n, nb + 3.0)), 0.008 + 0.028 * hash(vec2(n, nb + 4.0)));
            vec2 q_ = abs(b_ - o_) - z_; float e_ = max(q_.x, q_.y);
            c = mix(c, mod(n, 2.0) < 0.5 ? vec3(0.0, 0.95, 1.0) : vec3(1.0, 0.10, 0.60), behind * 0.85 * line(e_, 0.0028));
        }
        c *= 1.0 - still * 0.16 * step(0.5, fract(tc.y / px / 4.0)) * (1.0 - front * 0.6);
    } else if (is(14.0)) {
        vec2 g = fract(at_ / 0.030);
        c = mix(c, floor(c * 8.0 + 0.5 + (mod(floor(at_.x / 0.0075) + floor(at_.y / 0.0075), 2.0) - 0.5) * 0.5) / 8.0, still * (1.0 - 0.6 * front));
        c *= 1.0 - torn * still * 0.18 * max(step(0.90, g.x), step(0.90, g.y));
    } else if (is(15.0)) {  // racing, sports: everything but the subject rushes by
        vec3 blur = vec3(0.0);
        for (int i = 0; i < 9; i++) blur += texture(art, clamp(p + vec2((float(i) - 4.0) * 0.011, 0.0), 0.001, 0.999)).rgb;
        c = mix(c, blur / 9.0, still * 0.85 * (1.0 - front));
        float y = at_.y + (at_.x - wide * 0.5) * (scrimSide > 0.0 ? 0.10 : -0.10), row = floor(y * 64.0);
        float pick = hash(vec2(row, 5.0)), start = fract(hash(vec2(row, 11.0)) - t * (0.35 + 0.65 * hash(vec2(row, 23.0)))) * 1.9 - 0.7, run = 0.12 + 0.5 * hash(vec2(row, 17.0));
        float along = (from - start) / run, streak = step(0.60, pick) * step(0.0, along) * step(along, 1.0) * along * line(fract(y * 64.0) / 64.0 - 0.0078, 0.0024 + 0.0040 * hash(vec2(row, 29.0)));
        c = mix(c, mix(key.rgb, vec3(1.0), 0.45), behind * streak * 0.9);
        vec2 f_ = vec2((cut - 0.40) * wide, at_.y - t * 0.035) / 0.027;   // the flag's two rows
        float inside = step(0.0, f_.x) * step(f_.x, 3.0), square = mod(floor(f_.x) + floor(f_.y), 2.0);
        c = mix(c, square < 0.5 ? vec3(0.95) : vec3(0.03), behind * inside * 0.92);
        c = mix(c, key.rgb, behind * max(line(f_.x + 0.35, 0.22), line(f_.x - 3.35, 0.22)));
    } else if (is(16.0)) {  // strategy, history: a map, its contours around the subject
        vec2 m = at_ * 1.5; float s = 0.002;
        float up = cloud(m) * 1.3 + mov(p) * 0.8;
        float gx = cloud(m + vec2(s, 0)) * 1.3 + mov(p + vec2(s / 1.5 * span.x / wide, 0)) * 0.8 - up;
        float gy = cloud(m + vec2(0, s)) * 1.3 + mov(p + vec2(0, s / 1.5 * span.y)) * 0.8 - up;
        float steepness = max(length(vec2(gx, gy)) * 1.5 / s, 0.35), k = up * 15.0 + t * 0.10, n = floor(k + 0.5);
        float iso = line((k - n) / 15.0 / steepness, mod(n, 4.0) < 0.5 ? 0.0036 : 0.0018);
        vec2 g = abs(fract(at_ / 0.25) - 0.5) * 0.25;                  // crosses where a grid would meet
        float cross_ = max(line(g.x, 0.0018) * step(g.y, 0.011), line(g.y, 0.0018) * step(g.x, 0.011));
        c = mix(c, mix(deep.rgb, key.rgb, l) , behind * 0.42);
        float turn_ = t * 0.16, since = fract(turn_);                  // a ping, somewhere else each time
        vec2 where = vec2((0.25 + 0.5 * hash(vec2(floor(turn_), 3.0))) * wide, 0.2 + 0.6 * hash(vec2(floor(turn_), 7.0)));
        float far = length(at_ - where);
        c += key.rgb * behind * min(1.0, t) * (1.0 - since) * (line(far - since * 0.38, 0.004) + 0.8 * (1.0 - smoothstep(0.005, 0.005 + px, far)));
        vec3 pale = mix(key.rgb, vec3(1.0, 0.95, 0.82), 0.55);
        c = mix(c, pale, behind * max(iso * 0.62, cross_ * 0.9));
        vec2 b_ = vec2(wide, 1.0) * 0.5 - abs(at_ - vec2(wide, 1.0) * 0.5); float e_ = min(b_.x, b_.y);   // a scale round the edge
        float along_ = b_.x < b_.y ? at_.y : at_.x, band_ = step(0.022, e_) * step(e_, 0.034);
        c = mix(c, mod(floor(along_ / 0.0625), 2.0) < 0.5 ? pale : deep.rgb, behind * band_ * 0.95);
        c = mix(c, pale, behind * max(line(e_ - 0.022, 0.0022), max(line(e_ - 0.034, 0.0022), line(e_ - 0.044, 0.0016))));
        vec2 n_ = at_ - vec2(scrimSide > 0.0 ? 0.20 : wide - 0.20, 0.21); float sway = 0.22 * sin(t * 0.35) + 0.05 * sin(t * 1.3), rr = length(n_);   // a compass
        n_ = vec2(n_.x * cos(sway) - n_.y * sin(sway), n_.x * sin(sway) + n_.y * cos(sway));
        vec2 m_ = abs(n_); float star = min(m_.x * 5.2 + m_.y, m_.x + m_.y * 5.2) - 0.105;
        vec2 di = abs(vec2(n_.x + n_.y, n_.x - n_.y) * 0.7071); float star2 = min(di.x * 4.6 + di.y, di.x + di.y * 4.6) - 0.062;
        float rose = max(1.0 - smoothstep(-px * 3.0, px * 3.0, star), (1.0 - smoothstep(-px * 3.0, px * 3.0, star2)) * 0.6);
        float half_ = step(0.0, n_.x * n_.y) * 0.55;                   // each point light on one side
        c = mix(c, deep.rgb, drawn * 0.45 * (1.0 - smoothstep(0.120, 0.124, rr)));
        c = mix(c, pale, drawn * max(line(rr - 0.088, 0.0026), line(rr - 0.122, 0.0020)));
        c = mix(c, n_.y < 0.0 && m_.x < 0.02 ? mix(key.rgb, vec3(1.0, 0.35, 0.2), 0.6) * (1.0 - half_) : pale * (1.0 - half_), drawn * rose);
    } else if (is(17.0)) {  // quiet, homely games: a brush, and warm light
        float brush = cloud(vec2(at_.x * 1.6 + at_.y * 0.5, at_.y * 9.0)) * 0.26 + cloud(at_ * 14.0) * 0.05;
        vec2 q = min(tc, 1.0 - tc) * vec2(wide, 1.0);
        float paint = smoothstep(0.0, 0.03, from * wide - 0.16 * wide - brush * wide * 0.8) * smoothstep(0.0, 0.02, min(q.y, (1.0 - from) * wide) + 0.045 - brush * 0.55);
        c = mix(vec3(l), c, 1.0 + 0.16 * still);
        c += vec3(1.0, 0.72, 0.42) * 0.13 * still * smoothstep(1.1, 0.0, length((tc - vec2(scrimSide > 0.0 ? 0.0 : 1.0, 0.0)) * vec2(wide, 1.0)));
        for (int i = 0; i < 16; i++) {
            float n = float(i); vec2 at = vec2(hash(vec2(n, 1.0)) * wide + 0.05 * sin(t * 0.25 + n * 1.7), 1.1 - fract(1.1 - hash(vec2(n, 2.0)) * 0.9 + t * (0.022 + 0.030 * hash(vec2(n, 8.0)))) * 1.2); float r = 0.018 + 0.040 * hash(vec2(n, 3.0));
            if (mod(n, 2.0) < 0.5) {                                     // every other one is a leaf
                float a_ = t * (0.25 + 0.3 * hash(vec2(n, 4.0))) + n; vec2 v = vec2(hash(vec2(n, 1.0)) * wide + 0.09 * sin(t * 0.5 + n), fract(hash(vec2(n, 2.0)) + t * (0.018 + 0.02 * hash(vec2(n, 8.0)))) * 1.2 - 0.1);
                v = at_ - v; v = vec2(v.x * cos(a_) - v.y * sin(a_), v.x * sin(a_) + v.y * cos(a_)); v.y *= 1.0 + 0.6 * sin(t * 0.8 + n * 3.0);
                float z_ = 0.021 + 0.018 * hash(vec2(n, 9.0)), leaf = length(vec2(v.x, abs(v.y) + z_ * 0.75)) - z_ * 1.25;
                c = mix(c, mix(mix(key.rgb, vec3(0.98, 0.62, 0.30), 0.55), vec3(1.0, 0.92, 0.75), smoothstep(0.0012, 0.0, abs(v.y))), drawn * 0.92 * (1.0 - smoothstep(-px, px, leaf)));
                continue;
            }
            c += mix(key.rgb, vec3(1.0, 0.85, 0.6), 0.6) * behind * (0.15 + 0.11 * sin(t * 0.9 + n * 2.3)) * (1.0 - smoothstep(r * 0.80, r, length(at_ - at)));
        }
        c = mix(c, mix(deep.rgb, c, 0.10), still * (1.0 - paint));
    } else if (is(18.0)) {
        vec3 old = mix(vec3(0.13, 0.08, 0.04), vec3(0.93, 0.80, 0.58), smoothstep(0.0, 0.85, l)) * (0.82 + 0.3 * cloud(at_ * 7.0));
        c = mix(c, old, still * (torn < 0.0 ? 0.92 : 0.16));
        c = mix(c, vec3(0.93, 0.87, 0.75) * (0.75 + 0.4 * noise(at_ * 90.0)), drawn * step(0.0, torn) * (1.0 - smoothstep(0.012, 0.020, torn - noise(vec2(at_.y * 34.0, 2.0)) * 0.012)));
        vec2 b_ = vec2(wide, 1.0) * 0.5 - abs(at_ - vec2(wide, 1.0) * 0.5); float burn = min(b_.x, b_.y) - cloud(at_ * 6.0) * 0.085 + 0.012;
        c *= mix(1.0, smoothstep(-0.004, 0.050, burn), drawn * 0.94);
        c += vec3(1.0, 0.42, 0.10) * drawn * 0.40 * line(burn, 0.005) * (0.6 + 0.4 * noise(vec2(t * 2.0, at_.x * 9.0 + at_.y * 9.0)));
        float nail = length(at_ - vec2(scrimSide > 0.0 ? wide - 0.17 : 0.17, 0.17));
        c *= 1.0 - drawn * 0.7 * smoothstep(0.030, 0.008, nail - 0.004);
        c = mix(c, mix(vec3(0.16, 0.13, 0.11), vec3(0.85, 0.80, 0.72), smoothstep(0.014, 0.0, length(at_ - vec2(scrimSide > 0.0 ? wide - 0.175 : 0.165, 0.164)))), drawn * (1.0 - smoothstep(0.0135, 0.0135 + px, nail)));
        for (int i = 0; i < 10; i++) {                                // dust in the light
            float n = float(i); vec2 at = vec2(fract(hash(vec2(n, 1.0)) + t * (0.010 + 0.016 * hash(vec2(n, 5.0)))) * wide, hash(vec2(n, 2.0)) + 0.03 * sin(t * 0.5 + n));
            c += vec3(1.0, 0.85, 0.6) * drawn * step(0.0, torn) * min(1.0, t * 0.5) * 0.45 * (1.0 - smoothstep(0.001, 0.005, length(at_ - at)));
        }
        c *= 1.0 - drawn * 0.6 * step(torn, 0.0) * smoothstep(-0.05, 0.0, torn);
    }
    // The places a game happens in: their light and their weather.
    vec2 fine = at_; if (mode > 199.5) at_ = (floor(at_ / 0.0075) + 0.5) * 0.0075;
    if (is(19.0)) {         // snow and ice
        vec2 q = min(tc, 1.0 - tc) * vec2(wide, 1.0);
        c = mix(c, mix(vec3(l), c, 0.62) * vec3(0.88, 1.0, 1.13) + vec3(0.02, 0.035, 0.06), 0.45 * still);
        float ice = min(q.x, q.y) - cloud(at_ * 3.0) * 0.17 - abs(noise(at_ * 22.0 + noise(at_ * 9.0) * 4.0) - 0.5) * 0.10 + 0.02;   // it grows in from the edges
        vec3 rime = vec3(0.80, 0.91, 1.0) * (0.42 + 0.5 * pow(1.0 - abs(noise(at_ * vec2(46.0, 40.0) + cloud(at_ * 12.0) * 6.0) - 0.5) * 2.0, 5.0));
        c = mix(c, rime, drawn * 0.62 * (1.0 - smoothstep(-0.05, 0.05, ice)));
        c += vec3(0.75, 0.88, 1.0) * behind * 0.55 * motes(at_ * 26.0 + vec2(sin(t * 0.4 + at_.y * 3.0) * 0.8 - t * 0.5, -t * 1.7), 0.10);
        c += vec3(0.85, 0.94, 1.0) * behind * 0.70 * motes(at_ * 15.0 + vec2(sin(t * 0.5 + at_.y * 2.0) * 0.7 - t * 0.5, -t * 1.5), 0.11);
    } else if (is(20.0)) {  // under the sea
        vec3 water = mix(vec3(0.10, 0.52, 0.58), vec3(0.00, 0.07, 0.16), smoothstep(-0.1, 1.0, tc.y));
        c = mix(c, water * (0.25 + 1.9 * l), still * 0.42 * (1.0 - 0.5 * front)); c = mix(c, water * 0.55, still * 0.30 * (1.0 - d));
        vec2 v = vec2(at_.x - wide * 0.5 - 0.15 * look.x, at_.y + 0.55); float a_ = v.x / v.y;
        c += vec3(0.45, 0.95, 0.92) * still * 0.42 * pow(noise(vec2(a_ * 9.0 + t * 0.10, t * 0.22)) * 0.6 + noise(vec2(a_ * 23.0 - t * 0.16, t * 0.3)) * 0.4, 2.2) * smoothstep(1.0, 0.0, tc.y) * (1.0 - 0.5 * front);
        vec2 k = at_ * 5.5; k += vec2(sin(k.y * 1.3 + t * 0.7), cos(k.x * 1.1 - t * 0.6)) * 0.6;
        c += vec3(0.55, 1.0, 0.95) * still * (0.05 + 0.30 * front * l) * pow(max(0.0, 1.0 - abs(noise(k + t * 0.25) - noise(k * 1.07 + 9.0 - t * 0.2)) * 2.0), 9.0);   // light through the waves
    } else if (is(21.0)) {  // desert
        c = mix(c, mix(vec3(l), c, 0.60) * vec3(1.16, 0.98, 0.74) + vec3(0.05, 0.025, 0.0), 0.42 * still);
        vec2 sun = (tc - vec2(scrimSide > 0.0 ? 0.30 : 0.70, 0.02)) * vec2(wide, 1.0);
        c += vec3(1.0, 0.74, 0.38) * still * (0.42 * exp(-dot(sun, sun) * 5.0) + 0.10) * (1.0 - 0.6 * front);
        float gust = 0.55 + 0.45 * sin(t * 0.5 + at_.x);
        float sand = cloud(vec2(at_.x * 1.5 - t * 0.55, at_.y * 16.0 + sin(at_.x * 2.0) * 1.5)) * smoothstep(0.35, 1.0, tc.y + 0.10 * noise(vec2(at_.x * 2.0 - t * 0.3, 3.0)));
        c = mix(c, vec3(0.90, 0.67, 0.40), behind * clamp(sand * 1.25 * gust, 0.0, 0.85));
    } else if (is(22.0)) {  // old Japan: a red sun, ink, blossom
        float disc = length(h - vec2(0.0, -0.10)) - 0.36;
        c = mix(c, mix(vec3(l), c, 0.45), still * 0.7);
        c = mix(c, vec3(0.78, 0.09, 0.08) * (0.55 + 0.75 * l), behind * 0.88 * (1.0 - smoothstep(-px, px * 2.0, disc)));
        float ink = from * wide - 0.30 * wide - cloud(vec2(at_.x * 1.2, at_.y * 13.0)) * 0.42 - noise(vec2(at_.x * 5.0, at_.y * 90.0)) * 0.08;
        c = mix(c, vec3(0.020, 0.018, 0.020), drawn * 0.93 * (1.0 - smoothstep(-0.02, 0.02, ink)));
    } else if (is(23.0)) {  // steam and iron: wheels turn behind it, the furnace glows from below
        c = mix(c, mix(vec3(l), c, 0.55) * vec3(1.12, 0.95, 0.74), 0.40 * still);
        vec2 g = vec2(scrimSide > 0.0 ? wide - at_.x : at_.x, at_.y);
        float w1 = gear(g - vec2(0.24, 0.24), 0.26, 16.0, t * 0.16), w2 = gear(g - vec2(0.635, 0.395), 0.145, 9.0, -t * 0.16 * 16.0 / 9.0 + 0.17), w3 = gear(g - vec2(0.12, 0.80), 0.31, 19.0, -t * 0.13);
        float w = min(w1, min(w2, w3)); vec3 brass = mix(key.rgb, vec3(0.86, 0.58, 0.28), 0.75);
        c = mix(c, brass * (0.17 + 0.10 * noise(g * 40.0)), behind * 0.90 * (1.0 - smoothstep(-px, px, w)));
        c += brass * behind * 0.75 * line(w, 0.003);
        c += vec3(1.0, 0.42, 0.10) * still * (0.30 + 0.08 * noise(vec2(t * 2.2, 1.0))) * smoothstep(0.55, 1.05, tc.y) * (0.4 + l);
        float puff = cloud(at_ * vec2(2.2, 1.6) + vec2(sin(t * 0.2) * 0.3, t * 0.30)); 
        c = mix(c, vec3(0.86, 0.82, 0.76) * (0.35 + 0.5 * l), behind * 0.80 * smoothstep(0.50, 0.80, puff + 0.28 * (tc.y - 0.6)));
    } else if (is(24.0)) {  // under the ground: rock all round, and one lantern
        float flick = 0.88 + 0.12 * noise(vec2(t * 4.0, 2.0)), rock = length((tc - hub) * vec2(wide * 0.62, 0.92)) + (cloud(at_ * 3.4) - 0.5) * 0.42 + abs(noise(at_ * 11.0) - 0.5) * 0.10;
        float light = smoothstep(0.62, 0.0, length((tc - hub) * vec2(wide * 0.75, 1.0)) / flick);
        c = mix(c, c * vec3(1.18, 0.94, 0.66), 0.7 * still) * mix(1.0, 0.25 + 1.15 * light, still);
        vec3 stone = vec3(0.075, 0.060, 0.052) * (0.5 + 1.1 * cloud(at_ * 9.0)) + vec3(0.34, 0.20, 0.09) * light * pow(1.0 - abs(noise(at_ * 8.0) - 0.5) * 2.0, 4.0);
        float wall = smoothstep(0.50, 0.53, rock);
        c = mix(c, stone, drawn * wall * (1.0 - 0.75 * front));
        c += vec3(1.0, 0.62, 0.25) * drawn * 0.28 * flick * (1.0 - smoothstep(0.0, 0.05, abs(rock - 0.505))) * (1.0 - front);
        c += vec3(1.0, 0.75, 0.42) * drawn * light * 0.65 * motes(at_ * 17.0 + vec2(sin(t * 0.2) * 0.8, t * 0.14), 0.06);
    } else if (is(25.0)) {  // gods and heroes: light from above, stone cracked with gold
        vec2 v = turned(at_ - vec2(scrimSide > 0.0 ? wide * 0.35 : wide * 0.65, -0.35), scrimSide > 0.0 ? 0.35 : -0.35); float beam = v.x / (v.y + 0.35);
        c = mix(c, c * vec3(1.10, 1.0, 0.84), still);
        c += vec3(1.0, 0.86, 0.55) * still * 0.50 * pow(noise(vec2(beam * 7.0 + t * 0.05, 1.0 + t * 0.06)), 1.8) * smoothstep(1.15, 0.0, tc.y) * (1.0 - 0.7 * front);
        vec2 q = at_ * 3.1 + (vec2(cloud(at_ * 5.0), cloud(at_ * 5.0 + 8.0)) - 0.5) * 0.7, g = floor(q); float n1 = 9.0, n2 = 9.0;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            vec2 o = vec2(float(x), float(y)); float e_ = length(o + vec2(hash(g + o), hash(g + o + 5.0)) - fract(q));
            if (e_ < n1) { n2 = n1; n1 = e_; } else n2 = min(n2, e_);
        }
        float crack = n2 - n1, slab = 1.0 - smoothstep(0.36, 0.56, from + (cloud(at_ * 2.0) - 0.5) * 0.25);
        c = mix(c, vec3(0.30, 0.28, 0.25) * (0.40 + 0.55 * cloud(at_ * 13.0)), behind * slab * 0.88);
        c = mix(c, vec3(1.0, 0.78, 0.36) * (0.75 + 0.35 * sin(t * 0.8 + at_.x * 3.0 + at_.y * 5.0)), behind * slab * (1.0 - smoothstep(0.012, 0.030, crack)));
        c += vec3(1.0, 0.86, 0.5) * drawn * 0.6 * motes(at_ * 14.0 + vec2(t * 0.10, sin(t * 0.2) * 0.5 - t * 0.05), 0.055);
    } else if (is(26.0)) {  // an old house at night: the moon through a tall window
        c = mix(c, mix(vec3(l), c, 0.42) * vec3(0.74, 0.88, 1.12), 0.55 * still);
        vec2 v = vec2(at_.x - hub.x * wide + (at_.y - 0.5) * 0.55, at_.y - 0.44); float sway = 0.012 * sin(t * 0.6);
        vec2 pane = abs(fract(vec2(v.x / 0.30 + 0.5, v.y / 0.27 + 0.5)) - 0.5) * vec2(0.30, 0.27);
        float glass = smoothstep(0.010, 0.022, 0.150 - pane.x) * smoothstep(0.010, 0.022, 0.135 - pane.y) * smoothstep(0.455, 0.440, abs(v.x)) * smoothstep(0.415, 0.400, abs(v.y));
        float branch = smoothstep(0.030, 0.0, abs(noise(vec2(v.x * 5.0 + sway * 40.0 * v.y, v.y * 3.0)) - 0.5) - 0.012);
        c *= mix(1.0, 0.30 + 1.05 * glass * (1.0 - 0.55 * branch), still * (1.0 - 0.45 * front));
        c += vec3(0.50, 0.66, 0.95) * still * 0.075 * glass * (1.0 - branch);
        c = mix(c, vec3(0.42, 0.50, 0.62) * (0.25 + 0.5 * l), behind * 0.85 * smoothstep(0.42, 0.85, cloud(vec2(at_.x * 1.6 - t * 0.06, at_.y * 4.0 + t * 0.02)) + 0.75 * (tc.y - 0.75)));
        c += vec3(0.75, 0.85, 1.0) * drawn * glass * 0.5 * motes(at_ * 16.0 + vec2(t * 0.05, -t * 0.08), 0.05);
    } else if (is(27.0)) {  // war: smoke, and lights that search the sky
        c = mix(c, mix(vec3(l), c, 0.38) * vec3(1.04, 1.0, 0.88), 0.50 * still);
        for (int i = 0; i < 2; i++) {
            float n = float(i); vec2 v = at_ - vec2(wide * (0.30 + 0.45 * n), 1.12); float a_ = atan(v.x, -v.y) - (n < 0.5 ? 0.30 : -0.35) - 0.32 * sin(t * (0.23 + 0.08 * n) + n * 2.0);
            c += vec3(0.95, 0.96, 0.84) * behind * 0.30 * (1.0 - smoothstep(0.045, 0.075, abs(a_))) * smoothstep(1.6, 0.2, length(v));
        }
        float smoke = cloud(vec2(at_.x * 1.3 - t * 0.055, at_.y * 2.1 + t * 0.03)) * 0.65 + cloud(vec2(at_.x * 2.9 - t * 0.10, at_.y * 3.6 + t * 0.05)) * 0.35;
        c = mix(c, vec3(0.17, 0.165, 0.15) * (0.7 + 0.8 * l), behind * 0.90 * smoothstep(0.42, 0.72, smoke + 0.32 * (tc.y - 0.45)));
        vec2 v = turned(at_, 0.42); float lane = floor(v.y * 24.0), run = fract(v.x * 0.42 - t * (0.75 + 0.5 * hash(vec2(lane, 3.0))) + hash(vec2(lane, 8.0)));
        c += vec3(1.0, 0.70, 0.32) * behind * step(0.90, hash(vec2(lane, 5.0 + floor(t * 0.35)))) * smoothstep(0.93, 1.0, run) * line((fract(v.y * 24.0) - 0.5) / 24.0, 0.0035);
    } else if (is(28.0)) {  // after the end: ash comes down, embers go up
        c = mix(c, mix(vec3(l), c, 0.42) * vec3(1.12, 0.96, 0.80), 0.45 * still);
        float haze = cloud(vec2(at_.x * 1.4 - t * 0.04, at_.y * 2.4)); 
        c = mix(c, mix(vec3(0.42, 0.20, 0.08), key.rgb * 0.5, 0.2) * (0.6 + 0.9 * l), behind * 0.85 * smoothstep(0.30, 1.05, tc.y + (haze - 0.5) * 0.9));
        c += vec3(1.0, 0.36, 0.07) * still * (0.20 + 0.05 * sin(t * 1.3)) * smoothstep(0.62, 1.1, tc.y);
        c += vec3(1.0, 0.50, 0.14) * drawn * 1.0 * motes(at_ * 15.0 + vec2(sin(t * 0.7 + at_.y * 4.0) * 0.6, t * 1.1), 0.065) * (0.6 + 0.4 * noise(vec2(t * 3.0, at_.x * 9.0)));
        c = mix(c, vec3(0.60, 0.57, 0.53), behind * 0.65 * motes(at_ * 20.0 + vec2(sin(t * 0.3 + at_.y * 2.0) * 0.9 - t * 0.25, -t * 0.55), 0.10));
    } else if (is(29.0)) {  // forest: sun through the leaves
        c = mix(c, c * vec3(0.98, 1.06, 0.86), 0.7 * still);
        vec2 v = turned(at_ - vec2(scrimSide > 0.0 ? 0.0 : wide, 0.0), scrimSide > 0.0 ? 0.62 : -0.62); vec2 b = at_ + vec2(0.012 * sin(t * 0.7 + at_.y * 3.0), 0.010 * cos(t * 0.6 + at_.x * 3.0));
        float shaft = pow(noise(vec2(v.x * 6.0 + t * 0.04, 4.0 + t * 0.05)) * 0.65 + noise(vec2(v.x * 17.0, 8.0 - t * 0.06)) * 0.35, 2.0);
        c += vec3(1.0, 0.93, 0.56) * still * 0.72 * shaft * smoothstep(1.35, 0.1, length(at_ - vec2(scrimSide > 0.0 ? 0.0 : wide, 0.0))) * (1.0 - 0.6 * front);
        float crown = cloud(b * 4.6) * 0.8 + cloud(b * 15.0) * 0.35, away_ = min(at_.y * 1.15, 1.10 * from * wide + 0.10);   // boughs over the top and on the words' side
        float bough = smoothstep(0.02, -0.02, away_ + 0.17 - crown * 0.62);
        c = mix(c, vec3(0.018, 0.048, 0.022) + vec3(0.12, 0.17, 0.04) * smoothstep(0.55, 0.8, noise(b * 34.0)), drawn * bough * 0.95);
        c += vec3(1.0, 0.96, 0.62) * drawn * 0.65 * (1.0 - bough) * motes(at_ * 15.0 + vec2(sin(t * 0.3 + at_.y * 3.0) * 0.6 - t * 0.12, sin(t * 0.21) * 0.6), 0.055);
    } else if (is(30.0)) {  // the city at night, through a wet window
        c = mix(c, mix(vec3(l), c, 0.85) * vec3(0.80, 0.92, 1.12), 0.40 * still);
        for (int i = 0; i < 12; i++) {             // its lights, out of focus
            float n = float(i), r = 0.045 + 0.060 * hash(vec2(n, 3.0)); vec2 at = vec2(hash(vec2(n, 1.0)) * 0.62 * wide, 0.12 + 0.72 * hash(vec2(n, 2.0)));
            float o = length(vec2(from * wide, at_.y) + apart * 6.0 - at); vec3 lamp = n < 4.0 ? vec3(1.0, 0.58, 0.22) : n < 8.0 ? key.rgb : vec3(0.95, 0.18, 0.28);
            c += lamp * behind * (0.26 + 0.07 * sin(t * (0.4 + 0.2 * n) + n)) * (1.0 - smoothstep(r * 0.86, r, o)) * (0.72 + 0.5 * smoothstep(r * 0.6, r * 0.9, o));
        }
        c *= 1.0 + 0.16 * drawn * torn;
        vec2 f = vec2((at_.x + at_.y * 0.07) * 95.0, 0.0); float lane = floor(f.x);
        c += vec3(0.65, 0.78, 0.95) * behind * 0.40 * step(0.45, hash(vec2(lane, 14.0))) * smoothstep(0.85, 1.0, fract(at_.y * 0.7 - t * (1.2 + 0.9 * hash(vec2(lane, 2.0))) + hash(vec2(lane, 6.0)) * 7.0)) * (1.0 - smoothstep(0.08, 0.2, abs(fract(f.x) - 0.5)));
    }
    if (grim) {             // horror: what the dark leaves of it
        vec2 q = min(tc, 1.0 - tc) * vec2(wide, 1.0);
        float eaten = smoothstep(0.02, 0.34, min(q.x, q.y) - (cloud(at_ * 2.4 + vec2(t * 0.045, -t * 0.03)) - 0.30) * (0.42 + 0.07 * sin(t * 0.7)));
        vec2 lamp_ = hub + vec2(0.10 * sin(t * 0.37) + 0.03 * sin(t * 1.3), 0.07 * sin(t * 0.53 + 1.0));   // one weak light, held by an unsteady hand
        float pool = smoothstep(0.62, 0.05, length((tc - lamp_) * vec2(wide * 0.72, 1.0)));
        float grain = hash(floor(tc / px * vec2(wide, 1.0) * 0.5) + mod(floor(t * 12.0), 64.0) * 7.0) - 0.5;
        c = mix(c, mix(vec3(l), c, 0.30) * vec3(0.86, 0.98, 1.0), 0.85 * still);      // the colour has gone out of it
        c *= mix(1.0, eaten * (0.16 + 1.10 * pool) * (1.0 + grain * 0.16), still);
        c *= 1.0 - 0.97 * out_ * still;
    }
    // room for the words
    float side = scrimSide == 0.0 ? 0.0 : smoothstep(0.62, 0.0, scrimSide < 0.0 ? tc.x : 1.0 - tc.x);
    float low = smoothstep(0.45, 1.0, tc.y);
    c = mix(c, deep.rgb, clamp(side * 0.86 + low * (scrimSide == 0.0 ? 0.92 : 0.55), 0.0, 0.94) * scrim);
    // weather close to the window, over the words' side too
    if (is(19.0)) c += vec3(0.92, 0.97, 1.0) * drawn * 0.50 * motes(at_ * 5.5 + vec2(sin(t * 0.6 + at_.y * 2.0) * 0.5 - t * 0.45, -t * 1.25), 0.13);
    else if (is(20.0)) for (int i = 0; i < 12; i++) {       // bubbles
        float n = float(i), r = 0.004 + 0.012 * hash(vec2(n, 3.0)), y = 1.06 - fract(hash(vec2(n, 2.0)) + t * (0.05 + 0.6 * r * 4.0)) * 1.14;
        vec2 v = at_ - vec2(hash(vec2(n, 1.0)) * wide + 0.012 * sin(t * 1.6 + n * 2.0 + y * 9.0), y); float o = length(v);
        c += vec3(0.70, 1.0, 1.0) * drawn * (0.55 * line(o - r, 0.0022) + 0.10 * step(o, r) + 0.8 * (1.0 - smoothstep(0.0, r * 0.28, length(v + r * 0.4))));
    }
    else if (is(22.0) || is(29.0)) for (int i = 0; i < 12; i++) {   // blossom, leaves
        float n = float(i), z = (is(22.0) ? 0.009 : 0.013) + 0.010 * hash(vec2(n, 9.0)), y = fract(hash(vec2(n, 2.0)) + t * (0.030 + 0.030 * hash(vec2(n, 8.0)))) * 1.2 - 0.1;
        vec2 v = at_ - vec2(fract(hash(vec2(n, 1.0)) + t * 0.012 + 0.05 * sin(t * 0.5 + n)) * wide, y);
        vec3 tint = is(22.0) ? vec3(1.0, 0.74, 0.78) : mix(vec3(0.42, 0.52, 0.13), vec3(0.88, 0.58, 0.16), hash(vec2(n, 6.0)));
        c = mix(c, tint, drawn * 0.92 * (1.0 - smoothstep(-px, px, leaf(v, t * (0.5 + 0.5 * hash(vec2(n, 4.0))) + n, z))));
    }
    at_ = fine;
    // the way in, one for each style
    float a = 1.0;
    if (reveal < 1.0) {
        if (is(0.0)) {          // slash: a cut runs across, its edge in the game's colour
            float x = (scrimSide > 0.0 ? 1.0 - tc.x : tc.x) + (tc.y - 0.5) * 0.25 / wide * (scrimSide > 0.0 ? -1.0 : 1.0);
            float at = reveal * 1.4 - 0.2;
            a = smoothstep(at, at - 0.004, x);
            c = mix(c, key.rgb, smoothstep(at - 0.05 * (1.0 - reveal) - 0.012, at - 0.05 * (1.0 - reveal) - 0.008, x));
        } else if (is(1.0)) {   // hush: light blooms out of the subject
            float r = length((tc - 0.5 - (aim - anchor) / span) * vec2(wide, 1.0)) / (wide + 0.6);
            a = smoothstep(reveal * 1.6, reveal * 1.6 - 0.6, r);
            c += key.rgb * (1.0 - reveal) * 0.55 * a;
        } else if (is(2.0)) {   // monolith: two doors
            float x = abs(tc.x - 0.5) * 2.0;
            a = smoothstep(reveal, reveal - 0.003, x);
            c = mix(c, key.rgb, smoothstep(reveal - 0.012, reveal - 0.009, x) * (1.0 - reveal));
            c *= 0.35 + 0.65 * reveal;
        } else if (is(4.0)) {      // the pieces come from above and below in turn
            float t = clamp(reveal * 1.8 - piece * 0.2, 0.0, 1.0);
            a = step(mod(piece, 2.0) < 0.5 ? tc.y : 1.0 - tc.y, t * t * (3.0 - 2.0 * t));
            c = mix(key.rgb, c, smoothstep(0.0, 0.5, t));
        } else if (is(9.0)) {      // tile after tile, each growing into its place
            vec2 g = floor(at_ / 0.25), q = abs(fract(at_ / 0.25) - 0.5);
            float t_ = clamp(reveal * 1.9 - from * 0.55 - hash(g) * 0.35, 0.0, 1.0);
            a = step(max(q.x, q.y), t_ * 0.5) * step(0.001, t_);
        } else if (is(5.0) || is(11.0)) {     // it opens from the subject
            float r = length(h) / (wide + 0.4), at = reveal * 1.15;
            a = 1.0 - smoothstep(at - 0.004, at, r);
            c = mix(c, key.rgb, smoothstep(at - 0.05 * (1.0 - reveal) - 0.006, at - 0.05 * (1.0 - reveal), r));
        } else if (is(7.0)) {      // the bars part
            float e = abs(tc.y - 0.5) * 2.0;
            a = smoothstep(reveal, reveal - 0.003, e);
            c = mix(c, key.rgb, smoothstep(reveal - 0.014, reveal - 0.010, e) * (1.0 - reveal));
        } else if (is(8.0)) {      // dots that grow until they are the picture
            vec2 g = mat2(0.7071, -0.7071, 0.7071, 0.7071) * at_ / 0.05;
            float size = clamp((reveal * 1.9 - from * 0.9) * 0.9, 0.0, 0.9);
            a = 1.0 - smoothstep(size - px / 0.05, size, length(fract(g) - 0.5) + 0.02);
            c = mix(key.rgb, c, smoothstep(0.35, 0.8, size));
        } else if (is(10.0)) {     // the blind opens
            float slat = abs(fract((at_.y + at_.x * (scrimSide > 0.0 ? 0.22 : -0.22)) / 0.105) - 0.5) * 2.0;
            a = smoothstep(1.0 - reveal * 1.1 - 0.05, 1.0 - reveal * 1.1, slat);
        } else if (is(12.0)) {     // it comes out of the dark in patches
            a = smoothstep(0.0, 0.25, reveal * 1.3 - cloud(at_ * 3.2) - length(h) * 0.05);
        } else if (is(13.0)) {     // rows that switch on
            a = step(hash(vec2(floor(tc.y * 46.0), floor(reveal * 9.0))), reveal * 1.25);
            c += vec3(0.0, 0.5, 0.55) * (1.0 - reveal) * a;
        } else if (is(14.0)) {     // blocks that switch on
            a = step(hash(floor(at_ / 0.060) + 5.0) * 0.6 + from * 0.4, reveal * 1.05);
        } else if (is(15.0)) {     // it rushes in
            float at = reveal * 1.3 + (hash(vec2(floor(tc.y * 40.0), 2.0)) - 0.5) * 0.35 * (1.0 - reveal);
            a = step(from, at);
            c = mix(c, key.rgb, smoothstep(at - 0.05, at, from) * (1.0 - reveal));
        } else if (is(6.0) || is(16.0) || is(17.0) || is(18.0)) {   // ink that spreads over paper
            float at = reveal * 1.5 - 0.25 - cloud(at_ * 4.0) * 0.25;
            a = smoothstep(at + 0.02, at - 0.02, from) ;
            c = mix(c, key.rgb * 0.8, smoothstep(at - 0.05, at, from) * (1.0 - reveal) * 0.8);
        } else if (is(19.0)) {     // the ice on it melts away from the middle
            float at = reveal * 1.5 - length(h) / (wide * 0.62) * 0.75 - cloud(at_ * 5.0) * 0.40 + 0.12;
            a = smoothstep(-0.16, -0.12, at);
            c = mix(vec3(0.82, 0.92, 1.0) * (0.55 + 0.45 * noise(at_ * 40.0)), c, smoothstep(-0.03, 0.10, at));
        } else if (is(20.0)) {     // it goes under
            float at = reveal * 1.16 - 0.06 + (0.018 * sin(at_.x * 7.0 + reveal * 9.0) + 0.010 * sin(at_.x * 17.0 - reveal * 14.0)) * (1.0 - reveal * 0.5);
            a = smoothstep(1.0 - at - px, 1.0 - at + px, tc.y);
            c += vec3(0.6, 1.0, 1.0) * line(tc.y - 1.0 + at, 0.012) * (1.0 - reveal);
        } else if (is(21.0)) {     // the wind blows the sand off it
            float at = reveal * 1.7 - (1.0 - from) * 0.75 - cloud(vec2(at_.x * 2.0 - reveal * 3.0, at_.y * 18.0)) * 0.75;
            a = smoothstep(-0.05, 0.05, at); c = mix(vec3(0.88, 0.66, 0.40), c, smoothstep(0.0, 0.30, at));
        } else if (is(22.0)) {     // strokes of a wide brush, one after the other
            float row = floor(tc.y * 6.0), dir = mod(row, 2.0) < 0.5 ? tc.x : 1.0 - tc.x;
            float at = reveal * 2.1 - row * 0.15 - dir - noise(vec2(at_.x * 3.0, at_.y * 70.0)) * 0.12;
            a = smoothstep(0.0, 0.015, at); c = mix(vec3(0.03, 0.025, 0.03), c, smoothstep(0.02, 0.22, at));
        } else if (is(23.0)) {     // an iris of iron plates
            float n = 8.0, a_ = atan(h.y, h.x) + reveal * 1.4, k = 6.2832 / n; a_ = mod(a_, k) - k * 0.5;
            float e_ = length(h) * cos(a_ - 0.25) - reveal * reveal * (wide + 0.5);
            a = 1.0 - smoothstep(-px, px, e_); c = mix(c, vec3(0.86, 0.58, 0.28), line(e_, 0.012) * (1.0 - reveal));
        } else if (is(24.0)) {     // somebody lights a lantern
            float glow = smoothstep(0.0, 0.25, reveal) * (0.75 + 0.25 * noise(vec2(reveal * 22.0, 1.0)));
            a = smoothstep(0.0, 0.35, reveal * 1.5 * (wide * 0.5 + 0.6) * glow - length(h)); c *= 0.35 + 0.65 * reveal; c += vec3(1.0, 0.55, 0.18) * (1.0 - reveal) * 0.35 * a;
        } else if (is(25.0)) {     // light comes down on it
            float at = reveal * 1.45 - tc.y - 0.12 * noise(vec2(at_.x * 6.0, 1.0));
            a = smoothstep(0.0, 0.35, at); c += vec3(1.0, 0.86, 0.55) * (1.0 - reveal) * 1.1 * (1.0 - smoothstep(0.0, 0.5, at)) * a;
        } else if (is(26.0)) {     // a door opens: a slit of light that widens
            float e_ = (tc.x - hub.x) * wide, w_ = reveal * reveal * wide * (1.0 + 0.25 * (tc.y - 0.5) * (1.0 - reveal));
            a = 1.0 - smoothstep(w_ - 0.004, w_, abs(e_)); c = mix(vec3(0.72, 0.82, 1.0) * (0.35 + l), c, smoothstep(0.0, 0.75, reveal));
        } else if (is(27.0)) {     // a flare
            a = smoothstep(0.0, 0.12, reveal); float white = 1.0 - smoothstep(0.08, 0.95, reveal);
            c = mix(c, vec3(1.0, 0.97, 0.88) * (0.25 + 0.95 * smoothstep(0.15, 0.55, l)), white * 0.70);
        } else if (is(28.0)) {     // it burns through
            float at = reveal * 1.35 - cloud(at_ * 3.6) * 0.95 - length(h) * 0.12 + 0.05;
            a = smoothstep(0.0, 0.006, at); c = mix(vec3(1.0, 0.45, 0.10) * 1.3, c, smoothstep(0.0, 0.035, at)); c *= mix(0.25 + 0.75 * smoothstep(0.02, 0.14, at), 1.0, reveal);
        } else if (is(29.0)) {     // leaves drawn aside
            float at = reveal * 1.5 - length(h) / (wide * 0.62) * 0.6 - cloud(at_ * 6.0) * 0.55 + 0.05;
            a = smoothstep(-0.10, -0.09, at); c = mix(vec3(0.05, 0.12, 0.04) * (0.6 + noise(at_ * 30.0)), c, smoothstep(0.0, 0.02, at));
        } else if (is(30.0)) {     // a wiper clears the window
            vec2 v = vec2(tc.x - 0.5, 1.15 - tc.y) * vec2(wide, 1.0); float a_ = atan(v.y, v.x) / 3.1416, at = reveal * 1.25 - 0.10;
            a = smoothstep(at + 0.003, at, a_); c = mix(c, vec3(0.03), line(a_ - at, 0.012) * (1.0 - reveal)); c += vec3(0.5, 0.7, 0.9) * 0.25 * (1.0 - reveal) * smoothstep(0.10, 0.0, at - a_) * a;
        } else {                   // poster: a flat block of colour slides over and leaves the picture
            float x = scrimSide > 0.0 ? 1.0 - tc.x : tc.x;
            a = step(x, min(1.0, reveal * 2.0));
            c = mix(key.rgb, c, step(x, reveal * 2.0 - 1.0));
        }
    }
    c += (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 200.0;   // no banding in the dark
    fragColor = vec4(clamp(c, 0.0, 1.0) * a, a) * qt_Opacity;
}

"""The living stage: looks at a game's wide art once and writes down how to stage it.

Out come a small depth map (red: how near, for the light and for what hides a title; green: what moves
as one piece) and a few numbers: where the subject is, which side is quiet, the picture's colours and one
of four styles (slash, hush, monolith, poster). No model and no extra library: plain Python on a copy
240 pixels wide, in a worker thread, once per picture. Kept in ~/.cache/cornerplay/stage/.
"""
import colorsys
import hashlib
import math
import threading
import time
from itertools import accumulate

from .config import CACHE_DIR, read_json, write_json
from .net import requests

DIR = CACHE_DIR / "stage"
VERSION = 1   # raise it when the analysis changes: pictures are then looked at again
KEEP = 2000   # pictures remembered; the oldest go first
W = 240
_one = threading.Lock()  # one picture at a time


# --- small maps: a flat list of floats, w wide -------------------------------------------------
def _box(a, w, r):
    """Mean over 2r+1 along each row; the edges repeat."""
    n, k, out = 2 * r + 1, 1 / (2 * r + 1), []
    for i in range(0, len(a), w):
        row = a[i:i + w]
        acc = list(accumulate([row[0]] * r + row + [row[-1]] * r, initial=0.0))
        out += [(q - p) * k for p, q in zip(acc, acc[n:])]
    return out


def _turn(a, w):
    return [v for col in zip(*[a[i:i + w] for i in range(0, len(a), w)]) for v in col]


def _both(a, w, f):
    h = len(a) // w
    out = _turn(f(_turn(f(a, w), w), h), h)
    time.sleep(0.001)  # let the window draw
    return out


def _mean(a, w, r):
    return _both(a, w, lambda x, n: _box(x, n, r)) if r > 0 else a


def _blur(a, w, sigma):
    """Three box blurs: a Gaussian, near enough."""
    r = max(1, round((math.sqrt(4 * sigma * sigma + 1) - 1) / 2))
    return _both(a, w, lambda x, n: _box(_box(_box(x, n, r), n, r), n, r))


def _reach(a, w, r, pick):
    """The largest (pick=max) or smallest value within r on each side, both ways."""
    def rows(x, n):
        out = []
        for i in range(0, len(x), n):
            row = x[i:i + n]
            pad = [row[0]] * r + row + [row[-1]] * r
            have = 1
            while have < 2 * r + 1:
                step = min(have, 2 * r + 1 - have)
                pad = list(map(pick, pad, pad[step:]))
                have += step
            out += pad[:n]
        return out
    return _both(a, w, rows)


def _norm(a, lo=0.02, hi=0.98):
    s = sorted(a)
    low, high = s[int(lo * (len(s) - 1))], s[int(hi * (len(s) - 1))]
    k = 1 / max(high - low, 1e-6)
    return [min(1.0, max(0.0, (v - low) * k)) for v in a]


def _guided(guide, p, w, r, eps):
    """p, with its borders moved onto the guide's own edges."""
    mi, mp = _mean(guide, w, r), _mean(p, w, r)
    ii, ip = _mean([v * v for v in guide], w, r), _mean([u * v for u, v in zip(guide, p)], w, r)
    a = [(xy - x * y) / (xx - x * x + eps) for xy, x, y, xx in zip(ip, mi, mp, ii)]
    b = [y - k * x for y, k, x in zip(mp, a, mi)]
    return [k * g + c for k, g, c in zip(_mean(a, w, r), guide, _mean(b, w, r))]


def _slopes(a, w):
    """Sobel, sideways and downwards."""
    h, gx, gy = len(a) // w, [], []
    rows = [a[i:i + w] for i in range(0, len(a), w)]
    for y in range(h):
        up, on, dn = rows[max(0, y - 1)], rows[y], rows[min(h - 1, y + 1)]
        s = [p + 2 * q + r for p, q, r in zip(up, on, dn)]
        d = [r - p for p, r in zip(up, dn)]
        s, d = [s[0]] + s + [s[-1]], [d[0]] + d + [d[-1]]
        gx += [q - p for p, q in zip(s, s[2:])]
        gy += [p + 2 * q + r for p, q, r in zip(d, d[1:], d[2:])]
    return gx, gy


def _shapes(near, w):
    """The connected areas of a map of booleans, as lists of positions."""
    seen, out, n = bytearray(len(near)), [], len(near)
    for start, on in enumerate(near):
        if not on or seen[start]:
            continue
        seen[start], area, todo = 1, [], [start]
        while todo:
            i = todo.pop()
            area.append(i)
            x = i % w
            for j, ok in ((i - 1, x > 0), (i + 1, x < w - 1), (i - w, i >= w), (i + w, i + w < n)):
                if ok and near[j] and not seen[j]:
                    seen[j] = 1
                    todo.append(j)
        out.append(area)
    return out


# --- the analysis --------------------------------------------------------------------------------
def study(img):
    """(depth, motion, w, facts) of a QImage: two flat lists 0-1 and what the stage needs to know."""
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QImage
    ratio = img.width() / img.height()
    w, h = W, max(40, round(W / ratio))
    small = img.scaled(w, h, Qt.IgnoreAspectRatio, Qt.SmoothTransformation).convertToFormat(QImage.Format_RGB888)
    raw, line = bytes(small.constBits()), small.bytesPerLine()
    raw = b"".join(raw[y * line:y * line + w * 3] for y in range(h))
    R, G, B = ([v / 255 for v in raw[c::3]] for c in range(3))
    n, u = w * h, w / 384  # u: the sizes below were chosen on a copy 384 wide
    lum = [.299 * r + .587 * g + .114 * b for r, g, b in zip(R, G, B)]
    gx, gy = _slopes(lum, w)
    mag = list(map(math.hypot, gx, gy))
    # what stands out: colour unlike its wide surroundings, at three sizes, and crisp detail
    opp = ([v * 1.2 for v in lum], [r - g for r, g in zip(R, G)], [(r + g) / 2 - b for r, g, b in zip(R, G, B)])
    sal = [0.0] * n
    for s in (8 * u, 16 * u, 30 * u):
        gap = [0.0] * n
        for ch in opp:
            gap = [t + (p - q) ** 2 for t, p, q in zip(gap, _blur(ch, w, s / 4), _blur(ch, w, s * 3))]
        sal = [t + v / 3 for t, v in zip(sal, _norm([math.sqrt(v) for v in gap]))]
    sharp = _norm(_blur(mag, w, 7 * u))
    X, Y = [x / w for x in range(w)] * h, [y / h for y in range(h) for _ in range(w)]
    s = _blur([a * .6 + b * .4 for a, b in zip(sal, sharp)], w, 5 * u)

    def bell(cx, rx, cy, ry):
        ex = [math.exp(-((x / w - cx) / rx) ** 2) for x in range(w)]
        return [e * f for f in (math.exp(-((y / h - cy) / ry) ** 2) for y in range(h)) for e in ex]

    def middle(m):
        t = sum(m) or 1e-6
        return sum(map(float.__mul__, m, X)) / t, sum(map(float.__mul__, m, Y)) / t
    core = [v * v for v in _norm([v * (.25 + p) for v, p in zip(s, bell(.5, .38, .5, .5))])]
    cx, cy = middle(core)
    subject = _norm([v * (.12 + p) for v, p in zip(s, bell(cx, .24, cy, .6))])
    ground = [max(0.0, (y - .55) / .45) * .35 for y in Y]   # the bottom of a picture is usually closer
    depth = list(map(max, subject, ground))
    depth = _guided(lum, depth, w, max(1, round(10 * u)), .004)
    depth = _norm(_blur(_guided(lum, depth, w, max(1, round(4 * u)), .002), w, 1.2 * u))
    # What moves is not the detailed map (a face and a shoulder at different depths bend like rubber) but
    # solid pieces: the subject is one flat plateau, grown a little past its outline, so what must stretch
    # between it and the background is background, spread wide and thin.
    solid = [min(1.0, max(0.0, (v - .35) / .2)) for v in _blur(depth, w, 3 * u)]
    r = round(12 * u)
    solid = _reach(_reach(solid, w, r, max), w, r, min)
    motion = _blur(_reach(solid, w, round(6 * u), max), w, 15 * u)
    ax = sorted(abs(q - p) for p, q in zip(motion, motion[1:]))
    ay = sorted(abs(q - p) for p, q in zip(motion, motion[w:]))
    steep = max(ax[int(.995 * len(ax))] * w, ay[int(.995 * len(ay))] * h, .5)
    # how sure: one compact near area, clearly apart from the rest
    near = [v > .55 for v in depth]
    areas, sure = _shapes(near, w), 0.0
    if areas:
        count = sum(map(len, areas))
        inside = sum(v for v, on in zip(depth, near) if on) / count
        outside = sum(v for v, on in zip(depth, near) if not on) / max(1, n - count)
        sure = max(map(len, areas)) / count * min(1, max(0, 1 - abs(count / n - .2) / .25)) * min(1, max(0, (inside - outside) / .5))
        # the subject is the largest near shape (above the ground), not the average of everything bright
        main = max(areas, key=lambda a: sum(1 - ground[i] for i in a))
        m = [0.0] * n
        for i in main:
            m[i] = depth[i] * (1 - ground[i])
        cx, cy = middle(m)
    zone = depth[int(h * .15) * w:int(h * .6) * w]
    band = sum(v > .5 for v in zone) / max(1, len(zone))    # how much of a big title the subject would hide
    busy = _blur([a * .7 + b * .5 for a, b in zip(s, depth)], w, 6 * u)

    def noise(a, b):
        return sum(sum(busy[y * w + int(w * a):y * w + int(w * b)]) for y in range(int(h * .25), int(h * .9)))
    side = "right" if cx < .42 else "left" if cx > .58 else "left" if noise(.04, .36) <= noise(.64, .96) else "right"
    limit = sorted(mag)[int(.85 * n)]
    strong = [math.degrees(math.atan2(b, a)) % 90 for a, b, v in zip(gx, gy, mag) if v > limit]
    diagonal = sum(22 < a < 68 for a in strong) / max(1, len(strong))
    facts = {"ratio": ratio, "steep": steep, "sure": sure, "band": band, "cx": cx, "cy": cy, "side": side,
             "diagonal": diagonal, "energy": sum(mag) / n * u ** .5, "light": sum(lum) / n}
    facts.update(_colours(R, G, B))
    facts["style"] = style(facts)
    return depth, motion, w, facts


def _colours(R, G, B):
    bins, sat, count = [0.0] * 24, 0.0, 0
    for r, g, b in zip(R[::5], G[::5], B[::5]):
        hue, s, v = colorsys.rgb_to_hsv(r, g, b)
        bins[int(hue * 24) % 24] += s * v
        sat += s
        count += 1
    bins = [v + .5 * bins[i - 1] + .5 * bins[(i + 1) % 24] for i, v in enumerate(bins)]
    one = max(range(24), key=bins.__getitem__)
    two = max(range(24), key=lambda i: bins[i] if min(abs(i - one), 24 - abs(i - one)) >= 5 else 0)
    grey = .05 if sat / max(1, count) < .12 else 1

    def colour(i, light, s):
        return "#%02x%02x%02x" % tuple(round(c * 255) for c in colorsys.hls_to_rgb(((i + .5) / 24) % 1, light, s * grey))
    return {"key": colour(one, .60, .85), "rim": colour(two, .66, .75), "deep": colour(one, .055, .45), "sat": sat / max(1, count)}


# How a picture ranks among others, 0-1: the value at each fifth of a set of real games' art.
_SCALE = {"diagonal": (.144, .329, .406, .454, .496, .612), "energy": (.046, .142, .196, .252, .313, .506),
          "light": (.053, .154, .264, .337, .538, .894), "sat": (.0, .219, .319, .423, .623, .965)}


def _rank(name, v):
    marks = _SCALE[name]
    for i, (a, b) in enumerate(zip(marks, marks[1:])):
        if v < b:
            return max(0.0, (i + (v - a) / max(b - a, 1e-6)) / 5)
    return 1.0


def style(f):
    dg, en, li, sa = (_rank(k, f[k]) for k in ("diagonal", "energy", "light", "sat"))
    score = {"slash": dg + en * .8 + sa * .4, "hush": (1 - en) * 1.1 + li * .8 + (1 - dg) * .3,
             "monolith": (1 - li) * 1.2 + (1 - sa) * .9, "poster": sa * 1.1 + li * .7 + (1 - dg) * .4}
    if f["band"] > .36 or (f["band"] > .2 and f["sat"] < .1):   # a grey title in a grey picture reads worst
        score["monolith"] = -1  # the subject would hide the title: not this one
    return max(score, key=score.get)


# --- kept on disk ----------------------------------------------------------------------------------
def _files(url):
    name = hashlib.sha1(url.encode()).hexdigest()[:20]
    return DIR / f"{name}.json", DIR / f"{name}.png"


def cached(url):
    """The stage's facts for this picture, or None when it was not looked at yet."""
    facts, depth = _files(url)
    got = read_json(facts)
    if not isinstance(got, dict) or got.get("version") != VERSION or not depth.is_file():
        return None
    return got


def _picture(url):
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QImage
    img = QImage()
    if url.startswith("file:"):
        img.load(QUrl(url).toLocalFile())
    elif url.startswith(("http:", "https:")):
        try:
            r = requests.get(url, timeout=20)
        except requests.RequestException:
            return img
        if r.status_code == 200:
            img.loadFromData(r.content)
    return img


def compute(url):
    """Blocking (worker thread): look at the picture and remember what was seen. None when it does not
    load (offline: try again another time)."""
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QImage
    with _one:
        got = cached(url)
        if got:
            return got
        img = _picture(url)
        if img.isNull() or img.width() < 200 or img.width() < img.height():
            return None
        depth, motion, w, facts = study(img)
        h = len(depth) // w
        line = (w * 3 + 3) & ~3  # QImage wants each line to start on 4 bytes
        data = bytearray(line * h)
        for y in range(h):
            for c, a in ((0, depth), (1, motion), (2, motion)):
                data[y * line + c:y * line + w * 3:3] = bytes(round(min(1.0, max(0.0, v)) * 255) for v in a[y * w:y * w + w])
        js, png = _files(url)
        DIR.mkdir(parents=True, exist_ok=True)
        if not QImage(bytes(data), w, h, line, QImage.Format_RGB888).save(str(png), "PNG"):
            return None
        facts = dict(facts, version=VERSION, depth=QUrl.fromLocalFile(str(png)).toString())
        write_json(js, facts)
        _tidy()
        return facts


def _tidy():
    old = sorted(DIR.glob("*.json"), key=lambda p: p.stat().st_mtime)[:-KEEP]
    for p in old:
        p.unlink(missing_ok=True)
        p.with_suffix(".png").unlink(missing_ok=True)

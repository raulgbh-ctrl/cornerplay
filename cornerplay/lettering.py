"""The lettering of a game's logo: which of our typefaces its name looks most like, how heavy, how far it
leans, and its colour. A game's Play button is then set and shaped like its own title.

The logo's letters are measured (how thick the strokes are, which way the edges run, how wide and how full
the letters are) and compared with the same letters of each typeface, measured beforehand
(fonts/logo/lettering.json.gz, made by tools/lettering_fonts.py). Plain Python, in a worker thread, once per
logo; kept in ~/.cache/cornerplay/lettering/. Only the typeface that was chosen is ever loaded.
"""
import colorsys
import gzip
import hashlib
import json
import math
import threading
from functools import cache
from pathlib import Path

from .config import CACHE_DIR, read_json, write_json
from .stage import _both, _box, _picture, _shapes, _slopes

DIR = CACHE_DIR / "lettering"
FONTS = Path(__file__).parent / "fonts" / "logo"
VERSION = 5   # raise it when the choice changes: logos are then looked at again
KEEP = 2000
RUNS, ROWS = 14, 6
SURE = 1.5    # further from every typeface than this: only the colour and the lean are used
_one = threading.Lock()

# family: (file, the button's shape, the family for small text, added to its distance: display faces must earn it)
FACES = {
    "Cinzel": ("Cinzel.ttf", "engraved", "Lora", 0), "Lora": (None, "engraved", "Lora", .05),
    "Grenze Gotisch": ("GrenzeGotisch.ttf", "blade", "Lora", .1),
    "Sancreek": ("Sancreek.ttf", "ticket", "Barlow Condensed", .12),
    "Alfa Slab One": ("AlfaSlabOne.ttf", "ticket", "Barlow Condensed", .15),
    "Oxanium": ("Oxanium.ttf", "cut", "Oxanium", 0), "Michroma": ("Michroma.ttf", "cut", "Oxanium", 0),
    "Black Ops One": ("BlackOpsOne.ttf", "cut", "Oxanium", .05),
    "Anton": ("Anton.ttf", "slab", "Barlow Condensed", 0), "Barlow Condensed": (None, "slab", "Barlow Condensed", 0),
    "Bangers": ("Bangers.ttf", "comic", "Barlow Condensed", .05),
    "Caveat Brush": ("CaveatBrush.ttf", "comic", "Caveat Brush", .08),
    "Pixelify Sans": ("PixelifySans.ttf", "pixel", "Pixelify Sans", 0), "Bungee": ("Bungee.ttf", "pixel", "Outfit", .05),
    "Baloo 2": ("Baloo2.ttf", "candy", "Baloo 2", .12), "Outfit": (None, "pill", "Outfit", .05),
}

# A game without a logo: how its name is set, from how its stage is dressed (themes.STYLES). weight, capitals, lean.
KINDS = {
    "frame": ("Cinzel", 700, True, 0), "map": ("Cinzel", 700, True, 0), "myth": ("Cinzel", 800, True, 0), "snow": ("Cinzel", 700, True, 0),
    "sand": ("Cinzel", 800, True, 0), "dread": ("Grenze Gotisch", 600, False, 0), "manor": ("Grenze Gotisch", 600, False, 0),
    "hud": ("Michroma", 400, True, 0), "sea": ("Oxanium", 700, True, 0), "glitch": ("Oxanium", 800, True, 0),
    "pixels": ("Pixelify Sans", 700, False, 0), "dots": ("Bangers", 400, True, 0), "rays": ("Bangers", 400, True, 0),
    "torn": ("Sancreek", 400, False, 0), "steam": ("Alfa Slab One", 400, False, 0), "cave": ("Alfa Slab One", 400, False, 0),
    "war": ("Black Ops One", 400, True, 0), "ash": ("Anton", 400, True, 0), "shards": ("Anton", 400, True, 0), "slash": ("Anton", 400, True, 10),
    "speed": ("Anton", 400, True, 12), "noir": ("Anton", 400, True, 0), "monolith": ("Anton", 400, True, 0),
    "cinema": ("Barlow Condensed", 700, True, 0), "rain": ("Barlow Condensed", 700, True, 0),
    "blossom": ("Caveat Brush", 400, False, 0), "wash": ("Caveat Brush", 400, False, 0), "forest": ("Baloo 2", 800, False, 0),
    "slats": ("Baloo 2", 800, False, 0), "hush": ("Lora", 700, False, 0),
    "nuclear": ("Anton", 400, True, 0), "fiesta": ("Bungee", 400, True, 0), "pirate": ("Sancreek", 400, False, 0), "north": ("Cinzel", 900, True, 0),
    "hell": ("Grenze Gotisch", 800, False, 0), "jungle": ("Bangers", 400, True, 0), "clues": ("Barlow Condensed", 700, True, 0), "cards": ("Alfa Slab One", 400, False, 0),
    "farm": ("Baloo 2", 800, False, 0), "kitchen": ("Caveat Brush", 400, False, 0), "toys": ("Bungee", 400, True, 0), "school": ("Caveat Brush", 400, False, 0),
    "music": ("Oxanium", 800, True, 0), "abyss": ("Grenze Gotisch", 600, False, 0),
    "magic": ("Cinzel", 700, True, 0), "siege": ("Cinzel", 800, True, 0), "fallen": ("Grenze Gotisch", 700, False, 0), "lantern": ("Caveat Brush", 400, False, 0),
    "stars": ("Michroma", 400, True, 0), "planet": ("Michroma", 400, True, 0), "saber": ("Oxanium", 800, True, 0), "airlock": ("Oxanium", 700, True, 0),
    "heist": ("Anton", 400, True, 0), "hero": ("Bangers", 400, True, 0), "blueprint": ("Barlow Condensed", 700, True, 0), "horde": ("Anton", 400, True, 0),
    "mech": ("Black Ops One", 400, True, 0), "arena": ("Anton", 400, True, 8), "tape": ("Barlow Condensed", 700, True, 0), "ink": ("Lora", 700, False, 0),
    "loot": ("Bangers", 400, True, 0), "storm": ("Black Ops One", 400, True, 0), "blocks": ("Pixelify Sans", 700, False, 0), "garden": ("Baloo 2", 800, False, 0),
    "tomb": ("Cinzel", 800, True, 0), "dream": ("Baloo 2", 700, False, 0), "vampire": ("Grenze Gotisch", 700, False, 0), "skies": ("Barlow Condensed", 700, True, 8),
    "pals": ("Baloo 2", 800, False, 0),
    "poster": ("Outfit", 800, False, 0),
}

# Logos whose letters are drawn as blocks of stone: no typeface comes near by measuring.
KNOWN = {"Java_Edition_logo": ("Pixelify Sans", 700, True)}


# --- measuring --------------------------------------------------------------------------------------
def measure(mask, w, high):
    """One letter (booleans, w wide): counts that add up over a word. high: the letters' height."""
    m = [1.0 if v else 0.0 for v in mask]
    h = len(m) // w
    across, down, rows = [0] * RUNS, [0] * RUNS, [0.0] * ROWS
    for lines, into in (((m[y * w:y * w + w] for y in range(h)), across), ((m[x::w] for x in range(w)), down)):
        for line in lines:
            run = 0
            for v in (*line, 0):
                if v:
                    run += 1
                elif run:
                    into[min(RUNS - 1, int(run / high * 20))] += 1
                    run = 0
    for y in range(h):
        rows[min(ROWS - 1, int(y / h * ROWS))] += sum(m[y * w:y * w + w])
    # the edges' directions, on a copy with room around it
    pw = w + 4
    pad = [0.0] * (pw * 2) + [v for y in range(h) for v in (0.0, 0.0, *m[y * w:y * w + w], 0.0, 0.0)] + [0.0] * (pw * 2)
    gx, gy = _slopes(_both(pad, pw, lambda a, n: _box(a, n, 1)), pw)
    edges = [0.0] * 8
    for a, b in zip(gx, gy):
        q = math.hypot(a, b)
        if q > .8:
            edges[int(((math.degrees(math.atan2(b, a)) + 11.25) % 180) // 22.5)] += q
    # serifs: how long the strokes' ends are, at the head and at the foot
    ends, edge = [0, 0], max(1, round(h * .07))
    for y in (*range(edge), *range(h - edge, h)):
        line = m[y * w:y * w + w]
        ends[0] += sum(line) / high
        ends[1] += sum(1 for p, q in zip((0, *line), line) if q and not p)
    area = sum(rows)
    return [*across, *down, *(v / high for v in edges), *(v / high / high for v in rows), *(v / edge for v in ends), w / h, area / (w * h), 1]


def _at(hist, q):
    left = q * sum(hist)
    for i, v in enumerate(hist):
        if v and left <= v:
            return (i + left / v) / 20
        left -= v
    return len(hist) / 20


def _portrait(sums):
    """What is compared, from the summed counts of a word's letters."""
    a, d = sums[:RUNS], sums[RUNS:2 * RUNS]
    e, r = sums[2 * RUNS:2 * RUNS + 8], sums[2 * RUNS + 8:2 * RUNS + 8 + ROWS]
    n = max(1, sums[-1])
    ends = sums[-5] / max(.01, sums[-4])
    te, tr = sum(e) or 1, sum(r) or 1
    return [_at(a, .5) * 3, _at(d, .5) * 3, _at(a, .8) - _at(a, .2), _at(d, .8) - _at(d, .2), sums[-3] / n * 1.2, sums[-2] / n * 2, ends * 2.5,
            *(v / te * 3 for v in e), *(v / tr * 5 for v in r)]


def _sum(rows):
    return [sum(c) for c in zip(*rows)]


@cache
def _table():
    """{family: {weight: {letter: counts}}}"""
    with gzip.open(FONTS / "lettering.json.gz", "rt") as f:
        return json.load(f)


# --- a logo's letters ------------------------------------------------------------------------------
def _pixels(img):
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QImage
    img = img.convertToFormat(QImage.Format_RGBA8888)
    img = img.scaledToWidth(360, Qt.SmoothTransformation) if img.width() > img.height() * 1.6 else img.scaledToHeight(220, Qt.SmoothTransformation)
    return bytes(img.constBits()), img.width()


def _letters(ink, w):
    """[(mask, width)] of the shapes that share the height most of the ink has, and that height."""
    found = []
    for area in _shapes(ink, w):
        if len(area) < 25:
            continue
        xs, ys = [i % w for i in area], [i // w for i in area]
        found.append((min(xs), min(ys), max(xs) + 1 - min(xs), max(ys) + 1 - min(ys), area))
    if not found:
        return [], 0

    def like(c):
        return sum(min(len(d[4]), d[2] * d[3] * .6) for d in found if .8 < d[3] / c[3] < 1.25 and d[2] < 2.2 * d[3])
    high = max(found, key=like)[3]
    kept = [c for c in found if .72 < c[3] / high < 1.35 and c[2] < 2.6 * high]
    out = []
    for x0, y0, cw, ch, area in kept:
        m = [False] * (cw * ch)
        for i in area:
            m[(i // w - y0) * cw + i % w - x0] = True
        out.append((m, cw))
    heights = sorted(c[3] for c in kept)
    return out, heights[len(heights) // 2] if heights else 0


def _bright(lum, ink):
    """Only the bright part, when the logo is clearly light letters on something dark; else None."""
    hist = [0] * 64
    for v, on in zip(lum, ink):
        if on:
            hist[min(63, int(v / 4))] += 1
    n, total = sum(hist), sum(i * c for i, c in enumerate(hist))
    best = cut = wb = sb = 0
    for i, c in enumerate(hist):
        wb += c
        sb += i * c
        if 0 < wb < n:
            d = wb * (n - wb) * (sb / wb - (total - sb) / (n - wb)) ** 2 / n / n
            if d > best:
                best, cut = d, i * 4 + 4
    return [on and v >= cut for v, on in zip(lum, ink)] if best > 70 else None


def lean(ink, w):
    """How far the upright strokes lean, in degrees to the right; 0 when they do not agree."""
    gx, gy = _slopes(_both([1.0 if v else 0.0 for v in ink], w, lambda a, n: _box(a, n, 1)), w)
    bins = [0.0] * 60
    for a, b in zip(gx, gy):
        q = math.hypot(a, b)
        if q > 1.5 and a:
            deg = math.degrees(math.atan(b / a))   # an upright edge: 0; leaning to the right: above 0
            if -30 < deg < 30:
                bins[int(deg + 30)] += q
    total = sum(bins)
    if not total:
        return 0
    wide = [sum(bins[max(0, i - 2):i + 3]) for i in range(60)]
    top = max(range(60), key=wide.__getitem__)
    deg = top - 29.5
    return round(deg) if 7 <= deg <= 28 and wide[top] > .3 * total and wide[top] > 2 * sum(bins[28:33]) else 0


def edges(alpha, w):
    """Where the drawing sits in its picture, as shares of it: left, top, right, bottom. GOG's logos are a small
    drawing in a wide empty picture; shown whole they were too small to read."""
    h = len(alpha) // w
    rows = [y for y in range(h) if max(alpha[y * w:(y + 1) * w]) > 24]
    cols = [x for x in range(w) if max(alpha[x::w]) > 24]
    if not rows or not cols:
        return [0, 0, 1, 1]
    # one pixel to spare: this looks at a small copy
    return [round(v, 4) for v in (max(0, cols[0] - 1) / w, max(0, rows[0] - 1) / h, min(w, cols[-1] + 2) / w, min(h, rows[-1] + 2) / h)]


def alone(lum, alpha, w):
    """The share of the ink that is dark strokes on nothing, with no light beside them: Counter-Strike 2's words,
    not the black edge of a bright logo, nor the plate behind one."""
    near = lambda on, r: _both([1.0 if v else 0.0 for v in on], w, lambda a, n: _box(a, n, r))
    lit = near([v > 110 and a > 128 for v, a in zip(lum, alpha)], 3)
    out = near([a < 40 for a in alpha], 10)
    dark = sum(v < 60 and a > 235 and b < 1e-6 and o > 1e-6 for v, a, b, o in zip(lum, alpha, lit, out))
    return dark / max(1, sum(a > 128 for a in alpha))


def shown(lum, lone=0.0):
    """(lift, gain) for a logo on the dark stage, from its ink's luminances: whether its letters are dark and
    have to turn light, else how much brighter a dim one gets (qml/shaders/logo.frag). lone: alone()'s share."""
    v = sorted(lum)
    if not v:
        return False, 1.0
    n = len(v)
    top = v[int(n * .6):]
    top = sum(top) / len(top)
    clear = sum(x > 190 for x in v) / n   # light letters on a dark glow read as they are
    if lone > .4 or sum(x < 60 for x in v) / n > .6 and sum(x > 120 for x in v) / n < .12 and clear < .03:
        return True, 1.0
    return False, 1.0 if clear >= .03 and top < 100 else round(min(2.2, max(1.0, 150 / max(1.0, top))), 2)


def colour(raw, ink):
    """The logo's own colour, bright enough for a button; "" for a dark, grey one."""
    bins, light, n = {}, [0, 0, 0, 0], 0
    for i in range(0, len(ink), 3):
        if not ink[i]:
            continue
        n += 1
        r, g, b = raw[i * 4:i * 4 + 3]
        hue, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        if s > .32 and v > .4:
            t = bins.setdefault(int(hue * 18), [0.0, 0, 0, 0])
            k = s * v
            t[0] += k
            t[1] += r * k
            t[2] += g * k
            t[3] += b * k
        elif v > .62 and s < .32:
            for j, c in enumerate((1, r, g, b)):
                light[j] += c
    if not n:
        return ""
    top = max(bins.values(), key=lambda t: t[0], default=None)
    if top and top[0] > .05 * n:
        c = [v / top[0] / 255 for v in top[1:]]
        h, lig, s = colorsys.rgb_to_hls(*c)
        c = colorsys.hls_to_rgb(h, min(.74, max(.5, lig)), min(1, max(.45, s)))
    elif light[0] > .25 * n:
        c = [v / light[0] / 255 for v in light[1:]]
    else:
        return ""
    return "#%02x%02x%02x" % tuple(round(v * 255) for v in c)


def study(img, title):
    """What the button needs to know of this logo: family, weight, shape, small, caps, lean, colour."""
    raw, w = _pixels(img)
    ink = [a > 128 for a in raw[3::4]]
    lum = [.299 * r + .587 * g + .114 * b for r, g, b in zip(raw[::4], raw[1::4], raw[2::4])]
    bright = _bright(lum, ink)
    words = "".join(c for c in title if c.isascii() and c.isalpha()) or "Play"
    best = []
    for part in (ink, bright):
        found, high = _letters(part, w) if part else ([], 0)
        if not found:
            continue
        mine = _portrait(_sum(measure(m, cw, high) for m, cw in found))
        few = .3 * max(0, math.log(min(len(words), 6) / len(found)))   # letters grown together say little
        for family, weights in _table().items():
            for weight, glyphs in weights.items():
                for text in {words.upper(), words}:
                    theirs = _portrait(_sum(glyphs[c] for c in text))
                    best.append((math.dist(mine, theirs) + few + FACES[family][3] + (0 if text.isupper() else .06), family, int(weight), text.isupper()))
    leaning = lean(bright or ink, w)
    inked = [v for v, on in zip(lum, ink) if on]
    lift, gain = shown(inked, alone(lum, raw[3::4], w))
    out = {"box": edges(raw[3::4], w), "lift": lift, "gain": gain, "lean": leaning, "colour": colour(raw, ink), "family": "", "distance": 9}
    if best:
        out["distance"], out["family"], out["weight"], out["caps"] = min(best)
    if out["distance"] > SURE:
        # letters grown together or drawn as a picture: a leaning one reads as a comic's, a colourful one as a toy's
        c = out["colour"]
        vivid = bool(c) and colorsys.rgb_to_hsv(*(int(c[i:i + 2], 16) / 255 for i in (1, 3, 5)))[1] > .4
        out["family"], out["weight"], out["caps"] = ("Bangers", 400, True) if leaning else ("Baloo 2", 800, False) if vivid else ("", 0, False)
    if out["family"]:
        out["shape"], out["small"] = FACES[out["family"]][1:3]
    return out


# --- kept on disk -----------------------------------------------------------------------------------
def _file(url, title):
    return DIR / (hashlib.sha1((url + "\n" + title).encode()).hexdigest()[:20] + ".json")


def of_kind(kind):
    """The facts of a name that is set, not drawn: the same as a logo's, so its Play button follows it too."""
    family, weight, caps, leaning = KINDS.get(kind) or KINDS["poster"]
    return {"family": family, "weight": weight, "caps": caps, "lean": leaning, "shape": FACES[family][1], "small": FACES[family][2]}


def cached(url, title):
    got = read_json(_file(url, title))
    return got if isinstance(got, dict) and got.get("version") == VERSION else None


def compute(url, title):
    """Blocking (worker thread). None when the logo does not load (offline: another time)."""
    with _one:
        got = cached(url, title)
        if got:
            return got
        img = _picture(url)
        if img.isNull() or img.width() < 20 or img.height() < 10:
            return None
        got = dict(study(img, title), version=VERSION)
        for part, (family, weight, caps) in KNOWN.items():
            if part in url:
                got.update(family=family, weight=weight, caps=caps, lean=0, shape=FACES[family][1], small=FACES[family][2])
        DIR.mkdir(parents=True, exist_ok=True)
        write_json(_file(url, title), got)
        for p in sorted(DIR.glob("*.json"), key=lambda p: p.stat().st_mtime)[:-KEEP]:
            p.unlink(missing_ok=True)
        return got


_loaded = set()


def load(facts):
    """Make its typeface usable (UI thread); the ones the app always has need nothing."""
    from PySide6.QtGui import QFontDatabase
    for family in {facts.get("family"), facts.get("small")}:
        name = FACES.get(family, (None,))[0]
        if name and name not in _loaded:
            _loaded.add(name)
            QFontDatabase.addApplicationFont(str(FONTS / name))
    return facts

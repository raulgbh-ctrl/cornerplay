"""Colour palettes: follow the desktop wallpaper, a preset, or the user's own two colours."""
import os

from .config import HOME, read_json, settings

RYOKU_PALETTE = HOME / ".cache/ryoku/colors.json"

# name -> (background, accent)
PRESETS = {
    "Cornerplay": ("#1a1410", "#ffb547"),  # the signature look: deep warm brown and lamplight amber, like the icon
    "Midnight": ("#141218", "#d2bcfd"),
    "Graphite": ("#16181c", "#8ab4f8"),
    "Forest": ("#111613", "#8fd6a4"),
    "Ember": ("#191312", "#ffb59c"),
    "Ocean": ("#0f1620", "#7fd0ff"),
    "Sakura": ("#1a1216", "#ffb1c8"),
    "Nord": ("#2e3440", "#88c0d0"),
    "Catppuccin": ("#1e1e2e", "#cba6f7"),
    "Neon": ("#0a0a12", "#3dffa8"),
    "Phosphor": ("#040a06", "#4dff88"),
    "Slate": ("#0c0e12", "#5ad1f0"),  # cool near-black with one ice-blue accent: sharp, quiet, no glow
    "Slate Light": ("#f2f3f5", "#1f6fd1"),  # Slate's daytime twin: paper-white, the same structure
    "Arcade": ("#0b0614", "#ff3df2"),
    "Crimson": ("#000000", "#ff2a24"),  # true black with one hard blood-red accent (red-tinted panels: TINT)
    "Gallery": ("#f3efe7", "#2a2a2a"),
    "Paper": ("#f6f3ee", "#6750a4"),
    "Daylight": ("#f8f9fc", "#2f6fde"),
    "Linen": ("#f5efe6", "#b4532a"),
    "Mint": ("#f0f6f2", "#1d7a55"),
}
ACCENTS = ["#d2bcfd", "#8ab4f8", "#7fd0ff", "#8fd6a4", "#d7e075", "#ffd166", "#ffb59c", "#ff8a80",
           "#ffb1c8", "#e0e0e0"]


def _rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _hex(rgb):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(c))) for c in rgb)


def mix(a, b, t):
    ra, rb = _rgb(a), _rgb(b)
    return _hex(ra[i] + (rb[i] - ra[i]) * t for i in range(3))


def luminance(h):
    r, g, b = _rgb(h)
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255


def contrast(a, b):
    """WCAG 2 contrast ratio between two colours (1 to 21); 4.5 is the floor for body text."""
    def rel(h):
        c = [x / 255 for x in _rgb(h)]
        c = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    hi, lo = sorted((rel(a), rel(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def readable(colour, against, toward, floor=4.5):
    """colour nudged toward `toward` in small steps until it reads at `floor` on `against`."""
    out = colour
    for i in range(1, 11):
        if contrast(out, against) >= floor:
            break
        out = mix(colour, toward, 0.06 * i)
    return out


def valid(h):
    if not isinstance(h, str) or len(h) != 7 or h[0] != "#":
        return False
    try:
        int(h[1:], 16)
        return True
    except ValueError:
        return False


def build(bg, accent, tint=0.0):
    """Derive the full set of surface/text roles from a background and an accent. tint (0..1) leans
    the panels, cards and dividers toward the accent; the background and the text stay as they are."""
    dark = luminance(bg) < 0.5
    fg = "#ffffff" if dark else "#000000"
    back = "#000000" if dark else "#ffffff"
    lift = mix(fg, accent, tint) if tint else fg  # what the surfaces are lifted toward
    on_surface = mix(bg, fg, 0.90)
    # Secondary labels sit on cards (up to surfaceContainerHigh) and must still read there;
    # light themes need them darker than the plain mix gives.
    card = mix(bg, lift, 0.10)
    outline = readable(mix(bg, fg, 0.52), card, fg)
    # Accent text (links, selected tabs) on the page background; a pale accent on a light page
    # is deepened a little, a dark one on a dark page lifted.
    accent = readable(accent, bg, fg)
    on_primary = max(("#1b1b1f", "#ffffff"), key=lambda c: contrast(c, accent))
    return {
        "background": bg, "surface": bg,
        "surfaceContainerLowest": mix(bg, back, 0.25),
        "surfaceContainerLow": mix(bg, lift, 0.035),
        "surfaceContainer": mix(bg, lift, 0.06),
        "surfaceContainerHigh": card,
        "surfaceContainerHighest": mix(bg, lift, 0.15),
        "outlineVariant": mix(bg, lift, 0.22), "outline": outline,
        "onSurfaceVariant": mix(bg, fg, 0.76), "onSurface": on_surface,
        "inverseSurface": on_surface, "inverseOnSurface": mix(bg, fg, 0.12),
        "primary": accent,
        "onPrimary": on_primary,
        "primaryContainer": mix(bg, accent, 0.32),
        "onPrimaryContainer": mix(accent, fg, 0.55),
        "error": "#ffb4ab" if dark else "#ba1a1a",
        "dark": dark,
    }


# Presets whose panels lean toward their accent (build's tint); the rest are neutral.
TINT = {"Crimson": 0.5}


def preset(name):
    """A preset's full theme, with its panel tint."""
    return build(*PRESETS[name], tint=TINT.get(name, 0.0))


FALLBACK = build(*PRESETS["Midnight"])

# Evening warmth: from 19:00 the surfaces drift a little toward warm lamplight, deepest
# 22:00 to 05:00, gone again by 07:00. Text and the accent stay as they are (contrast).
WARM = "#ff9a4a"
SURFACES = ("background", "surface", "surfaceContainerLowest", "surfaceContainerLow", "surfaceContainer",
            "surfaceContainerHigh", "surfaceContainerHighest", "outlineVariant")


# The room: near-black panels with a trace of warmth, so the games' art and its light carry the window.
ROOM = {"background": "#080506", "surface": "#080506", "surfaceContainerLowest": "#050304",
        "surfaceContainerLow": "#0c0809", "surfaceContainer": "#0a0607", "surfaceContainerHigh": "#1a1314",
        "surfaceContainerHighest": "#261c1d", "outlineVariant": "#2c2223", "outline": "#8f8686",
        "onSurface": "#ece6e6", "onSurfaceVariant": "#b3a9a9", "good": "#7bd88f"}


def dark_room(t):
    """Any palette in Cornerplay's own room; its accent stays (a light theme's is lifted to read there)."""
    if not t.get("dark", True):
        t = dict(t, **build(ROOM["background"], t["primary"]))
    return dict(t, **ROOM)


def evening_amount(hour):
    """0 in the day, rising to 1 late at night. hour: a float, 0..24."""
    if 22 <= hour or hour < 5:
        return 1.0
    if 19 <= hour < 22:
        return (hour - 19) / 3
    if 5 <= hour < 7:
        return 1 - (hour - 5) / 2
    return 0.0


def warmed(theme, amount):
    """The theme with its surfaces tinted toward lamplight (amount 0..1; dark themes only)."""
    if amount <= 0 or not theme.get("dark", True):
        return theme
    out = dict(theme)
    for k in SURFACES:
        if valid(out.get(k, "")):
            out[k] = mix(out[k], WARM, 0.07 * amount)
    out["warmth"] = round(amount, 2)
    return out


_wall_cache = {}


def from_wallpaper():
    """Theme built from the desktop wallpaper, or None when it cannot be found."""
    from . import wallpaper
    source, path = wallpaper.find()
    if not path:
        return None
    try:
        key = (path, os.path.getmtime(path))
    except OSError:
        return None
    if key not in _wall_cache:
        picked = wallpaper.colours(path)
        _wall_cache.clear()
        _wall_cache[key] = build(*picked) if picked else None
    theme = _wall_cache[key]
    if theme:
        theme = dict(theme, wallpaper=path, wallpaperSource=source)
    return theme


# Presets whose accent comes from the desktop wallpaper (their background stays their own).
WALL_ACCENT = {"Slate", "Slate Light"}
def follows_wallpaper():
    """True when the accent comes from the wallpaper (Follow the wallpaper, or a preset that takes it)."""
    return settings.get("theme_mode") in {"ryoku", *WALL_ACCENT}


def wallpaper_accent():
    """(accent, extra) from the wallpaper: Ryoku's palette when there is one (its tertiary colour,
    which sits quieter on Slate's near-black than the pastel primary), else picked from the wallpaper
    itself; (None, {}) when neither is there."""
    ryoku = read_json(RYOKU_PALETTE) or {}
    for role in ("tertiary", "primary"):
        if valid(ryoku.get(role) or ""):
            return ryoku[role], {}
    wall = from_wallpaper()
    if wall and valid(wall.get("primary") or ""):
        return wall["primary"], {k: wall[k] for k in ("wallpaper", "wallpaperSource") if k in wall}
    return None, {}


def current():
    """The palette the accent comes from; what shows is dark_room(current())."""
    mode = settings.get("theme_mode")
    if mode in WALL_ACCENT:
        accent, extra = wallpaper_accent()
        return dict(build(PRESETS[mode][0], accent or PRESETS[mode][1]), **extra)
    if mode == "custom":
        bg, accent = settings.get("theme_bg"), settings.get("theme_accent")
        if valid(bg) and valid(accent):
            return build(bg, accent)
    if mode in PRESETS:
        return preset(mode)
    # Follow the wallpaper. On Ryoku the desktop already turns it into a full palette, so use that.
    ryoku = read_json(RYOKU_PALETTE) or {}
    if ryoku.get("background") and ryoku.get("primary"):
        theme = dict(FALLBACK)
        theme.update({k: v for k, v in ryoku.items() if valid(v)})
        theme["dark"] = luminance(theme["background"]) < 0.5
        return theme
    return from_wallpaper() or dict(FALLBACK)


# --- accessibility (Settings > Appearance > Accessibility) ------------------------------
# Colour-blind friendly: errors, warnings and the accent kept apart by brightness and by a
# blue-orange pair everyone can tell apart (Okabe-Ito), instead of red against green.
SAFE = {"redgreen": {"error": ("#ffb000", "#b35900"), "good": ("#56b4e9", "#0072b2")},
        "blueyellow": {"error": ("#ff6e9c", "#c2185b"), "good": ("#4dd0b8", "#00796b")}}


def accessible(theme, contrast=False, colours=""):
    """The theme with stronger contrast (text, outlines and edges pushed toward black and
    white, surfaces kept apart) and/or colour-blind friendly error and success colours."""
    if not contrast and colours not in SAFE:
        return theme
    t = dict(theme)
    dark = t.get("dark", luminance(t["background"]) < 0.5)
    fg, back = ("#ffffff", "#000000") if dark else ("#000000", "#ffffff")
    if contrast:
        bg = mix(t["background"], back, 0.6)
        t.update({"background": bg, "surface": bg,
                  "surfaceContainerLowest": back,
                  "surfaceContainerLow": mix(bg, fg, 0.06), "surfaceContainer": mix(bg, fg, 0.10),
                  "surfaceContainerHigh": mix(bg, fg, 0.15), "surfaceContainerHighest": mix(bg, fg, 0.22),
                  "outlineVariant": mix(bg, fg, 0.45), "outline": mix(bg, fg, 0.75),
                  "onSurfaceVariant": mix(bg, fg, 0.92), "onSurface": fg, "inverseSurface": fg})
        # The accent as bright (dark: light) as it needs to be to stand out from the surfaces.
        acc = t["primary"]
        for _ in range(6):
            if abs(luminance(acc) - luminance(bg)) >= 0.45:
                break
            acc = mix(acc, fg, 0.25)
        t["primary"] = acc
        t["onPrimary"] = "#000000" if luminance(acc) > 0.5 else "#ffffff"
    if colours in SAFE:
        t["error"] = SAFE[colours]["error"][0 if dark else 1]
        t["good"] = SAFE[colours]["good"][0 if dark else 1]
    t["highContrast"] = bool(contrast)
    t["colourSafe"] = colours if colours in SAFE else ""
    return t

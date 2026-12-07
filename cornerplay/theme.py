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
    "Gallery": ("#f3efe7", "#2a2a2a"),
    "Paper": ("#f6f3ee", "#6750a4"),
    "Daylight": ("#f8f9fc", "#2f6fde"),
    "Linen": ("#f5efe6", "#b4532a"),
    "Mint": ("#f0f6f2", "#1d7a55"),
}
# Theme packs: one pick sets the colours, the title font, corner roundness, spacing and the
# little touches together (Settings > Appearance). Any of it can still be changed after.
PACKS = {
    "Cozy": {"theme_mode": "Cornerplay", "title_font": "", "card_radius": 22, "density": "roomy",
             "card_shadow": "soft", "evening_warmth": True, "desk_skin": "", "tv_skin": "",
             "look_coverglow": True, "look_welcome": True},
    "Console": {"theme_mode": "Graphite", "title_font": "condensed", "card_radius": 6, "density": "compact",
                "card_shadow": "deep", "desk_skin": "", "tv_skin": "", "look_coverglow": True},
    "Retro": {"theme_mode": "Phosphor", "title_font": "pixel", "card_radius": 0, "density": "comfortable",
              "card_shadow": "none", "desk_skin": "phosphor", "tv_skin": "phosphor"},
    "Gallery": {"theme_mode": "Gallery", "title_font": "serif", "card_radius": 10, "density": "roomy",
                "card_shadow": "soft", "desk_skin": "gallery", "tv_skin": "gallery"},
    # Slate: a sharp, quiet look. Icon rail instead of the wide sidebar, condensed headings with small
    # tracked section labels, near-black with one ice-blue accent. Light settings only (no blur, aurora or glow).
    "Slate": {"theme_mode": "Slate", "title_font": "condensed", "card_radius": 8, "density": "comfortable",
              "card_shadow": "soft", "desk_skin": "slate", "tv_skin": "slate", "look_titles": True,
              "look_welcome": True, "look_rich": True, "look_coverglow": True,
              "evening_warmth": False},
}
# Styles (Settings > Appearance > Style): how much the library does, apart from its colours. Each
# sets every one of the look_* touches, so a style shows as picked only while they all match it.
LOOK_KEYS = ["look_welcome", "look_titles", "look_showcase", "look_shelves", "look_wide", "look_search",
             "look_rich", "look_expand", "look_coverglow", "look_skeleton", "look_motion", "look_ambient",
             "look_aurora", "look_glass", "look_sidebar", "look_fullart", "look_page", "look_pagetabs",
             "look_playring", "look_island"]
_CALM = {"look_welcome", "look_skeleton", "look_page", "look_pagetabs"}
_RICH = _CALM | {"look_titles", "look_wide", "look_rich", "look_coverglow", "look_motion", "look_ambient", "look_playring"}
_SHOWCASE = _RICH | {"look_showcase", "look_shelves", "look_search", "look_expand", "look_aurora", "look_glass",
                     "look_sidebar", "look_island"}
STYLES = {name: {k: k in on for k in LOOK_KEYS}
          for name, on in (("Calm", _CALM), ("Rich", _RICH), ("Showcase", _SHOWCASE))}
ACCENTS = ["#d2bcfd", "#8ab4f8", "#7fd0ff", "#8fd6a4", "#d7e075", "#ffd166", "#ffb59c", "#ff8a80",
           "#ffb1c8", "#e0e0e0"]
BACKGROUNDS = ["#141218", "#16181c", "#0f1620", "#111613", "#191312", "#000000", "#24273a", "#f6f3ee"]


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


def build(bg, accent):
    """Derive the full set of surface/text roles from a background and an accent."""
    dark = luminance(bg) < 0.5
    fg = "#ffffff" if dark else "#000000"
    back = "#000000" if dark else "#ffffff"
    on_surface = mix(bg, fg, 0.90)
    # Secondary labels sit on cards (up to surfaceContainerHigh) and must still read there;
    # light themes need them darker than the plain mix gives.
    card = mix(bg, fg, 0.10)
    outline = readable(mix(bg, fg, 0.52), card, fg)
    # Accent text (links, selected tabs) on the page background; a pale accent on a light page
    # is deepened a little, a dark one on a dark page lifted.
    accent = readable(accent, bg, fg)
    on_primary = max(("#1b1b1f", "#ffffff"), key=lambda c: contrast(c, accent))
    return {
        "background": bg, "surface": bg,
        "surfaceContainerLowest": mix(bg, back, 0.25),
        "surfaceContainerLow": mix(bg, fg, 0.035),
        "surfaceContainer": mix(bg, fg, 0.06),
        "surfaceContainerHigh": mix(bg, fg, 0.10),
        "surfaceContainerHighest": mix(bg, fg, 0.15),
        "outlineVariant": mix(bg, fg, 0.22), "outline": outline,
        "onSurfaceVariant": mix(bg, fg, 0.76), "onSurface": on_surface,
        "inverseSurface": on_surface, "inverseOnSurface": mix(bg, fg, 0.12),
        "primary": accent,
        "onPrimary": on_primary,
        "primaryContainer": mix(bg, accent, 0.32),
        "onPrimaryContainer": mix(accent, fg, 0.55),
        "error": "#ffb4ab" if dark else "#ba1a1a",
        "dark": dark,
    }


FALLBACK = build(*PRESETS["Midnight"])

# Evening warmth: from 19:00 the surfaces drift a little toward warm lamplight, deepest
# 22:00 to 05:00, gone again by 07:00. Text and the accent stay as they are (contrast).
WARM = "#ff9a4a"
SURFACES = ("background", "surface", "surfaceContainerLowest", "surfaceContainerLow", "surfaceContainer",
            "surfaceContainerHigh", "surfaceContainerHighest", "outlineVariant")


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


def auto_mode(dark):
    """Light and dark follow the desktop or the clock (Settings > Appearance): the preset to use,
    or "" when the chosen look stays as it is."""
    if settings.get("theme_auto") not in ("system", "sunset") or dark is None:
        return ""
    name = settings.get("theme_dark" if dark else "theme_light") or ("Cornerplay" if dark else "Paper")
    return name if name in PRESETS else ""


def sunset_dark(hour):
    """Dark from 7 in the evening to 7 in the morning."""
    return hour >= 19 or hour < 7


# Presets whose accent comes from the desktop wallpaper (their background stays their own).
WALL_ACCENT = {"Slate", "Slate Light"}
# A pack's dark theme and its light twin, for light and dark that follow the desktop or the clock.
LIGHT_TWIN = {"Slate": "Slate Light"}


def follows_wallpaper():
    """True when the colours change with the wallpaper: Follow wallpaper, or a wallpaper-accent preset
    picked as the theme or as the automatic light/dark choice."""
    picks = {settings.get("theme_mode"), settings.get("theme_dark"), settings.get("theme_light")}
    return settings.get("theme_mode") == "ryoku" or bool(picks & WALL_ACCENT)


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


def current(dark=None):
    mode = auto_mode(dark) or settings.get("theme_mode")
    if mode in WALL_ACCENT:
        accent, extra = wallpaper_accent()
        return dict(build(PRESETS[mode][0], accent or PRESETS[mode][1]), **extra)
    if mode == "custom":
        bg, accent = settings.get("theme_bg"), settings.get("theme_accent")
        if valid(bg) and valid(accent):
            return build(bg, accent)
    if mode in PRESETS:
        return build(*PRESETS[mode])
    # Follow the wallpaper. On Ryoku the desktop already turns it into a full palette, so use that.
    ryoku = read_json(RYOKU_PALETTE) or {}
    if ryoku.get("background") and ryoku.get("primary"):
        theme = dict(FALLBACK)
        theme.update({k: v for k, v in ryoku.items() if valid(v)})
        theme["dark"] = luminance(theme["background"]) < 0.5
        return theme
    return from_wallpaper() or dict(FALLBACK)


# Seasonal (Settings > Appearance, off by default): the accent leans a little toward the season.
SEASON_TINT = {"winter": "#9fd8ff", "halloween": "#ff7a1a", "autumn": "#d9822b", "spring": "#ff9fc0"}


def season(month, day, hour=12):
    """The season's touch for a date, the same as Seasonal.qml: "winter", "halloween",
    "autumn", "spring" or ""."""
    if month == 12 or (month == 1 and day <= 6):
        return "winter"
    if month == 10 and 24 <= day <= 31:
        return "halloween"
    if (month == 10 and day >= 15) or (month == 11 and day <= 10):
        return "autumn"
    if (month == 3 and day >= 20) or month in (4, 5):
        return "spring"
    return ""


def seasonal(theme, kind):
    """The theme with its accent leaning 20% toward the season's colour (still readable)."""
    tint = SEASON_TINT.get(kind)
    if not tint or not valid(theme.get("primary", "")):
        return theme
    out = dict(theme)
    dark = out.get("dark", True)
    acc = readable(mix(out["primary"], tint, 0.2), out["background"], "#ffffff" if dark else "#000000")
    out["primary"] = acc
    out["onPrimary"] = max(("#1b1b1f", "#ffffff"), key=lambda c: contrast(c, acc))
    out["season"] = kind
    return out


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

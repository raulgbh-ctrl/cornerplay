"""A game's description, genres, developer, release year, screenshots and trailer.

Sources: GOG's own product page for GOG games, Steam's store page for every game with
a known Steam app id, Epic's own page for what Steam does not sell, and the store's own
short text (Epic) as a last resort.
Cached for a month in ~/.cache/cornerplay/game_details.json.
"""
import html
import re
import threading
import time

from . import timetobeat
from .config import CACHE_DIR, read_json, write_json
from .covers import base_title
from .net import requests

FILE = CACHE_DIR / "game_details.json"
TTL = 30 * 86400
VERSION = 4  # bump when the stored fields change, so older entries are fetched again
MAX_TEXT = 700
_lock = threading.Lock()
_mem = None


def _cache():
    global _mem
    now = _mem  # held here: forget() may come from the window's thread at any moment
    if now is None:
        now = _mem = read_json(FILE) or {}
    return now


def forget():
    """Let the cache go from memory (ui.py, when the window is let go): it is on disk, and read
    again when next asked for."""
    global _mem
    with _lock:  # not between a fetch storing its result and writing the file
        _mem = None


def cached(key):
    """The details dict, or None if not fetched (or too old)."""
    with _lock:
        d = _cache().get(key)
    if not d or d.get("v") != VERSION or time.time() - d.get("t", 0) >= TTL:
        return None
    if key.startswith("prism:") and not d.get("developer") and time.time() - d.get("t", 0) > 3600:
        return None  # from before Minecraft had its pictures here, or it was offline
    if "ttb" not in d and timetobeat.configured() and time.time() - d.get("ttb_tried", 0) > 86400:
        return None  # an IGDB key was added since (or IGDB could not be asked a day ago): fetch again
    if d.get("description") and not d.get("calm"):  # fetched before shouting was softened
        d["description"], d["calm"] = calm(d["description"]), True
    return d


def _sources(game, appid):
    """Where a game's trailer and pictures are looked for: kept with what was found."""
    return f"{appid or ''}+{game.store}"


def due(game, appid):
    """Is it time to fetch this game's details? Also when its trailer or pictures are missing and there is
    somewhere new to look: its Steam id became known since, or a store did not answer the last time."""
    d = cached(game.key)
    if d is None:
        return True
    if d.get("trailer") and d.get("screenshots") or d.get("asked") == _sources(game, appid):
        return False
    return time.time() - d.get("t", 0) > 3600


ACRONYMS = {"RPG", "JRPG", "ARPG", "FPS", "RTS", "MMO", "MMORPG", "PVP", "PVE", "CO-OP", "VR", "AI", "TV", "UK", "USA", "DLC",
            "II", "III", "IV", "VI", "VII", "VIII", "IX", "XI", "XII", "2D", "3D", "4K", "HD"}


def calm(text):
    """A shouted sentence ("THE CRITICALLY ACCLAIMED FANTASY ACTION RPG.") in sentence case;
    the rest of the text, and short shouty words like RPG, left as they are."""
    def fix(m):
        part = m.group(0)
        words = [w for w in re.findall(r"[A-Za-z][A-Za-z'-]*", part)]
        if len(words) < 3 or any(w != w.upper() for w in words):
            return part
        out = re.sub(r"[A-Za-z][A-Za-z'-]*", lambda w: w.group(0) if w.group(0).strip("'-") in ACRONYMS else w.group(0).lower(), part)
        i = next((k for k, c in enumerate(out) if c.isalpha()), None)
        return out if i is None else out[:i] + out[i].upper() + out[i + 1:]
    return re.sub(r"[^.!?\n]+[.!?]*", fix, text or "")


def clean(text):
    """Plain text from store HTML, cut at a sentence end near MAX_TEXT characters."""
    text = re.sub(r"<br\s*/?>|</p>", "\n", text or "", flags=re.I)
    text = html.unescape(re.sub(r"<[^>]+>", "", text))
    # Decoding can bring tags back ("&lt;img src=...&gt;"); store text is shown as plain text,
    # but leave no markup in it either way.
    text = re.sub(r"<[^>]*>?", "", text)
    text = re.sub(r"[ \t]+", " ", text)
    text = re.sub(r"\n\s*\n+", "\n\n", text).strip()
    text = calm(text)
    if len(text) > MAX_TEXT:
        cut = text[:MAX_TEXT]
        end = max(cut.rfind(". "), cut.rfind(".\n"), cut.rfind("! "), cut.rfind("? "))
        text = cut[:end + 1] if end > MAX_TEXT // 2 else cut.rstrip() + "…"
    return text


def _steam(appid):
    r = requests.get("https://store.steampowered.com/api/appdetails", timeout=15,
                     params={"appids": appid, "l": "english", "cc": "us",
                             "filters": "basic,genres,release_date,developers,screenshots,movies,categories,metacritic"})
    answer = r.json()
    if not answer:  # too many questions at once: Steam says "null", which is not "no such game"
        raise ValueError("Steam did not answer")
    entry = answer.get(str(appid)) or {}
    if not entry.get("success"):
        return None
    d = entry.get("data") or {}
    year = re.search(r"\b(19|20)\d\d\b", (d.get("release_date") or {}).get("date", ""))
    movies = d.get("movies") or []
    movie = next((m for m in movies if m.get("highlight")), movies[0] if movies else {})
    return {"description": clean(d.get("short_description") or d.get("about_the_game")),
            "genres": [g.get("description", "") for g in d.get("genres") or []][:4],
            "developer": ", ".join((d.get("developers") or [])[:2]),
            "year": year.group(0) if year else "",
            # "full", "partial", or "" when Steam lists no controller support at all.
            "controller": d.get("controller_support") or ("partial" if any(
                "controller" in (c.get("description") or "").lower() for c in d.get("categories") or []) else ""),
            "screenshots": [{"thumb": s.get("path_thumbnail", ""), "full": s.get("path_full", "")}
                            for s in (d.get("screenshots") or [])[:12]],
            # Steam serves trailers as HLS / DASH streams; Qt's FFmpeg backend plays HLS.
            "trailer": movie.get("hls_h264") or movie.get("dash_h264") or "",
            # The same trailer at about 360p, video only, for the muted preview inside a cover:
            # a third of the decoding work of the 720p stream.
            "trailerSmall": small_variant(movie.get("hls_h264") or ""),
            "metacritic": {"score": int((d.get("metacritic") or {}).get("score") or 0),
                           "url": str((d.get("metacritic") or {}).get("url") or "")} if d.get("metacritic") else {}}


# Steam's own words for its review summary, and the Steam Deck compatibility categories.
DECK = {1: "unsupported", 2: "playable", 3: "verified"}


def review_label(percent, total):
    """Steam's words for a score (the store's own thresholds)."""
    if total < 10:
        return ""
    if percent >= 80:
        return "Overwhelmingly Positive" if percent >= 95 and total >= 500 else "Very Positive" if total >= 50 else "Positive"
    if percent >= 70:
        return "Mostly Positive"
    if percent >= 40:
        return "Mixed"
    if percent >= 20:
        return "Mostly Negative"
    return "Overwhelmingly Negative" if total >= 500 else "Very Negative" if total >= 50 else "Negative"


def _reviews(appid):
    """Steam's user reviews: {"label": "Very Positive", "percent": 94, "total": 120345}, or {}.
    From the store's review histogram (its appreviews API sends some regions to the front page)."""
    r = requests.get(f"https://store.steampowered.com/appreviewhistogram/{int(appid)}", timeout=15,
                     params={"l": "english", "review_score_preference": 0})
    rollups = ((r.json() or {}).get("results") or {}).get("rollups") or []
    up = sum(int(x.get("recommendations_up") or 0) for x in rollups if isinstance(x, dict))
    total = up + sum(int(x.get("recommendations_down") or 0) for x in rollups if isinstance(x, dict))
    if not total:
        return {}
    percent = round(100 * up / total)
    return {"label": review_label(percent, total), "total": total, "percent": percent}


def _deck(appid):
    """Valve's Steam Deck rating: "verified", "playable", "unsupported", or "" (not tested)."""
    r = requests.get("https://store.steampowered.com/saleaction/ajaxgetdeckappcompatibilityreport", timeout=15,
                     params={"nAppID": int(appid), "l": "english"})
    return DECK.get(((r.json() or {}).get("results") or {}).get("resolved_category"), "")


def pick_variant(master, base, height=360):
    """From an HLS master playlist, the URL of the smallest video stream at least `height`
    tall (else the smallest there is); "" when the playlist lists no sizes."""
    from urllib.parse import urljoin
    found, size = [], None
    for line in master.splitlines():
        line = line.strip()
        if line.startswith("#EXT-X-STREAM-INF"):
            m = re.search(r"RESOLUTION=(\d+)x(\d+)", line)
            size = int(m.group(2)) if m else None
        elif line and not line.startswith("#") and size:
            found.append((size, urljoin(base, line)))
            size = None
    if not found:
        return ""
    big_enough = [f for f in found if f[0] >= height]
    return min(big_enough or found)[1]


def small_variant(url):
    if not url.endswith(".m3u8"):
        return ""
    try:
        r = requests.get(url, timeout=8)
        return pick_variant(r.text, url) if r.ok else ""
    except Exception:  # noqa: BLE001 - only a smaller preview is lost; the full trailer still plays
        return ""


def _gog(gid):
    d = requests.get(f"https://api.gog.com/v2/games/{gid}", timeout=15).json()
    e = d.get("_embedded") or {}
    released = (e.get("product") or {}).get("globalReleaseDate") or ""
    shots = []
    for s in (e.get("screenshots") or [])[:12]:
        href = ((s.get("_links") or {}).get("self") or {}).get("href", "")
        if href:
            shots.append({"thumb": href.replace("{formatter}", "product_card_screenshot_748"),
                          "full": href.replace("{formatter}", "1600")})
    return {"description": clean(d.get("overview") or d.get("description")),
            "genres": [t.get("name", "") for t in e.get("tags") or []][:4],
            "developer": ", ".join(x.get("name", "") for x in (e.get("developers") or [])[:2]),
            "year": released[:4], "screenshots": shots, "trailer": ""}


def epic_slugs(title):
    """The addresses a game's page may have in Epic's store: its whole name, then without the edition
    and without what follows a colon."""
    def slug(t):
        return re.sub(r"[^a-z0-9]+", "-", re.sub(r"[™®©'’]", "", t.lower())).strip("-")
    return [s for s in dict.fromkeys(slug(t) for t in (title, base_title(title), title.split(":")[0])) if s]


def _epic(game):
    """The trailer and pictures on a game's page in Epic's store; {} when it has none there. The page
    must be of the game's own namespace: another game can stand at the address its name makes."""
    ns = game.extra.get("epic_ns")
    for slug in epic_slugs(game.title) if ns else ():
        r = requests.get("https://store-content.ak.epicgames.com/api/en-US/content/products/" + slug, timeout=15)
        if r.status_code == 404:
            continue
        d = r.json()
        pages = d.get("pages") or []
        if ns not in [d.get("namespace")] + [p.get("namespace") for p in pages]:
            continue
        home = next((p for p in pages if p.get("type") == "productHome"), pages[0] if pages else {}).get("data") or {}
        items = (home.get("carousel") or {}).get("items") or []
        films = [u for i in items for u in re.findall(r'https://[^"\\\s]+', (i.get("video") or {}).get("recipes") or "")]
        trailer = next((u for end in (".m3u8", ".mp4") for u in films if u.endswith(end)), "")
        pics = [(i.get("image") or {}).get("src") for i in items] + [i.get("src") for i in (home.get("gallery") or {}).get("galleryImages") or []]
        return {"trailer": trailer, "trailerSmall": small_variant(trailer),
                "screenshots": [{"thumb": u + "?w=748&resize=1", "full": u} for u in dict.fromkeys(pics) if u][:12]}
    return {}


def _minecraft():
    """Minecraft's pictures, from its page in Microsoft's store (the public catalogue)."""
    d = requests.get("https://displaycatalog.mp.microsoft.com/v7.0/products", timeout=15,
                     params={"bigIds": "9NXP44L49SHJ", "market": "US", "languages": "en-us"}).json()
    images = d["Products"][0]["LocalizedProperties"][0]["Images"]
    urls = ["https:" + i["Uri"] for i in images if i.get("ImagePurpose") == "Screenshot" and str(i.get("Uri", "")).startswith("//")]
    return {"description": "Build whatever you can imagine, explore worlds that never end and survive the night, alone or with friends.",
            "genres": ["Sandbox", "Survival", "Adventure"], "developer": "Mojang Studios", "year": "2011",
            "screenshots": [{"thumb": u + "?w=748", "full": u + "?w=1920"} for u in urls[:12]], "trailer": ""}


def fetch(game, appid):
    """Blocking (worker thread): find the details, cache them, return the dict ({} if none found)."""
    found, steam, answered = None, None, True
    try:
        if game.store == "gog":
            found = _gog(game.id)
        elif game.store == "prism":   # and what this instance is: its version, loader and mods
            found = _minecraft()
            found["description"] += "\n\n" + game.extra.get("description", "")
    except (requests.RequestException, ValueError, KeyError, AttributeError, IndexError, TypeError):
        answered = False
    try:
        if appid:
            steam = _steam(appid)
    except (requests.RequestException, ValueError, KeyError, AttributeError):
        answered = False
    if steam:  # the store's own page first; Steam fills whatever it lacks (and has the trailers)
        found = dict(steam, **{k: v for k, v in (found or {}).items() if v})
        for name, fn in (("reviews", _reviews), ("deck", _deck)):  # ratings, for any store's copy
            try:
                found[name] = fn(appid)
            except (requests.RequestException, ValueError, KeyError, AttributeError, TypeError):
                pass
    if game.store == "epic" and not ((found or {}).get("trailer") and found.get("screenshots")):
        try:
            more = {k: v for k, v in _epic(game).items() if v and not (found or {}).get(k)}
            if more:
                found = dict(found or {"genres": [], "developer": "", "year": ""}, **more)
        except (requests.RequestException, ValueError, KeyError, AttributeError, IndexError, TypeError):
            answered = False
    if not answered:  # what an earlier look found is not lost to a bad connection
        found = dict(cached(game.key) or {}, **{k: v for k, v in (found or {}).items() if v})
        found.pop("asked", None)
    if not found or not found.get("description"):
        own = clean(game.extra.get("description", ""))
        if own:
            found = dict(found or {"genres": [], "developer": "", "year": ""}, description=own)
    result = dict(found or {}, t=time.time(), v=VERSION, **({"asked": _sources(game, appid)} if answered else {}))
    ttb = timetobeat.fetch(game.title, appid)
    if ttb is not None:
        result["ttb"] = ttb
        result["ttbLabel"] = timetobeat.label(ttb)
    elif timetobeat.configured():
        result["ttb_tried"] = time.time()  # IGDB could not be asked: again in a day, not on every look
    with _lock:
        _cache()[game.key] = result
        write_json(FILE, _cache())
    return result

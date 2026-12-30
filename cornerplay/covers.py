"""Cover and banner art for every game, from as many sources as can be found.

Covers: the store's own art first; for games whose store has none, SteamGridDB
(when an API key is set in Settings), then Steam's store search matched against
Steam's library art, then Lutris's game database (IGDB box art; no key needed), which
covers games Steam does not sell, such as World of Warcraft and the other Blizzard titles. Results, including misses, are remembered in
~/.cache/cornerplay/cover_lookup.json.

Every game also gets backup covers, wide banner ("hero") art and logos, so the UI can
fall through to the next source when one fails to load: Steam's own asset list
for the matching Steam app (looked up by title for other stores' games, cached),
the store's wide art, and SteamGridDB heroes when a key is set.
"""
import hashlib
import json
import re
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from urllib.parse import quote

from .net import QUITTING, requests, why
from .search import compact

from .config import CACHE_DIR, read_json, settings, write_json

CACHE_FILE = CACHE_DIR / "cover_lookup.json"
ASSETS_FILE = CACHE_DIR / "steam_assets.json"
ASSET_TTL = 2 * 86400  # Steam art URLs carry a version stamp: ask again every 2 days to catch new art
LOOKUP_TTL = 14 * 86400  # covers found by title are looked up again after two weeks...
MISS_TTL = 3 * 86400     # ...and misses after three days
STEAM_ASSETS = "https://shared.akamai.steamstatic.com/store_item_assets/"
STEAM_CDN = "https://cdn.cloudflare.steamstatic.com/steam/apps"
SGDB = "https://www.steamgriddb.com/api/v2"
LUTRIS = "https://lutris.net/api/games"
IGDB_IMG = "https://images.igdb.com/igdb/image/upload/t_720p/"  # 540x720 box art
_lock = threading.Lock()
_NOISE = re.compile(r"\b(game of the year|goty|definitive|complete|deluxe|standard|ultimate|remastered|"
                    r"enhanced|gold|edition|the)\b")


def hi_res() -> bool:
    """A sharp screen (1440p and up, or any desktop scaling of 125 % and more): Steam's double-size
    art is worth its download there. Steam's "library_600x900.jpg" is really 300x450 (the 600x900
    one is the _2x file), and its banner is 1920 wide (3840 in _2x, for most games)."""
    size = settings.get("screen_size") or []
    dpr = float(settings.get("screen_dpr") or 1.0)
    return (len(size) == 2 and size[0] >= 2400) or dpr >= 1.25


# Store-side platform tags (mostly the Microsoft Store's): "Fallout 76 (PC)", "Starfield (Windows)",
# "DOOM Eternal - PC", "Grounded - Windows Edition", "... for Windows 10".
_PLATFORM = re.compile(r"\s*(?:[-–:]\s*|\bfor\s+)?(?:\(\s*)?\b(?:pc|windows(?:\s*10|\s*11)?)(?:\s+(?:edition|version))?\b\s*\)?\s*$",
                       re.IGNORECASE)


def same_game(title: str) -> str:
    """The key that makes copies of one game on different stores one library entry: norm() without
    a store's platform tag at the end."""
    t = title or ""
    for _ in range(2):
        t2 = _PLATFORM.sub("", t)
        if t2 == t or not t2.strip():
            break
        t = t2
    return norm(t)


def norm(title: str) -> str:
    t = title.lower().replace("™", "").replace("®", "").replace("&", "and")
    t = _NOISE.sub(" ", t)
    return compact(t)


_EDITION = re.compile(r"\s*(?:[-–—:|]\s*)?(?:\b(?:the|game of the year|goty|definitive|complete|deluxe|standard|ultimate|"
                      r"enhanced|gold|digital|starter)\s+)+(?:edition|access)\s*$", re.IGNORECASE)


_EXTRA = re.compile(r"\s*(?:\((?:19|20)\d\d\)|\+\s.*\bDLC)\s*$", re.IGNORECASE)   # "Lure of the Temptress (1992)", "Besiege + ... DLC"


def base_title(title: str) -> str:
    """The game's name without the year, the edition or the DLC a store sells it with."""
    t = _EDITION.sub("", _EXTRA.sub("", title))
    return t if t.strip() else title


def search_terms(title: str) -> list:
    """What to type into a store's search for this game: its name without signs the search trips over
    ("LEGO® 2K Drive", "Deus Ex - Mankind Divided"), then without the edition ("Dishonored - Definitive
    Edition" is plain "Dishonored" on Steam, and searching for the long name finds nothing)."""
    def plain(t):
        return " ".join(re.sub(r"[™®©]|\s[-–—|]\s|[|:]", " ", t).split())
    return list(dict.fromkeys(t for t in (plain(title), plain(base_title(title))) if t))


# Games Steam no longer sells, or sells under another name: no search finds them, but their pages, trailers
# and scores are still there. Each id was checked against the name Steam gives it.
STEAM_IDS = {norm(t): i for t, i in {
    "Batman - The Telltale Series": 498240, "Telltale Batman Season 1": 498240, "Telltale Batman Season 2": 675260,
    "Betrayer": 243120, "Death Stranding": 1190460, "Fall Guys": 1097150, "Home - A Unique Horror Adventure": 215670,
    "Kamaeru": 1978150, "LEGO 2K Drive": 1451810, "LOVE": 269270, "MultiVersus": 1818750, "Nightingale - Legacy Mode": 1928980,
    "Pine": 1042780, "Rocket League": 252950, "Snakebird Complete": 357300, "Surviving Mars": 464920,
    "Trine 4": 690640, "WRC Generations": 1953520}.items()}


def _steam_match(title: str):
    """The app in Steam's store with this title: its search entry, {} for a definite miss, None when a search failed."""
    want = {norm(title), norm(base_title(title))}
    known = next((STEAM_IDS[w] for w in want if w in STEAM_IDS), None)
    if known:
        return {"id": known}
    for term in search_terms(title):
        r = requests.get("https://store.steampowered.com/api/storesearch/",
                         params={"term": term, "cc": "us", "l": "en"}, timeout=15)
        if r.status_code != 200:
            return None
        hit = next((i for i in r.json().get("items", []) if i.get("type") == "app" and norm(i.get("name", "")) in want), None)
        if hit:
            return hit
    for term in search_terms(title):  # the community's search knows some that the shop's leaves out
        r = requests.get("https://steamcommunity.com/actions/SearchApps/" + quote(term, safe=""), timeout=15)
        if r.status_code != 200:
            return None
        found = r.json()
        hit = next((i for i in (found if isinstance(found, list) else []) if norm(i.get("name", "")) in want), None)
        if hit:
            return {"id": int(hit["appid"]), "name": hit["name"]}
    return {}


def steam_art(appid):
    """Vertical library art for a Steam app: URL, "" if it has none, None if the call failed."""
    query = {"ids": [{"appid": int(appid)}], "context": {"country_code": "US", "language": "english"},
             "data_request": {"include_assets": True}}
    r = requests.get("https://api.steampowered.com/IStoreBrowseService/GetItems/v1",
                     params={"input_json": json.dumps(query)}, timeout=15)
    if r.status_code != 200:
        return None
    items = r.json().get("response", {}).get("store_items") or []
    assets = (items[0].get("assets") or {}) if items else {}
    name, fmt = assets.get("library_capsule"), assets.get("asset_url_format")
    if not name or not fmt:
        return ""
    return "https://shared.akamai.steamstatic.com/store_item_assets/" + fmt.replace("${FILENAME}", name)


def _steam(title: str):
    """Return a URL, "" for a definite miss, or None when the lookup itself failed."""
    match = _steam_match(title)
    if not match:
        return None if match is None else ""
    return steam_art(match["id"])


def _lutris(title: str):
    """IGDB box art via Lutris's game list: URL, "" for a definite miss, None when the call failed."""
    r = requests.get(LUTRIS, params={"search": title}, timeout=15)
    if r.status_code != 200:
        return None
    want = norm(title)
    hit = next((g for g in r.json().get("results") or []
                if norm(g.get("name", "")) == want and g.get("coverart")), None)
    if not hit:
        return ""
    # ".../media/igdb/cover_big/co2l7z.jpg": the same picture from IGDB, larger.
    m = re.search(r"/igdb/[^/]+/([A-Za-z0-9_]+)\.(?:jpg|png)$", hit["coverart"])
    return IGDB_IMG + m.group(1) + ".jpg" if m else hit["coverart"]


def _steamgriddb(title: str, key: str):
    h = {"Authorization": "Bearer " + key}
    r = requests.get(f"{SGDB}/search/autocomplete/{quote(title, safe='')}", headers=h, timeout=15)
    if r.status_code in (401, 403):
        raise PermissionError("SteamGridDB rejected the API key")
    if r.status_code != 200:
        return None
    hits = r.json().get("data") or []
    if not hits:
        return ""
    want = norm(title)
    game = next((g for g in hits if norm(g.get("name", "")) == want), hits[0])
    r = requests.get(f"{SGDB}/grids/game/{game['id']}", headers=h, timeout=15,
                     params={"dimensions": "600x900", "types": "static", "nsfw": "false"})
    if r.status_code != 200:
        return None
    grids = r.json().get("data") or []
    return grids[0]["url"] if grids else ""


def _lookup(title: str, key: str, appid=None):
    found = None
    if appid:  # the store told us exactly which Steam app this is
        found = steam_art(appid)
        if found:
            return found
    if key:
        found = _steamgriddb(title, key)
    if not found:
        steam = _steam(title)
        found = steam if steam is not None else found
    if not found:
        lutris = _lutris(title)
        found = lutris if lutris is not None else found
    return found


def fill(games) -> str:
    """Set .cover on games that only have wide/square/no art. Returns a warning or ""."""
    todo = [g for g in games if g.store != "steam" and g.id != "battlenet-app"
            and (not g.cover or g.cover == g.cover_fallback)]
    if not todo:
        return ""
    key = settings.get("steamgriddb_key").strip()
    with _lock:
        cache = read_json(CACHE_FILE) or {}
    source = "sgdb" if key else "steam"
    warning = []

    hints = {g.title: g.extra.get("steam_appid") for g in todo if g.extra.get("steam_appid")}

    def art_title(g):  # a Minecraft instance is named by you; its art is Minecraft's
        return g.extra.get("art_title") or g.title

    def one(title):
        if QUITTING.is_set():
            return title, None
        try:
            return title, _lookup(title, key, hints.get(title))
        except PermissionError as e:
            warning.append(str(e))
        except (requests.RequestException, ValueError, KeyError):
            pass
        return title, None

    def cache_key(title):
        return f"{source}:{norm(title)}"

    now = time.time()

    def fresh(k):
        stamp = cache.get(k + "#t", 0)
        if k in cache and not cache[k] and not cache.get(k + "#lutris"):
            return False  # a miss from before Lutris was asked
        return k in cache and now - stamp < (LOOKUP_TTL if cache[k] else MISS_TTL)

    missing = sorted({art_title(g) for g in todo if not fresh(cache_key(art_title(g)))})
    if missing:
        with ThreadPoolExecutor(4) as pool:
            for title, url in pool.map(one, missing):
                if url is not None:  # None = lookup failed, try again next refresh
                    cache[cache_key(title)] = url
                    cache[cache_key(title) + "#t"] = now
                    cache[cache_key(title) + "#lutris"] = 1
        with _lock:
            merged = read_json(CACHE_FILE) or {}
            merged.update(cache)
            write_json(CACHE_FILE, merged)
    for g in todo:
        url = cache.get(cache_key(art_title(g)))
        if url:
            g.cover = url
    return warning[0] if warning else ""


def fill_all(games) -> str:
    """Covers for games without one, then backup covers and banners for every game."""
    warning = fill(games)
    try:
        add_backup_art(games)
    except Exception as e:  # art is never worth failing a refresh
        warning = warning or f"Could not get artwork: {why(e)}"
    return warning



# --- backup covers and banners --------------------------------------------

def steam_assets(appids) -> dict:
    """{appid: {"cover", "cover2x", "hero", "hero2x", "header", "header2x"}} from Steam's store API.

    Up to 50 apps per request; cached for ASSET_TTL. These are the exact file names,
    so they work for newer games whose art is not at the old fixed CDN paths.
    """
    appids = sorted({str(a) for a in appids if str(a).isdigit()})
    with _lock:
        cache = read_json(ASSETS_FILE) or {}
    now = time.time()
    def is_stale(e):  # entries from before hero2x/header2x or tags were kept are asked again once
        return now - e.get("t", 0) > ASSET_TTL or ("cover" in e and ("hero2x" not in e or "tags" not in e))
    stale = [a for a in appids if is_stale(cache.get(a) or {})]
    fresh = {}
    for i in range(0, len(stale), 50):
        if QUITTING.is_set():
            break
        chunk = stale[i:i + 50]
        query = {"ids": [{"appid": int(a)} for a in chunk],
                 "context": {"country_code": "US", "language": "english"},
                 "data_request": {"include_assets": True, "include_tag_count": 20}}
        try:
            r = requests.get("https://api.steampowered.com/IStoreBrowseService/GetItems/v1",
                             params={"input_json": json.dumps(query)}, timeout=20)
            r.raise_for_status()
            items = r.json().get("response", {}).get("store_items") or []
        except (requests.RequestException, ValueError):
            break  # offline: keep what the cache has
        got = {}
        for it in items:
            assets = it.get("assets") or {}
            fmt = assets.get("asset_url_format")

            def url(name, assets=assets, fmt=fmt):
                return STEAM_ASSETS + fmt.replace("${FILENAME}", assets[name]) if fmt and assets.get(name) else ""
            got[str(it.get("appid") or it.get("id"))] = {
                "cover": url("library_capsule"), "cover2x": url("library_capsule_2x"),
                "hero": url("library_hero"), "hero2x": url("library_hero_2x"),
                "header": url("header"), "header2x": url("header_2x"), "t": now,
                "tags": [[t["tagid"], t.get("weight", 0)] for t in it.get("tags") or [] if t.get("tagid")]}
        for a in chunk:
            fresh[a] = got.get(a, {"t": now})
    if fresh:
        with _lock:
            merged = read_json(ASSETS_FILE) or {}
            merged.update(fresh)
            write_json(ASSETS_FILE, merged)
        cache.update(fresh)
    return {a: cache.get(a) or {} for a in appids}


def _steam_id(title):
    """Steam app id for a title: int, 0 for a definite miss, None when the lookup failed."""
    hit = _steam_match(title)
    return None if hit is None else int(hit.get("id") or 0)


def _sgdb_hero(title, key):
    h = {"Authorization": "Bearer " + key}
    r = requests.get(f"{SGDB}/search/autocomplete/{quote(title, safe='')}", headers=h, timeout=15)
    if r.status_code != 200:
        return None
    hits = r.json().get("data") or []
    if not hits:
        return ""
    want = norm(title)
    game = next((g for g in hits if norm(g.get("name", "")) == want), hits[0])
    r = requests.get(f"{SGDB}/heroes/game/{game['id']}", headers=h, timeout=15,
                     params={"types": "static", "nsfw": "false"})
    if r.status_code != 200:
        return None
    heroes = r.json().get("data") or []
    return heroes[0]["url"] if heroes else ""


def _sgdb_logo(title, key):
    """A game's own logo from SteamGridDB: URL, "" when it has none, None when the lookup failed.
    Only for a game of that very name: another game's logo is worse than none."""
    h = {"Authorization": "Bearer " + key}
    want, game = {norm(title), norm(base_title(title))}, None
    for term in search_terms(title):
        r = requests.get(f"{SGDB}/search/autocomplete/{quote(term, safe='')}", headers=h, timeout=15)
        if r.status_code != 200:
            return None
        hits = r.json().get("data") or []
        game = next((g for g in hits if norm(g.get("name", "")) in want), None)
        if not game and " " in base_title(title).strip():
            # "Fallout 2" is "Fallout 2: A Post Nuclear Role Playing Game" there: only when one game alone fits
            longer = [g for g in hits if norm(re.split(r":|\(", g.get("name", ""))[0]) in want]
            game = longer[0] if len(longer) == 1 else None
        if game:
            break
    if not game:
        return ""
    r = requests.get(f"{SGDB}/logos/game/{game['id']}", headers=h, timeout=15,
                     params={"types": "static", "nsfw": "false", "humor": "false"})
    if r.status_code != 200:
        return None
    logos = [x for x in r.json().get("data") or [] if x.get("url")]
    # the publisher's own before one redrawn, and not one in another language's letters
    logos.sort(key=lambda x: (x.get("language", "en") != "en", x.get("style") != "official"))
    return logos[0]["url"] if logos else ""


def _cached_lookups(kind, titles, fn):
    """Run fn(title) for titles not yet in the lookup cache. Misses are kept too, for LOOKUP_TTL: art gets
    added, and one kept for good (as they were before they had a time) is never found."""
    with _lock:
        cache = read_json(CACHE_FILE) or {}
    now = time.time()

    def known(k):
        if k in cache and not cache[k] and kind == "appid" and not cache.get(k + "#community"):
            return False  # a miss from before Steam's community was asked
        return k in cache and (bool(cache[k]) or now - cache.get(k + "#t", 0) < LOOKUP_TTL)
    todo = sorted({t for t in titles if not known(f"{kind}:{norm(t)}")})
    if todo:
        def one(t):
            if QUITTING.is_set():
                return t, None
            try:
                return t, fn(t)
            except (requests.RequestException, ValueError, KeyError):
                return t, None
        found = {}
        with ThreadPoolExecutor(4) as pool:
            for t, v in pool.map(one, todo):
                if v is not None:  # None = the lookup failed; try again next refresh
                    found[f"{kind}:{norm(t)}"] = v
                    found[f"{kind}:{norm(t)}#t"] = now
                    if kind == "appid" and not v:
                        found[f"{kind}:{norm(t)}#community"] = 1
        if found:
            with _lock:
                merged = read_json(CACHE_FILE) or {}
                merged.update(found)
                write_json(CACHE_FILE, merged)
            cache.update(found)
    return {t: cache.get(f"{kind}:{norm(t)}") for t in titles}


def _unique_list(urls):
    out = []
    for u in urls:
        if u and u not in out:
            out.append(u)
    return out


def _add(lst, *urls):
    for u in urls:
        if u and u not in lst:
            lst.append(u)


def add_backup_art(games):
    """Fill g.extra["covers"] (backup portrait covers) and g.extra["heroes"] (wide banners), best first."""
    games = [g for g in games if g.id != "battlenet-app"]
    others = [g for g in games if g.store != "steam" and not g.extra.get("steam_appid")]
    ids = _cached_lookups("appid", [g.title for g in others], _steam_id)
    for g in others:
        if ids.get(g.title):
            g.extra["steam_appid"] = ids[g.title]

    def appid(g):
        return g.id if g.store == "steam" else str(g.extra.get("steam_appid") or "")

    assets = steam_assets(appid(g) for g in games if appid(g))
    from . import steamappinfo
    steam_known = steamappinfo.known()
    key = settings.get("steamgriddb_key").strip()
    sgdb = _cached_lookups("sgdbhero", [g.title for g in games], lambda t: _sgdb_hero(t, key)) if key else {}
    # Steam's client only knows the logos of games you have there; for the others Steam's address is a guess.
    bare = [g.title for g in games if not g.extra.get("store_logos") and not (steam_known.get(appid(g)) or {}).get("logo")]
    sgdb_logos = _cached_lookups("sgdblogo", bare, lambda t: _sgdb_logo(t, key)) if key else {}

    for g in games:
        a = assets.get(appid(g)) or {}
        covers, heroes = [], []
        # Epic's wide art is its advertising: the title is printed on it, and would stand there twice
        # beside the logo. Banners made without one go first.
        own_heroes = g.extra.get("store_heroes") or []
        if g.store != "epic":
            _add(heroes, *own_heroes)
        # Steam's current capsule (its URL changes whenever the art does) goes first; the
        # store's own art, which can be an old copy, becomes a backup.
        # Steam's own "portrait.png" is a stand-in it generates when a publisher uploaded no cover
        # (the wide banner on a blurred background): never above real art, only as a last resort.
        generated = "portrait.png" in (a.get("cover") or "")
        sharp = hi_res()
        g.extra["current_cover"] = "" if generated else (sharp and a.get("cover2x")) or a.get("cover", "")
        if g.extra["current_cover"] and g.cover:
            _add(covers, g.cover)
        if not generated:
            _add(covers, a.get("cover2x"), a.get("cover"))
        if appid(g):
            if sharp:
                _add(covers, f"{STEAM_CDN}/{appid(g)}/library_600x900_2x.jpg")
            _add(covers, f"{STEAM_CDN}/{appid(g)}/library_600x900.jpg")
        # The store API's hashed links first: they exist for every game, while the old fixed
        # paths (library_hero.jpg, header.jpg) answer 404 for most games from 2025 on, and their
        # _2x for many older ones. The fixed paths stay as backups for when the API is unreachable.
        if sharp:
            _add(heroes, a.get("hero2x"))
        _add(heroes, a.get("hero"), sgdb.get(g.title))
        _add(heroes, *own_heroes)
        if sharp and appid(g):  # not every game has it: the next one is tried when it fails
            _add(heroes, f"{STEAM_CDN}/{appid(g)}/library_hero_2x.jpg")
        if appid(g):
            _add(heroes, f"{STEAM_CDN}/{appid(g)}/library_hero.jpg")
        if sharp:
            _add(heroes, a.get("header2x"))
        _add(heroes, a.get("header"), g.cover_fallback)  # wide store art: better than nothing
        logos = list(g.extra.get("store_logos") or [])
        if appid(g):
            local = steam_known.get(appid(g)) or {}  # the Steam client's own, hashed logo path
            if sharp and local.get("logo2x"):
                _add(logos, f"{STEAM_ASSETS}steam/apps/{appid(g)}/{local['logo2x']}")
            if local.get("logo"):
                _add(logos, f"{STEAM_ASSETS}steam/apps/{appid(g)}/{local['logo']}")
            _add(logos, f"{STEAM_ASSETS}steam/apps/{appid(g)}/logo.png")
        _add(logos, sgdb_logos.get(g.title))
        if generated:
            covers = [u for u in covers if "portrait" not in u] + [a.get("cover"), a.get("cover2x")]
        primary = g.extra["current_cover"] or g.cover
        g.extra["covers"] = [u for u in _unique_list(covers) if u and u != primary]
        g.extra["heroes"] = heroes
        g.extra["tags"] = a.get("tags") or []
        g.extra["logos"] = logos


# --- animated art (TV mode) ------------------------------------------------------------
ANIMATED_FILE = CACHE_DIR / "animated_art.json"
ANIMATED_TTL = 14 * 86400
# What Qt can play (APNG and WebM it cannot) and SteamGridDB serves: it refuses "image/gif" for
# grids and heroes with 400 "Invalid mime type", which once made every lookup come back empty.
ANIMATED_MIMES = "image/webp"
ANIMATED_V = 2  # entries from before that fix are looked up again


def _sgdb_game_id(title, appid, h):
    if appid:
        r = requests.get(f"{SGDB}/games/steam/{appid}", headers=h, timeout=15)
        if r.status_code == 200 and (r.json().get("data") or {}).get("id"):
            return r.json()["data"]["id"]
    r = requests.get(f"{SGDB}/search/autocomplete/{quote(title, safe='')}", headers=h, timeout=15)
    if r.status_code in (401, 403):
        raise PermissionError("SteamGridDB rejected the API key")
    hits = (r.json().get("data") or []) if r.status_code == 200 else []
    want = norm(title)
    game = next((g for g in hits if norm(g.get("name", "")) == want), None)
    return game["id"] if game else None


def animated_cached(key):
    hit = (read_json(ANIMATED_FILE) or {}).get(key)
    fresh = hit and hit.get("v") == ANIMATED_V and time.time() - hit.get("t", 0) < ANIMATED_TTL
    return hit if fresh else None


def animated(key, title, appid, sgdb_key):
    """Animated cover and banner for a game from SteamGridDB: {"grid", "hero"} ("" when there
    is none); None when the lookup failed (tried again next time)."""
    h = {"Authorization": "Bearer " + sgdb_key}
    try:
        gid = _sgdb_game_id(title, appid, h)
        out = {"grid": "", "hero": ""}
        if gid:
            for kind, path, extra in (("grid", "grids", {"dimensions": "600x900,342x482,660x930"}),
                                      ("hero", "heroes", {})):
                r = requests.get(f"{SGDB}/{path}/game/{gid}", headers=h, timeout=15,
                                 params=dict(extra, types="animated", mimes=ANIMATED_MIMES, nsfw="false"))
                if r.status_code != 200:  # refused or failed: not known, so not remembered as "none"
                    return None
                items = r.json().get("data") or []
                out[kind] = items[0]["url"] if items else ""
    except (requests.RequestException, ValueError, KeyError, PermissionError):
        return None
    with _lock:
        data = read_json(ANIMATED_FILE) or {}
        data[key] = dict(out, t=time.time(), v=ANIMATED_V)
        write_json(ANIMATED_FILE, data)
    return out


# --- animated covers in the library: a sheet of small frames per game ---------------------------
# SteamGridDB's animated covers are 15 to 50 MB of WebP at 600x900, 30 to 50 frames a second:
# decoding one costs about 3.5 ms a frame on the UI thread, so a screen of them froze the window.
# Each is turned once, in the background, into one still picture of small frames that the card
# steps through by moving it (the GPU does the rest), kept in the cache folder.
ANIMATED_DIR = CACHE_DIR / "animated"
SHEET_W, SHEET_H = 180, 270   # a frame (covers are 2:3)
SHEET_FPS = 12
SHEET_MAX = 96                # 8 s at most, so the sheet stays a small texture
SHEET_COLS = 8
SHEET_KEEP = 400 * 1024 * 1024  # the folder is trimmed, oldest first, past this
SHEET_FAILED = set()          # art that could not be made into a sheet this run (not tried again)


def _sheet_base(url):
    return ANIMATED_DIR / hashlib.sha1(url.encode()).hexdigest()


def animated_sheet_cached(url):
    """The sheet made from animated art at url: {"src", "cols", "n", "w", "h", "fps"}, or None."""
    if not url:
        return None
    base = _sheet_base(url)
    meta, img = read_json(base.with_suffix(".json")), base.with_suffix(".jpg")
    if not meta or not img.is_file():
        return None
    from PySide6.QtCore import QUrl
    return dict(meta, src=QUrl.fromLocalFile(str(img)).toString())


def build_sheet(src, dest):
    """Animated art (any format Qt reads) as one picture of small frames, SHEET_COLS wide, one every
    1/SHEET_FPS s of the animation; returns its meta, or None when it has no frames."""
    from PySide6.QtCore import Qt
    from PySide6.QtGui import QImage, QImageReader, QPainter
    r = QImageReader(str(src))
    frames, t, due = [], 0.0, 0.0
    while len(frames) < SHEET_MAX:
        img = r.read()
        if img.isNull():
            break
        if t >= due:
            frames.append(img.scaled(SHEET_W, SHEET_H, Qt.KeepAspectRatioByExpanding, Qt.SmoothTransformation))
            due += 1000 / SHEET_FPS
        t += max(r.nextImageDelay(), 10)
    if not frames:
        return None
    rows = (len(frames) + SHEET_COLS - 1) // SHEET_COLS
    sheet = QImage(SHEET_W * SHEET_COLS, SHEET_H * rows, QImage.Format_RGB32)
    sheet.fill(Qt.black)
    p = QPainter(sheet)
    for i, f in enumerate(frames):
        p.drawImage((i % SHEET_COLS) * SHEET_W, (i // SHEET_COLS) * SHEET_H, f,
                    (f.width() - SHEET_W) // 2, (f.height() - SHEET_H) // 2, SHEET_W, SHEET_H)
    p.end()
    if not sheet.save(str(dest), "JPG", 85):
        return None
    return {"cols": SHEET_COLS, "n": len(frames), "w": SHEET_W, "h": SHEET_H, "fps": SHEET_FPS}


def _trim_sheets():
    files = sorted((f for f in ANIMATED_DIR.glob("*.jpg")), key=lambda f: f.stat().st_mtime, reverse=True)
    total = 0
    for f in files:
        total += f.stat().st_size
        if total > SHEET_KEEP:
            f.unlink(missing_ok=True)
            f.with_suffix(".json").unlink(missing_ok=True)


def animated_sheet(url):
    """Download animated art and make its sheet (or reuse the one made before); None when it fails."""
    hit = animated_sheet_cached(url)
    if hit or not url or url in SHEET_FAILED:
        return hit
    ANIMATED_DIR.mkdir(parents=True, exist_ok=True)
    base = _sheet_base(url)
    part = base.with_suffix(".part")
    meta = None
    try:
        r = requests.get(url, stream=True, timeout=30)
        if r.status_code == 200:
            with open(part, "wb") as f:
                for chunk in r.iter_content(1 << 16):
                    f.write(chunk)
            meta = build_sheet(part, base.with_suffix(".jpg"))
    except (requests.RequestException, OSError):
        return None  # the network: tried again next time
    finally:
        part.unlink(missing_ok=True)
    if not meta:
        SHEET_FAILED.add(url)
        return None
    write_json(base.with_suffix(".json"), meta)
    _trim_sheets()
    return animated_sheet_cached(url)

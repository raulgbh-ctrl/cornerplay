"""Achievements: Steam's from its Web API (the Web API key from Settings, else the Steam sign-in
in Accounts), GOG's from GOG Galaxy's gameplay API with your GOG sign-in, Epic's from the Epic
launcher's own service with legendary's sign-in, Xbox's from the Xbox backend.

Epic: what a game has (names, icons, rarity, XP) is public, asked by the game's namespace; what
you unlocked is asked as you (legendary's access token). A game you never played answers
"ServiceError": nothing unlocked yet.

GOG: each game has its own Galaxy client id and secret (in its build manifest). A token for
that client is made from your GOG sign-in (the way GOG Galaxy and gogdl do for cloud saves,
without starting a new session), then gameplay.gog.com lists the game's achievements.
Xbox's from the Xbox backend (xodus-cli achievements <title id>) with your Xbox sign-in.

Two files, both keyed the same way (Steam games by app id, GOG games "gog:<id>", Epic games
"epic:<app name>", Xbox games "xbox:<title id>"):
- FILE: progress, {"done", "total"} (Xbox adds "score", "scoreTotal"): the covers' rings and the
  game page's count, read often.
- LISTS: each game's achievements one by one (the Achievements window, and what you unlocked
  while playing), as {"items": [item...], "partial"}. An item:
      {"id", "name", "desc", "icon", "iconLocked", "done", "time", "rarity", "hidden", "points", "progress"}
  time: when it was unlocked (Unix time, 0 when locked or unknown); rarity: % of players who
  have it (-1 unknown); hidden: its name or description is kept secret until unlocked; points:
  gamerscore (Xbox) or XP (Epic), else 0; progress: how far towards a locked one, 0..1 (Epic,
  Xbox; -1 unknown). partial: the game only shows the achievements you have (GOG's
  "only_unlocked_visible"), so how many there are is unknown.
"""
import time
from datetime import datetime

from .net import requests

from .config import CACHE_DIR, read_json, write_json

API = "https://api.steampowered.com/ISteamUserStats/GetPlayerAchievements/v1/"
SCHEMA = "https://api.steampowered.com/ISteamUserStats/GetSchemaForGame/v2/"
GLOBAL = "https://api.steampowered.com/ISteamUserStats/GetGlobalAchievementPercentagesForApp/v2/"
EPIC_GRAPHQL = "https://launcher.store.epicgames.com/graphql"
EPIC_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) EpicGamesLauncher"
EPIC_LOCALE = {"ro": "ro"}  # the interface language -> Epic's locale (else en-US)
FILE = CACHE_DIR / "steam_achievements.json"
LISTS = CACHE_DIR / "achievement_lists.json"
GOG_CLIENTS = CACHE_DIR / "gog_clients.json"  # per game: its Galaxy client id and secret (from the build manifest)
TTL = 6 * 3600
STEAM_LANG = {"ro": "romanian"}  # the interface language -> Steam's name for it (else English)

_all = {"t": 0, "data": {}}
_steam_meta = {}  # (appid, lang) -> (schema by api name, rarity by api name): they do not change while playing


def _summary(items):
    return {"done": sum(1 for a in items if a["done"]), "total": len(items)} if items else {}


def _save(key, summary, items, partial=False):
    """Store a game's progress (FILE) and its list (LISTS)."""
    data = read_json(FILE) or {}
    data[key] = dict(summary, t=time.time())
    write_json(FILE, data)
    lists = read_json(LISTS) or {}
    lists[key] = {"items": items, "partial": partial, "t": time.time()}
    write_json(LISTS, lists)
    _all["t"] = 0


def _when(value):
    """An unlock time as Unix time: Steam's number, GOG's and Xbox's ISO dates; 0 when not known."""
    if not value:
        return 0
    if isinstance(value, (int, float)):
        return int(value)
    try:
        return int(datetime.fromisoformat(str(value).replace("Z", "+00:00")).timestamp())
    except ValueError:
        return 0


def _pct(value):
    try:
        return round(float(value), 1)
    except (TypeError, ValueError):
        return -1.0


# --- Steam --------------------------------------------------------------------------------
def steam_list(appid, key, steamid, lang="", token=""):
    """Steam: {"items", "done", "total"} ({} when the game has none or the profile is private);
    None when Steam could not be asked. key: the Web API key; without one, token: the Steam
    sign-in's access token. "refused" in the answer: Steam would not take either."""
    lang = STEAM_LANG.get(lang, "english")
    auth = {"key": key} if key else {"access_token": token}
    try:
        r = requests.get(API, params={"appid": appid, "steamid": steamid, "l": lang, **auth}, timeout=15)
        if r.status_code in (401, 403):
            return {"refused": True}
        stats = r.json().get("playerstats") or {}
    except (requests.RequestException, ValueError):
        return None
    if r.status_code == 400 or stats.get("success") is False:
        _save(str(appid), {}, [])  # "Requested app has no stats", or a private profile
        return {}
    if r.status_code != 200:
        return None
    mine = stats.get("achievements") or []
    if not mine:
        _save(str(appid), {}, [])
        return {}
    meta = _steam_meta.get((str(appid), lang))
    if meta is None:
        schema, rare = {}, {}
        try:
            s = requests.get(SCHEMA, params={"appid": appid, "l": lang, **auth}, timeout=15).json()
            for a in ((s.get("game") or {}).get("availableGameStats") or {}).get("achievements") or []:
                schema[a.get("name")] = a
        except (requests.RequestException, ValueError, AttributeError):
            pass
        try:
            g = requests.get(GLOBAL, params={"gameid": appid}, timeout=15).json()
            for a in (g.get("achievementpercentages") or {}).get("achievements") or []:
                rare[a.get("name")] = _pct(a.get("percent"))
        except (requests.RequestException, ValueError, AttributeError):
            pass
        meta = (schema, rare)
        if schema:  # not remembered when Steam did not answer: asked again next time
            _steam_meta[(str(appid), lang)] = meta
    schema, rare = meta
    items = []
    for a in mine:
        api = a.get("apiname") or ""
        s = schema.get(api) or {}
        done = bool(a.get("achieved"))
        items.append({"id": api, "name": a.get("name") or s.get("displayName") or api,
                      "desc": a.get("description") or s.get("description") or "",
                      "icon": s.get("icon") or "", "iconLocked": s.get("icongray") or s.get("icon") or "",
                      "done": done, "time": int(a.get("unlocktime") or 0) if done else 0,
                      "rarity": rare.get(api, -1.0), "hidden": bool(s.get("hidden")), "points": 0, "progress": -1.0})
    summary = _summary(items)
    _save(str(appid), summary, items)
    return dict(summary, items=items)


def fetch(appid, key, steamid):
    """{"done": n, "total": m} ({} when the game has none); None when the call failed."""
    got = steam_list(appid, key, steamid)
    return None if got is None or got.get("refused") else {k: got[k] for k in ("done", "total") if k in got}


# --- GOG ----------------------------------------------------------------------------------
def gog_list(store, game_id):
    """GOG: {"items", "done", "total", "partial"} ({} when it has none); None when it could not
    be asked."""
    import json
    import zlib
    user = (read_json(CACHE_DIR / "gog_user.json") or {}).get("galaxyUserId")
    creds = store._creds() if store.logged_in() else None
    if not user or not creds:
        return None
    clients = read_json(GOG_CLIENTS) or {}
    partial = False
    try:
        client = clients.get(game_id)
        if client is None:
            builds = requests.get(f"https://content-system.gog.com/products/{game_id}/os/windows/builds",
                                  params={"generation": 2}, timeout=20).json()
            items = builds.get("items") or []
            client = {}
            if items:
                raw = requests.get(items[0]["link"], timeout=30).content
                try:
                    meta = json.loads(zlib.decompress(raw))
                except zlib.error:
                    meta = json.loads(raw)
                if meta.get("clientId") and meta.get("clientSecret"):
                    client = {"id": meta["clientId"], "secret": meta["clientSecret"]}
            clients[game_id] = client
            write_json(GOG_CLIENTS, clients)
        raw_items = []
        if client:
            r = requests.get("https://auth.gog.com/token", timeout=20, params={
                "client_id": client["id"], "client_secret": client["secret"], "grant_type": "refresh_token",
                "refresh_token": creds["refresh_token"], "without_new_session": "1"})
            if not r.ok:
                return None
            token = r.json()["access_token"]
            r = requests.get(f"https://gameplay.gog.com/clients/{client['id']}/users/{user}/achievements",
                             headers={"Authorization": f"Bearer {token}"}, timeout=20)
            if r.status_code != 404:
                r.raise_for_status()
                body = r.json()
                raw_items = body.get("items") or []
                partial = body.get("achievements_mode") == "only_unlocked_visible"
    except (requests.RequestException, ValueError, KeyError, TypeError):
        return None
    items = [{"id": str(a.get("achievement_key") or a.get("achievement_id") or ""),
              "name": a.get("name") or "", "desc": a.get("description") or "",
              "icon": a.get("image_url_unlocked") or "", "iconLocked": a.get("image_url_locked") or a.get("image_url_unlocked") or "",
              "done": bool(a.get("date_unlocked")), "time": _when(a.get("date_unlocked")),
              "rarity": _pct(a.get("rarity")) if a.get("rarity") is not None else -1.0,
              "hidden": a.get("visible") is False, "points": 0, "progress": -1.0}
             for a in raw_items if isinstance(a, dict)]
    # Only the unlocked ones are shown: how many there are in all is not known.
    summary = {"done": len(items), "partial": True} if partial and items else _summary(items)
    _save("gog:" + game_id, summary, items, partial)
    return dict(summary, items=items, partial=partial)


def gog_fetch(store, game_id):
    """{"done", "total"} for a GOG game ({} when it has none); None when it could not be asked."""
    got = gog_list(store, game_id)
    return None if got is None else {k: got[k] for k in ("done", "total") if k in got}


# --- Epic ---------------------------------------------------------------------------------
def _epic_ask(query, token=""):
    headers = {"User-Agent": EPIC_AGENT}
    if token:
        headers["Authorization"] = "bearer " + token
    r = requests.post(EPIC_GRAPHQL, json={"query": query}, headers=headers, timeout=20)
    if r.status_code in (401, 403):
        raise PermissionError
    r.raise_for_status()
    return r.json().get("data") or {}


def _gql(text):
    return str(text).replace("\\", "\\\\").replace('"', '\\"')


def epic_list(app_name, namespace, account_id, token, lang=""):
    """Epic: {"items", "done", "total"} ({} when the game has none); None when Epic could not be
    asked; {"refused": True} when it would not take the sign-in (it ran out)."""
    if not namespace:
        return None
    locale = EPIC_LOCALE.get(lang, "en-US")
    try:
        defs = _epic_ask('{ Achievement { productAchievementsRecordBySandbox(sandboxId: "%s", locale: "%s") '
                         '{ productId achievements { achievement { name hidden unlockedDisplayName lockedDisplayName '
                         'unlockedDescription lockedDescription unlockedIconLink lockedIconLink XP rarity { percent } } } } } }'
                         % (_gql(namespace), _gql(locale)))
        record = (defs.get("Achievement") or {}).get("productAchievementsRecordBySandbox") or {}
        product, rows = record.get("productId"), record.get("achievements") or []
        if not product or not rows:
            _save("epic:" + app_name, {}, [])
            return {}
        mine = {}
        if account_id and token:
            data = _epic_ask('{ PlayerProfile { playerProfile(epicAccountId: "%s") { productAchievements(productId: "%s") '
                             '{ __typename ... on PlayerProductAchievementsResponseSuccess { data { playerAchievements '
                             '{ playerAchievement { achievementName unlocked unlockDate progress } } } } } } } }'
                             % (_gql(account_id), _gql(product)), token)
            answer = ((data.get("PlayerProfile") or {}).get("playerProfile") or {}).get("productAchievements") or {}
            for row in ((answer.get("data") or {}).get("playerAchievements")) or []:
                a = row.get("playerAchievement") or {}
                if a.get("achievementName"):
                    mine[a["achievementName"]] = a
    except PermissionError:
        return {"refused": True}
    except (requests.RequestException, ValueError, AttributeError, TypeError):
        return None
    items = []
    for row in rows:
        a = row.get("achievement") or {}
        if not a.get("name"):
            continue
        me = mine.get(a["name"]) or {}
        done = me.get("unlocked") is True
        try:
            prog = float(me.get("progress")) if me.get("progress") is not None and not done else -1.0
        except (TypeError, ValueError):
            prog = -1.0
        if prog > 1:
            prog /= 100  # some records carry a percentage
        items.append({"id": a["name"], "name": a.get("unlockedDisplayName") or a.get("lockedDisplayName") or a["name"],
                      "desc": a.get("unlockedDescription") or a.get("lockedDescription") or "",
                      "icon": a.get("unlockedIconLink") or "", "iconLocked": a.get("lockedIconLink") or a.get("unlockedIconLink") or "",
                      "done": done, "time": _when(me.get("unlockDate")) if done else 0,
                      "rarity": _pct((a.get("rarity") or {}).get("percent")) if a.get("rarity") else -1.0,
                      "hidden": bool(a.get("hidden")), "points": int(a.get("XP") or 0),
                      "progress": max(0.0, min(1.0, prog)) if prog > 0 else -1.0})
    summary = _summary(items)
    _save("epic:" + app_name, summary, items)
    return dict(summary, items=items)


# --- Xbox ---------------------------------------------------------------------------------
def _xbox_item(a):
    """One achievement as the backend writes it ({"id", "name", "description", "state":
    "unlocked"/"locked"/"in-progress", "secret", "revoked", "gamerscore", "unlockedAt",
    "iconUrl", "progress": 0..100}); the Xbox service's own shape is read too."""
    icon = a.get("icon") or a.get("image") or a.get("iconUrl") or ""
    if not icon:  # the Xbox achievements service's own shape
        icon = next((m.get("url") for m in a.get("mediaAssets") or [] if isinstance(m, dict) and m.get("url")), "")
    done = str(a.get("state") or a.get("progressState") or "").lower() in ("unlocked", "achieved")
    when = (a.get("timeUnlocked") or a.get("time_unlocked") or a.get("unlockedAt") or a.get("unlocked_at")
            or (a.get("progression") or {}).get("timeUnlocked"))
    rare = a.get("rarity")
    if isinstance(rare, dict):
        rare = rare.get("currentPercentage")
    try:
        prog = float(a.get("progress")) / 100 if a.get("progress") is not None and not done else -1.0
    except (TypeError, ValueError):
        prog = -1.0
    return {"id": str(a.get("id") or a.get("name") or ""), "name": a.get("name") or a.get("title") or "",
            "desc": (a.get("description") if done else a.get("lockedDescription")) or a.get("description") or "",
            "icon": icon, "iconLocked": icon, "done": done,
            "time": _when(when) if done and not str(when or "").startswith("0001") else 0,
            "rarity": _pct(rare) if rare is not None else -1.0,
            "hidden": bool(a.get("isSecret") or a.get("secret")), "points": int(a.get("gamerscore") or 0),
            "progress": max(0.0, min(1.0, prog)) if prog >= 0 else -1.0}


def xbox_list(title_id):
    """Xbox: {"items", "done", "total", "score", "scoreTotal"} ({} when it has none); None when the
    backend could not be asked (not signed in, offline)."""
    import json
    import subprocess
    from .xodus import quiet_backend
    exe = quiet_backend()
    if not exe or not title_id:
        return None
    try:
        r = subprocess.run([exe, "achievements", str(title_id), "--json"], capture_output=True, text=True,
                           timeout=60, stdin=subprocess.DEVNULL)
        raw = (json.loads(r.stdout) or {}).get("items") if r.returncode == 0 and r.stdout.strip() else None
    except (OSError, subprocess.SubprocessError, ValueError, AttributeError):
        return None
    if not isinstance(raw, list):
        return None
    items = [_xbox_item(a) for a in raw if isinstance(a, dict) and not a.get("revoked")]
    summary = _summary(items)
    if items:
        summary.update(score=sum(a["points"] for a in items if a["done"]), scoreTotal=sum(a["points"] for a in items))
    _save("xbox:" + str(title_id), summary, items)
    return dict(summary, items=items)


def xbox_fetch(title_id):
    """{"done", "total", "score", "scoreTotal"} for an Xbox game ({} when it has none); None when
    the backend could not be asked (not signed in, offline)."""
    got = xbox_list(title_id)
    return None if got is None else {k: v for k, v in got.items() if k != "items"}


# --- what is stored -----------------------------------------------------------------------
def progress(appid):
    """0..1 of achievements earned, from what is already stored (no network; any age), or -1."""
    now = time.time()
    if now - _all["t"] > 60:  # re-read the file at most once a minute, not once per cover
        _all["data"], _all["t"] = read_json(FILE) or {}, now
    d = _all["data"].get(str(appid)) or {}
    return d["done"] / d["total"] if d.get("total") else -1.0


def cached(appid):
    d = (read_json(FILE) or {}).get(str(appid))
    return d if d and time.time() - d.get("t", 0) < TTL else None


def cached_list(key, any_age=False):
    """A game's stored list ({"items", "partial", "t"}), or None when there is none (or it is old)."""
    d = (read_json(LISTS) or {}).get(str(key))
    return d if d and (any_age or time.time() - d.get("t", 0) < TTL) else None


def new_unlocks(before, after):
    """The achievements in after that are unlocked and were not in before (lists of items)."""
    had = {a["id"] for a in before or [] if a.get("done")}
    return [a for a in after or [] if a.get("done") and a["id"] not in had]


"""Humble Bundle: the DRM-free games in your Humble library (bundles, the store, Humble Choice).

Humble has no public API. Since its November 2026 rebuild the library page is a Next.js app
that reads everything through "server actions": POSTs to the page with a Next-Action header
naming the action by a build hash. Cornerplay finds those hashes the way the page does, by
name in the page's own scripts (filterUserLibrary on the library page; getSignedUrlsForEntitlements
on a game's page), keeps them, and looks again when Humble answers 409 (a new build).
Humble signs you in at auth.humblebundle.com (a code by email, no password); its session is
several humblebundle.com cookies, all kept from the sign-in window (the password never is), or
you paste a Cookie header. Kept in ~/.config/cornerplay/humble_auth.json, readable only by you.

A game is listed when its download (a "download_drm_free" entitlement) has files for Linux or
Windows: Steam, Epic and Battle.net keys show up in those stores once redeemed, and Humble's
giveaway info pages have no files.
Games install into <games>/humble/<machine name>: the Linux download when there is one, else
the Windows one through Proton. Downloading and unpacking run in cornerplay.humbledl.
"""
import json
import os
import re
import shutil
import time
from urllib.parse import quote

from ..config import CACHE_DIR, CONFIG_DIR, read_json, settings, write_json, write_private
from ..net import redact, requests
from ..osinfo import python_argv
from ..runner import StoreError, extras, perf_env, user_env, wine_env, wrapper_argv
from .base import Command, Game, Store

SITE = "https://www.humblebundle.com"
API = SITE + "/api/v1"
LIBRARY_URL = SITE + "/home/library"
LOGIN_URL = "https://auth.humblebundle.com/self-service/login/browser?return_to=" + quote(LIBRARY_URL, safe="")
SESSION_URL = SITE + "/api/auth/session-status"  # {"status": "anonymous"} when signed out
COOKIE = "_simpleauth_sess"
AUTH_FILE = CONFIG_DIR / "humble_auth.json"
MANIFEST = ".cornerplay-humble.json"
PLATFORMS = ("linux", "windows")
ACTIONS_FILE = CACHE_DIR / "humble_actions.json"  # server action name -> its id in Humble's current build
FILES_FILE = CACHE_DIR / "humble_files.json"      # entitlement -> {"machine", "platforms", "t"}
FILES_DAYS = 7                                    # a game's platforms are asked again after this
# Cloudflare in front of Humble turns away python-requests' own User-Agent on POSTs.
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
_REF = re.compile(r'createServerReference\)\("([0-9a-f]{20,})",[\w$]+\.callServer,void 0,[\w$]+\.findSourceMapURL,"(\w+)"\)')
_SCRIPT = re.compile(r'src="(/_next/static/[^"]+\.js)"')


def install_root():
    return settings.games_dir / "humble"


def game_dir(machine):
    return install_root() / "".join(c for c in str(machine) if c.isalnum() or c in "_-")


def manifest(machine):
    return read_json(game_dir(machine) / MANIFEST) or {}


def cookies():
    """The saved session cookies: {name: value} (an older sign-in saved only _simpleauth_sess)."""
    auth = read_json(AUTH_FILE) or {}
    jar = auth.get("cookies")
    if isinstance(jar, dict) and jar:
        return {str(k): str(v) for k, v in jar.items()}
    return {COOKIE: auth["cookie"]} if auth.get("cookie") else {}


def cookie():
    return cookies().get(COOKIE, "") or "; ".join(f"{k}={v}" for k, v in cookies().items())


def parse_cookies(text):
    """What was pasted (or handed over by the sign-in window) as {name: value}: a Cookie header
    ("a=1; b=2"), one Set-Cookie line, or just the value of _simpleauth_sess."""
    text = text.strip()
    if "=" not in text.split(";")[0]:
        value = text.strip('"').strip()
        if not value or len(value) > 4000 or any(c.isspace() for c in value):
            raise StoreError("Paste your humblebundle.com cookies (a Cookie header) or the _simpleauth_sess value")
        return {COOKIE: value}
    jar = {}
    for part in text.split(";"):
        name, eq, value = part.strip().partition("=")
        if not eq or not name or name.lower() in ("path", "domain", "expires", "max-age", "samesite"):
            continue
        value = value.strip().strip('"')
        if value and len(value) <= 4000 and not any(c.isspace() for c in name + value):
            jar[name] = value
    if not jar:
        raise StoreError("Paste your humblebundle.com cookies (a Cookie header) or the _simpleauth_sess value")
    return jar


def signed_in(jar):
    """Does Humble know this session? (the endpoint its own pages poll)"""
    try:
        r = requests.get(SESSION_URL, timeout=30, cookies=jar, headers={"Accept": "application/json"})
        status = r.json().get("status") if r.ok else None
    except (requests.RequestException, ValueError, AttributeError):
        raise StoreError("Could not reach Humble Bundle to check the sign-in") from None
    return bool(status) and status != "anonymous"


def _page_url(entitlement_page=""):
    return f"{SITE}/home/library/{entitlement_page}" if entitlement_page else LIBRARY_URL


def _find_actions(page, jar):
    """Every server action the page's scripts name: {name: id}."""
    try:
        html = requests.get(page, cookies=jar, timeout=30, headers={"User-Agent": UA}).text
        found = {}
        for src in dict.fromkeys(_SCRIPT.findall(html)):
            found.update((name, aid) for aid, name in _REF.findall(
                requests.get(SITE + src, timeout=30, headers={"User-Agent": UA}).text))
    except requests.RequestException as e:
        raise StoreError(f"Could not reach Humble Bundle ({type(e).__name__})") from None
    return found


def _action_id(name, page, jar, fresh=False):
    known = read_json(ACTIONS_FILE) or {}
    if not fresh and known.get(name):
        return known[name]
    known.update(_find_actions(page, jar))
    write_json(ACTIONS_FILE, known)
    if not known.get(name):
        raise StoreError("Humble Bundle changed its website again: Cornerplay cannot read your library yet")
    return known[name]


def _rsc_value(text):
    """The action's answer: row 1 of the React Server Components reply ("1:{...}")."""
    for line in text.splitlines():
        if line.startswith("1:"):
            body = line[2:]
            if body.startswith("E"):
                raise StoreError("Humble Bundle could not answer (its server failed); try again later")
            try:
                return json.loads(body)
            except ValueError:
                break
    raise StoreError("Humble Bundle sent something Cornerplay could not read")


def call(name, fields, page="", value=None):
    """Call one of the page's server actions. fields: the encoded arguments as React sends them:
    the parts of a FormData argument first ("_1_<field>"), then "0", the argument list."""
    jar = value if isinstance(value, dict) else {COOKIE: value} if value else cookies()
    if not jar:
        raise StoreError("Not signed in to Humble Bundle")
    url = _page_url(page)
    for fresh in (False, True):
        aid = _action_id(name, url, jar, fresh)
        try:
            r = requests.post(url, cookies=jar, timeout=30, files=[(k, (None, v)) for k, v in fields],
                              headers={"User-Agent": UA, "Accept": "text/x-component", "Next-Action": aid,
                                       "Origin": SITE, "Referer": url})
        except requests.RequestException as e:
            raise StoreError(f"Could not reach Humble Bundle ({type(e).__name__})") from None
        if r.status_code == 409 and not fresh:
            continue  # a new Humble build: its actions have new ids
        if r.status_code in (401, 403):
            raise StoreError("Humble Bundle turned the request away; sign in again in Accounts")
        if not r.ok:
            raise StoreError(redact(f"Humble Bundle: {r.status_code} {r.text[:120]}"))
        data = _rsc_value(r.text)
        if isinstance(data, dict) and data.get("error") in ("not_authenticated", "unauthorized"):
            raise StoreError("Humble Bundle signed you out: sign in again in Accounts")
        return data
    raise StoreError("Humble Bundle changed its website again: Cornerplay cannot read your library yet")


_EMPTY = {"results": [], "pagination": {"page": 1, "totalPages": 1, "totalDocs": 0}, "success": True}


def library(value=None, limit=100):
    """Every item in the Humble library (keys, downloads, Choice games), as the library page lists them."""
    items, n, pages = [], 1, 1
    while n <= pages and n <= 100:
        form = {"requestId": str(n), "query": "", "sort": "mostRecent", "cursor": str(limit * n), "page": str(n),
                "limit": str(limit), "hideRevealed": "false", "hideExpired": "false", "dateExpires": ""}
        data = call("filterUserLibrary", [("_1_" + k, v) for k, v in form.items()]
                    + [("0", json.dumps([_EMPTY, "$K1"]))], value=value)
        if not isinstance(data, dict) or data.get("success") is False:
            raise StoreError(f"Humble Bundle did not list your library ({(data or {}).get('error') or 'no answer'})")
        items += [i for i in data.get("results") or [] if isinstance(i, dict)]
        pages = int((data.get("pagination") or {}).get("totalPages") or 1)
        n += 1
    return items


def downloads_in(items):
    """The DRM-free downloads in the library: [{"entitlement", "page", "title"}], one per download."""
    out, seen = [], set()
    for item in items:
        for d in (item.get("entitlements") or {}).get("downloads") or []:
            if not isinstance(d, dict) or d.get("type") != "download_drm_free" or not d.get("id") or d["id"] in seen:
                continue
            seen.add(d["id"])
            out.append({"entitlement": d["id"], "page": item.get("productEntitlementId") or "",
                        "title": d.get("title") or item.get("title") or ""})
    return out


def files_for(entitlement, page="", value=None):
    """A download's files, with fresh signed links (they expire): (machine name,
    {"linux": [{"name", "url", "size", "md5"}], "windows": [...]}). Humble gives no size or
    checksum here any more (0 and "")."""
    data = call("getSignedUrlsForEntitlements", [("0", json.dumps([[entitlement]]))], page=page, value=value)
    if not isinstance(data, dict) or not data.get("ok"):
        raise StoreError("Humble Bundle would not hand out this game's download links")
    machine, out = "", {}
    for name, keys in ((data.get("data") or {}).get("signedUrls") or {}).items():
        machine = machine or name
        for key, files in (keys or {}).items():
            platform = key.rsplit("_", 1)[-1]  # "astoryaboutmyuncle_linux"
            if platform not in PLATFORMS or not isinstance(files, dict):
                continue
            for rel, url in files.items():
                if isinstance(url, str) and url and not rel.lower().endswith(".torrent"):
                    out.setdefault(platform, []).append({"name": rel, "url": url, "size": 0, "md5": ""})
    return machine, out


def known_files(rows, value=None):
    """Which downloads have Linux or Windows files, kept for FILES_DAYS (one call per game):
    {entitlement: {"machine", "platforms"}}. Info pages with no files have no platforms."""
    cache = read_json(FILES_FILE) or {}
    now, changed = time.time(), False
    for row in rows:
        hit = cache.get(row["entitlement"])
        if hit and now - hit.get("t", 0) < FILES_DAYS * 86400:
            continue
        try:
            machine, files = files_for(row["entitlement"], row["page"], value=value)
        except StoreError as e:
            if "signed you out" in str(e):
                raise
            continue  # try that one again next time
        cache[row["entitlement"]] = {"machine": machine, "platforms": sorted(files), "t": now}
        changed = True
    if changed:
        write_json(FILES_FILE, cache)
    return cache


class Humble(Store):
    id = "humble"
    name = "Humble Bundle"
    color = "#cc2929"
    tile = "#a32020"
    login_kind = "paste"   # the sign-in window when Qt WebEngine is there (humbleWebDone), else paste the cookie

    # --- state -----------------------------------------------------------
    def logged_in(self):
        return bool(cookies())

    def account(self):
        name = (read_json(AUTH_FILE) or {}).get("account", "")
        return "" if name == "Signed in" else name  # older sign-ins saved a placeholder, not a name

    def login_begin(self):
        return {"url": LOGIN_URL,
                "prompt": "Sign in to Humble Bundle in your browser, then copy the Cookie header of a "
                          "request to www.humblebundle.com (Developer tools > Network > the page > Request headers) "
                          "and paste it here. It lets Cornerplay read your library; your password is never needed."}

    def login_finish(self, text):
        jar = parse_cookies(text)
        if not signed_in(jar):
            raise StoreError("Humble Bundle does not know this sign-in: sign in again")
        write_private(AUTH_FILE, json.dumps({"cookies": jar, "account": ""}))

    def logout(self):
        AUTH_FILE.unlink(missing_ok=True)

    # --- library ---------------------------------------------------------
    def fetch(self):
        if not self.logged_in():
            return []
        rows = downloads_in(library())
        files = known_files(rows)
        out, seen = [], set()
        for row in rows:
            got = files.get(row["entitlement"]) or {}
            machine, platforms = got.get("machine") or "", got.get("platforms") or []
            if not machine or not platforms or machine in seen:
                continue  # an info page, or bought twice
            seen.add(machine)
            m = manifest(machine)
            exe = m.get("exe", "")
            path = exe if os.path.isabs(exe) else os.path.join(game_dir(machine), exe)
            game = Game(store=self.id, id=machine, title=row["title"] or machine,
                        installed=bool(exe) and os.path.exists(path),
                        install_path=str(game_dir(machine)) if m else "")
            game.extra.update(gamekey=row["entitlement"], page=row["page"], url=_page_url(row["page"]),
                              linux="linux" in platforms, windows="windows" in platforms,
                              platform=m.get("platform", "linux" if "linux" in platforms else "windows"))
            out.append(game)
        return out

    # --- actions ---------------------------------------------------------
    def install(self, game, platform=""):
        if not (game.extra.get("linux") or game.extra.get("windows")):
            raise StoreError(f"{game.title} has no Linux or Windows download on Humble Bundle")
        want = platform or ("linux" if game.extra.get("linux") and settings.get("gog_native") else "windows"
                            if game.extra.get("windows") else "linux")
        os.makedirs(install_root(), exist_ok=True)
        return Command([*python_argv("cornerplay.humbledl"), game.id, game.extra.get("gamekey", ""),
                        str(game_dir(game.id)), want, game.extra.get("page", "")])

    update = install  # a newer download simply replaces the old files

    def uninstall(self, game):
        target = game_dir(game.id)
        root = install_root().resolve()
        if target.resolve().parent != root or not target.name:
            raise StoreError("Not a Humble Bundle install folder")
        shutil.rmtree(target, ignore_errors=True)
        return None

    def launch(self, game):
        m = manifest(game.id)
        exe = m.get("exe", "")
        exe = exe if os.path.isabs(exe) else os.path.join(game_dir(game.id), exe) if exe else ""
        if not exe or not os.path.exists(exe):
            raise StoreError(f"{game.title} is not installed (or its program was moved); install it again")
        cwd = os.path.dirname(exe)
        if m.get("platform") == "linux":
            env = {k: v for k, v in perf_env(self.id, game.id).items() if k == "MANGOHUD_CONFIG"}
            env.update(user_env())
            return Command([*extras(), exe], env=env, cwd=cwd)
        env = wine_env(self.id, game.id)
        return Command([*wrapper_argv(), exe], env=env, cwd=cwd)

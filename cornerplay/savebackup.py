"""Save backups: zip a game's saves before it starts, keep the last few, put one back on demand.

Where a game keeps its saves comes from Ludusavi's open manifest (github.com/mtkennerly/
ludusavi-manifest), downloaded once a week and boiled down to a small index. Paths like
<winAppData> point into the game's Proton prefix for Windows games (Cornerplay's own prefixes,
or Steam's compatdata), and into your home for Linux versions.

Backups: ~/.local/share/cornerplay/backups/<game>/<date>.zip, each with a list of where every
file came from. Restoring first backs up what is there now, so a restore can be undone too.
"""
import glob
import hashlib
import json
import os
import re
import time
import zipfile
from pathlib import Path

from .config import CACHE_DIR, DATA_DIR, HOME, read_json, settings, write_json
from .net import requests
from .osinfo import python_argv
from .runner import StoreError
from .search import compact

MANIFEST_URL = "https://raw.githubusercontent.com/mtkennerly/ludusavi-manifest/master/data/manifest.yaml"
INDEX = CACHE_DIR / "save_index.json"
BACKUPS = DATA_DIR / "backups"
INDEX_TTL = 7 * 86400
INDEX_VERSION = 2  # 2: titles in any script keep their letters (all non-Latin ones were "" before)


def _norm(title):
    return compact(title.replace("&", "and"))


# --- the manifest, boiled down -----------------------------------------------------------
_index = None


def build_index():
    """Download the manifest and keep only what Cornerplay needs: per game its save paths
    (with the OS each is for) and its Steam id. Needs PyYAML. Returns an error or ""."""
    try:
        import yaml
    except ImportError:
        return "Save backups need PyYAML (python-yaml)"
    try:
        r = requests.get(MANIFEST_URL, timeout=120)
        r.raise_for_status()
    except requests.RequestException as e:
        return f"Could not download the save locations: {e}"
    loader = getattr(yaml, "CSafeLoader", yaml.SafeLoader)
    data = yaml.load(r.content, Loader=loader) or {}
    games, steam = {}, {}
    for name, entry in data.items():
        if not isinstance(entry, dict):
            continue
        files = []
        for path, info in (entry.get("files") or {}).items():
            info = info or {}
            tags = info.get("tags") or []
            if tags and "save" not in tags and "config" not in tags:
                continue
            oses = sorted({w.get("os") for w in info.get("when") or [] if isinstance(w, dict) and w.get("os")})
            files.append([path, oses])
        if files and _norm(name):
            games[_norm(name)] = {"name": name, "files": files}
            sid = (entry.get("steam") or {}).get("id")
            if sid:
                steam[str(sid)] = _norm(name)
    write_json(INDEX, {"t": time.time(), "v": INDEX_VERSION, "games": games, "steam": steam})
    global _index
    _index = None
    return ""


def build_index_apart():
    """build_index() in a process of its own. Its YAML parser (C, about 13 s for Ludusavi's
    manifest) holds Python's lock all along, so in a thread it froze the window that long, and
    the Legion Go S's session killed Cornerplay as not responding. Returns an error or ""."""
    import subprocess
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    env = dict(os.environ, PYTHONPATH=root + os.pathsep + os.environ.get("PYTHONPATH", ""))
    try:
        p = subprocess.run(python_argv(code="from cornerplay import savebackup; print(savebackup.build_index())"),
                           env=env, cwd=root, capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"Could not read the save locations: {e}"
    global _index
    _index = None  # the child wrote a new one
    if p.returncode != 0:
        return (p.stderr.strip().splitlines() or ["Could not read the save locations"])[-1]
    return p.stdout.strip()


def index():
    global _index
    now = _index  # held here: forget() may come from the window's thread at any moment
    if now is None:
        now = _index = read_json(INDEX) or {}
    return now


def forget():
    """Let the index go (some 25 MB as Python objects); it is read again when a game needs it."""
    global _index
    _index = None


def _stamp():
    """The index's date and version. build_index() writes them first, so the start of the file
    says it: the whole of it (5 MB) was read on the window's own thread for these two numbers."""
    if _index is None:
        try:
            with open(INDEX, encoding="utf-8") as f:
                head = re.match(r'\s*\{\s*"t":\s*([\d.]+),\s*"v":\s*(\d+)\s*,', f.read(200))
        except (OSError, ValueError):
            return 0, None  # none yet
        if head:
            return float(head[1]), int(head[2])
    return index().get("t") or 0, index().get("v")


def index_is_old():
    t, v = _stamp()
    return v != INDEX_VERSION or time.time() - t > INDEX_TTL


def entry_for(game, appid=None):
    idx = index()
    if appid and str(appid) in (idx.get("steam") or {}):
        return idx["games"].get(idx["steam"][str(appid)])
    if idx.get("v") != INDEX_VERSION:  # an old index keyed every non-Latin title as "": wrong saves
        return None
    return (idx.get("games") or {}).get(_norm(game.title)) if _norm(game.title) else None


# --- where the paths point -----------------------------------------------------------------
def _steam_prefix(appid):
    from .stores.steam import Steam
    s = Steam()
    for lib in s.library_dirs():
        p = os.path.join(lib, "steamapps", "compatdata", str(appid), "pfx")
        if os.path.isdir(p):
            return p
    return ""


def prefix_for(game, appid=None):
    """The Windows world a game runs in: its Proton prefix (drive_c lives inside)."""
    if game.store == "steam":
        return _steam_prefix(game.id)
    if game.store == "battlenet":  # every Battle.net game runs in the Battle.net app's prefix
        from .runner import prefix_path
        return prefix_path("battlenet", "launcher")
    from .runner import prefix_path
    return prefix_path(game.store, game.id)


def _documents():
    """Windows: the Documents folder, wherever it is (OneDrive often moves it)."""
    try:
        import ctypes
        from ctypes import wintypes
        buf = ctypes.create_unicode_buffer(wintypes.MAX_PATH)
        if ctypes.windll.shell32.SHGetFolderPathW(None, 5, None, 0, buf) == 0:  # CSIDL_PERSONAL
            return buf.value
    except (AttributeError, OSError):
        pass
    return os.path.join(str(HOME), "Documents")


def paths_for(game, appid=None):
    """Existing save files and folders for a game: [path]."""
    e = entry_for(game, appid)
    if not e:
        return []
    native = game.extra.get("platform") == "linux" or (game.store == "custom" and game.extra.get("kind") == "linux")
    out = []
    if native:
        home = str(HOME)
        xdg_data = os.environ.get("XDG_DATA_HOME", os.path.join(home, ".local/share"))
        xdg_config = os.environ.get("XDG_CONFIG_HOME", os.path.join(home, ".config"))
        subs = {"<home>": home, "<xdgData>": xdg_data, "<xdgConfig>": xdg_config,
                "<base>": game.install_path or "", "<root>": os.path.dirname(game.install_path or ""),
                "<game>": os.path.basename(game.install_path or ""), "<osUserName>": os.environ.get("USER", "")}
        wanted = ("linux",)
    elif os.name == "nt":  # Windows: the real folders
        user = str(HOME)
        env = os.environ.get
        subs = {"<home>": user, "<winAppData>": env("APPDATA") or os.path.join(user, "AppData", "Roaming"),
                "<winLocalAppData>": env("LOCALAPPDATA") or os.path.join(user, "AppData", "Local"),
                "<winLocalAppDataLow>": os.path.join(user, "AppData", "LocalLow"),
                "<winDocuments>": _documents(),
                "<winPublic>": env("PUBLIC") or "", "<winProgramData>": env("ProgramData") or "",
                "<winDir>": env("WINDIR") or "",
                "<base>": game.install_path or "", "<root>": os.path.dirname(game.install_path or ""),
                "<game>": os.path.basename(game.install_path or ""), "<osUserName>": env("USERNAME") or ""}
        wanted = ("windows",)
    else:
        pfx = prefix_for(game, appid)
        if not pfx or not os.path.isdir(pfx):
            return []
        user = os.path.join(pfx, "drive_c", "users", "steamuser")
        subs = {"<home>": user, "<winAppData>": os.path.join(user, "AppData/Roaming"),
                "<winLocalAppData>": os.path.join(user, "AppData/Local"),
                "<winLocalAppDataLow>": os.path.join(user, "AppData/LocalLow"),
                "<winDocuments>": os.path.join(user, "Documents"),
                "<winPublic>": os.path.join(pfx, "drive_c", "users", "Public"),
                "<winProgramData>": os.path.join(pfx, "drive_c", "ProgramData"),
                "<winDir>": os.path.join(pfx, "drive_c", "windows"),
                "<base>": game.install_path or "", "<root>": os.path.dirname(game.install_path or ""),
                "<game>": os.path.basename(game.install_path or ""), "<osUserName>": "steamuser"}
        wanted = ("windows",)
    for path, oses in e["files"]:
        if oses and not any(o in wanted for o in oses):
            continue
        if "<storeUserId>" in path or "<storeGameId>" in path:
            path = path.replace("<storeUserId>", "*").replace("<storeGameId>", "*")
        if any(k in path and not v for k, v in subs.items()):
            continue
        for k, v in subs.items():
            path = path.replace(k, v)
        if "<" in path:
            continue  # a placeholder we do not know
        for hit in glob.glob(path, recursive=True):
            out.append(hit)
    return sorted(set(out))


def _files(paths):
    """Every file under the given files and folders."""
    for p in paths:
        if os.path.isfile(p):
            yield p
        elif os.path.isdir(p):
            for root, _d, fs in os.walk(p):
                for f in fs:
                    yield os.path.join(root, f)


def _folder(game):
    return BACKUPS / re.sub(r"[^A-Za-z0-9_.-]", "_", game.key)


# --- back up and restore ---------------------------------------------------------------------
def backup(game, appid=None, reason="before playing"):
    """Zip the game's saves. Returns the backup's name, "" when there is nothing (or nothing
    changed since the last one)."""
    files = list(_files(paths_for(game, appid)))
    if not files:
        return ""
    stamp = hashlib.sha1("".join(f"{f}{os.path.getsize(f)}{os.path.getmtime(f)}" for f in sorted(files)).encode()).hexdigest()
    folder = _folder(game)
    folder.mkdir(parents=True, exist_ok=True)
    last = read_json(folder / "last.json") or {}
    if last.get("stamp") == stamp and reason in ("before playing", "after playing"):
        return ""
    name = time.strftime("%Y-%m-%d_%H-%M-%S") + ".zip"
    with zipfile.ZipFile(folder / name, "w", zipfile.ZIP_DEFLATED) as z:
        where = {}
        for i, f in enumerate(files):
            arc = f"files/{i}/{os.path.basename(f)}"
            z.write(f, arc)
            where[arc] = f
        newest = max((os.path.getmtime(f) for f in files), default=0)
        z.writestr("cornerplay-saves.json", json.dumps({"game": game.title, "key": game.key, "made": time.time(),
                                                        "reason": reason, "files": where, "newest": newest,
                                                        "portable": {a: portable(f, game, appid) for a, f in where.items()},
                                                        # beside "portable", which older Cornerplays read
                                                        "base": {a: b for a, f in where.items() if (b := in_game(f, game, appid))}}))
    write_json(folder / "last.json", {"stamp": stamp, "name": name})
    prune(folder)
    return name


def _pins(folder):
    p = read_json(folder / "pins.json") or []
    return set(x for x in p if isinstance(x, str)) if isinstance(p, list) else set()


def pin(game, name, on=True):
    """Keep a backup for good (pruning leaves it), or let it go again."""
    folder = _folder(game)
    pins = _pins(folder)
    pins = (pins | {name}) if on else (pins - {name})
    write_json(folder / "pins.json", sorted(n for n in pins if (folder / n).is_file()))


def keepers(made, keep, now=None):
    """Which backups history keeps, like Time Machine: the newest `keep`, then the newest of
    each day for a week and of each week for eight weeks. made: {name: time}. Returns names."""
    now = now or time.time()
    order = sorted(made, key=lambda n: made[n], reverse=True)
    out = set(order[:keep])
    days, weeks = set(), set()
    for n in order:
        age = now - made[n]
        if age < 7 * 86400:
            day = int((now - made[n]) // 86400)
            if day not in days:
                days.add(day)
                out.add(n)
        elif age < 63 * 86400:
            week = int(age // (7 * 86400))
            if week not in weeks:
                weeks.add(week)
                out.add(n)
    return out


def _made(z):
    """A backup's time: from its name (2026-12-07_21-50-03...), else the file's."""
    try:
        return time.mktime(time.strptime(z.name[:19], "%Y-%m-%d_%H-%M-%S"))
    except ValueError:
        return z.stat().st_mtime


def prune(folder):
    keep = max(1, int(settings.get("backup_keep") or 5))
    zips = {z.name: _made(z) for z in folder.glob("*.zip")}
    stay = keepers(zips, keep) | _pins(folder)
    for n in zips:
        if n not in stay:
            (folder / n).unlink()


def backups(game):
    """[{name, made, reason, files, size, pinned}] newest first."""
    out = []
    pins = _pins(_folder(game))
    for z in sorted(_folder(game).glob("*.zip"), reverse=True):
        try:
            with zipfile.ZipFile(z) as f:
                meta = json.loads(f.read("cornerplay-saves.json"))
        except (OSError, KeyError, ValueError, zipfile.BadZipFile):
            continue
        out.append({"name": z.name, "made": meta.get("made", 0), "reason": meta.get("reason", ""),
                    "files": len(meta.get("files") or {}), "size": z.stat().st_size, "pinned": z.name in pins})
    return out


def elsewhere(game):
    """The latest save of every other PC in the sync folder: [{machine, name, newest, path}], newest first."""
    from .personal import machine
    folder = _shared(game)
    if not folder or not folder.is_dir():
        return []
    out = []
    for info in folder.glob("*.json"):
        d = read_json(info) or {}
        m = d.get("machine") if isinstance(d, dict) else None
        if not isinstance(m, str) or m == machine() or not re.fullmatch(r"[A-Za-z0-9_-]+", m) or not (folder / f"{m}.zip").is_file():
            continue
        newest = d.get("newest") if isinstance(d.get("newest"), (int, float)) else 0
        out.append({"machine": m, "name": str(d.get("name") or m)[:40], "newest": newest, "path": str(folder / f"{m}.zip")})
    return sorted(out, key=lambda x: -x["newest"])


# --- paths that work on another PC ------------------------------------------------------------
def _inside(path, root):
    """path's part under root with / between folders ("" when it is not under root). Windows
    paths use \\ and ignore case; a portable path always uses /."""
    if not root:
        return ""
    p, r = os.path.normpath(path), os.path.normpath(root)
    if not os.path.normcase(p).startswith(os.path.normcase(r) + os.sep):
        return ""
    return p[len(r) + 1:].replace(os.sep, "/")


def portable(path, game, appid=None):
    """A save path as it would read on any PC: the game's Proton prefix as <prefix>, the home
    folder as ~ (another PC has another user name and another games folder), always with /."""
    pfx = prefix_for(game, appid)
    rel = _inside(path, pfx)
    if rel:
        return "<prefix>/" + rel
    rel = _inside(path, str(HOME))
    if rel:
        return "~/" + rel
    return path


def in_game(path, game, appid=None):
    """A save path's part inside the game's own folder ("" when it is kept elsewhere): that folder
    is somewhere else on another PC, and after the game is moved."""
    return "" if _inside(path, prefix_for(game, appid)) else _inside(path, game.install_path or "")


def _here(base, rest):
    """base plus a portable path's rest ("/a/b"), with this system's separators."""
    parts = [x for x in rest.split("/") if x]
    return os.path.join(base, *parts) if parts else base


def local_path(port, game, appid=None):
    """Where a portable save path lives on this PC."""
    if port.startswith("<prefix>"):
        pfx = prefix_for(game, appid)
        return _here(pfx.rstrip("/"), port[len("<prefix>"):]) if pfx else ""
    if port.startswith("~"):
        return _here(str(HOME), port[1:])
    return port


def restore(game, name, appid=None, foreign=False):
    """Put a backup's files back where they came from (after backing up what is there now).
    foreign: another PC made it, so a file with no known place on this PC stops it before anything
    is written, instead of landing in that PC's folder."""
    if not name or "/" in name or name.startswith(".") or not name.endswith(".zip"):
        raise ValueError("Not a save backup")
    path = _folder(game) / name
    with zipfile.ZipFile(path) as z:
        meta = json.loads(z.read("cornerplay-saves.json"))
        contents = {arc: z.read(arc) for arc in meta.get("files") or {}}
    ports, bases = meta.get("portable") or {}, meta.get("base") or {}
    targets = {}
    for arc, target in (meta.get("files") or {}).items():
        here = ""
        if arc in bases:  # in the game's own folder, wherever that is on this PC
            if ".." in bases[arc].split("/"):
                raise ValueError("Not a save backup")
            here = _here(game.install_path, bases[arc]) if game.install_path else ""
        elif arc in ports:  # made on another PC (or before a move): this PC's own path
            here = local_path(ports[arc], game, appid)
        if not here and foreign:
            raise StoreError("This PC has no place for that save yet: install the game and start it once")
        targets[arc] = here or target
    backup(game, appid, reason="before restoring " + name.removesuffix(".zip"))
    for arc, target in targets.items():
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "wb") as f:
            f.write(contents[arc])
    return len(contents)


def folder_of(game):
    return str(_folder(game))


# --- saves shared between PCs (through the sync folder, personal.sync_root()) -------------------
def _shared(game):
    from .personal import sync_root
    root = sync_root()
    return (root / "saves" / re.sub(r"[^A-Za-z0-9_.-]", "_", game.key)) if root else None


def share(game, appid=None):
    """After playing: back up the saves and put this PC's latest copy in the sync folder.
    Returns True when a copy was shared."""
    import shutil
    import socket
    from .personal import machine
    folder = _shared(game)
    if not folder:
        return False
    backup(game, appid, reason="after playing")
    zips = sorted(_folder(game).glob("*.zip"))
    if not zips:
        return False
    try:
        with zipfile.ZipFile(zips[-1]) as z:
            meta = json.loads(z.read("cornerplay-saves.json"))
    except (OSError, KeyError, ValueError, zipfile.BadZipFile):
        return False
    folder.mkdir(parents=True, exist_ok=True)
    me = machine()
    shutil.copy2(zips[-1], folder / f"{me}.zip")
    write_json(folder / f"{me}.json", {"machine": me, "name": socket.gethostname(), "newest": meta.get("newest", 0),
                                       "made": meta.get("made", 0)})
    return True


def newer_elsewhere(game, appid=None, slack=60):
    """A save from another PC that is newer than this PC's own saves: {"machine", "name",
    "newest", "path"}, or None."""
    from .personal import machine
    folder = _shared(game)
    if not folder or not folder.is_dir():
        return None
    mine = max((os.path.getmtime(f) for f in _files(paths_for(game, appid))), default=0)
    best = None
    for info in folder.glob("*.json"):
        d = read_json(info) or {}
        if not isinstance(d, dict) or d.get("machine") == machine() or not (folder / f"{d.get('machine')}.zip").is_file():
            continue
        newest = d.get("newest") or 0
        if isinstance(newest, (int, float)) and newest > mine + slack and (not best or newest > best["newest"]):
            best = {"machine": d.get("machine"), "name": str(d.get("name") or d.get("machine"))[:40],
                    "newest": newest, "path": str(folder / f"{d.get('machine')}.zip")}
    return best


def take(game, path, appid=None):
    """Use another PC's save: copy it into this PC's backups and restore it (what is here now
    is backed up first)."""
    import shutil
    src = Path(path)
    folder = _folder(game)
    folder.mkdir(parents=True, exist_ok=True)
    name = time.strftime("%Y-%m-%d_%H-%M-%S") + "-from-" + re.sub(r"[^A-Za-z0-9_-]", "", src.stem)[:30] + ".zip"
    shutil.copy2(src, folder / name)
    try:
        return restore(game, name, appid, foreign=True)
    except (StoreError, ValueError):
        (folder / name).unlink(missing_ok=True)
        raise

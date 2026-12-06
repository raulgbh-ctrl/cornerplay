"""Qt side of Cornerplay: the library model, background jobs and the object QML talks to."""
import json
import os
import re
import shutil
import socket
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PySide6.QtCore import (QAbstractListModel, QDate, QLocale, QByteArray, QFileSystemWatcher, QModelIndex, QCoreApplication, QObject,
                            QProcess, QProcessEnvironment, QSortFilterProxyModel, Qt, QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication
from PySide6.QtQml import QJSValue

import shlex

import sys

from . import dlcfinder, family, steamweb
from . import installinfo, storesearch, humbleshop, pkgs, patchnotes, mods, workshop, cleanup, steambundles, syscontrol, achievements, backup, perf, search, couch, host, hostimport, statsdata, steamrun, wishlist, health, savebackup, importer, personal, problems, storage, updates, covers, details, epicfree, shelves, gamecolour, playtime, protondb, steamcompat, proton, runner, saves, session, steamgames, steamshortcut, theme as themes
from . import __version__
from .config import CACHE_DIR, CONFIG_DIR as CONFIG_DIR_STREAM, DATA_DIR as DATA_DIR_STREAM, DEFAULTS, LANGUAGES, LOG_DIR, game_options, read_json, settings, write_json
from .net import redact
from .runner import StoreError
from .osinfo import python_argv
from .stores.base import Command, Game, PartialResult, drop_side_builds, run as store_run
from .stores import battlenet
from .stores.battlenet import LAUNCHER_COVER
from .stores import custom as custom_games
from .stores import all_stores

LIBRARY_CACHE = CACHE_DIR / "library.json"
PALETTE = themes.RYOKU_PALETTE
PROGRESS = re.compile(r"Progress:\s*([\d.]+)")
# Download speed and time left, as legendary / gogdl / nile print them ("+ Download - 25.3 MiB/s",
# "ETA: 00:04:10"); when a tool prints neither, the time left is worked out from the progress.
SPEED = re.compile(r"([\d.]+)\s*(B|KiB|MiB|GiB|kB|KB|MB|GB)/s", re.I)
ETA = re.compile(r"ETA:\s*(\d+):(\d\d):(\d\d)")
_UNITS = {"b": 1, "kib": 1024, "mib": 1024 ** 2, "gib": 1024 ** 3, "kb": 1000, "mb": 1000 ** 2, "gb": 1000 ** 3}


def web_types():
    """Load PySide's Qt WebEngine Quick types before a sign-in window's profile is handed to Python.
    Without them PySide passes the profile as a plain QObject (no cookieStore()), and keeps that
    wrapper for good. Start-up skips this on purpose (it loads Chromium); by the time a sign-in
    window opens, QML loads the engine anyway."""
    try:
        import PySide6.QtWebEngineQuick  # noqa: F401
    except ImportError:
        pass


def job_detail(job):
    """'12.3 MB/s · 4 min left' (either part only when known), or ''."""
    if not job or job.get("kind") in ("queued", "paused"):
        return ""
    parts = []
    speed = job.get("speed") or 0
    if speed > 0:
        parts.append(f"{speed / 1e6:.1f} MB/s" if speed >= 1e6 else f"{speed / 1e3:.0f} kB/s")
    eta = job.get("eta")
    if eta is not None and job.get("etaAt"):
        left = max(0, eta - (time.monotonic() - job["etaAt"]))
        parts.append(_t("under a minute left") if left < 60 else
                     _t("%1 min left").replace("%1", str(round(left / 60))) if left < 3600 else
                     _t("%1 h %2 min left").replace("%1", str(int(left // 3600))).replace("%2", str(round(left % 3600 / 60))))
    return "  \u00B7  ".join(parts)


def _left_behind(lines):
    """The folder an uninstall could not delete, from the store tool's output (legendary:
    'Deleting "<dir>" failed, please remove manually.'), or ''. The game's own saves and
    settings in it keep the folder from going; the uninstall itself still succeeded."""
    for line in reversed(lines):
        m = re.search(r'Deleting "([^"]+)" failed', line)
        if m and os.path.isdir(m.group(1)):
            return m.group(1)
    return ""

ROLES = ["key", "store", "storeName", "storeColor", "title", "cover", "coverFallback",
         "installed", "job", "progress", "external", "installPath", "copies",
         "update", "playtime", "lastPlayed", "covers", "heroes", "logos", "protondb", "favourite",
         "status", "rating", "sizeBytes", "achieved", "isNew", "dlcToBuy", "dlcNew"]
GROUP_ROLES = ("copies", "playtime", "lastPlayed", "favourite", "status", "rating", "isNew", "dlcToBuy", "dlcNew")
SORTS = ("name", "recent", "playtime", "rating", "size")
RECENT_ROW = 8  # games in the "Continue playing" row  # worked out over every store's copy of a game


def _t(text):
    """Interface text from Python, in the interface language (cornerplay/i18n)."""
    return QCoreApplication.translate("app", text)


def _translatable_names():
    """Never called: lists names that reach _t() through variables, so lupdate finds them."""
    return (QCoreApplication.translate("app", "Too many wrong PINs: try again in %1 s"),
            QCoreApplication.translate("app", "Installing Nexus Launcher for Xbox and Game Pass (about 130 MB); it opens when ready: sign in there, then press Refresh"),
            QCoreApplication.translate("app", 'As it is'),
            QCoreApplication.translate("app", 'Automatic (the fast one for games)'),
            QCoreApplication.translate("app", 'Bottles is not installed'),
            QCoreApplication.translate("app", 'Compression finished'),
            QCoreApplication.translate("app", 'Cornerplay cannot write on that drive, so it cannot test it'),
            QCoreApplication.translate("app", 'Could not share games with your other PCs:'),
            QCoreApplication.translate("app", 'Imported %1 games from Bottles'),
            QCoreApplication.translate("app", 'Paused while you are away:'),
            QCoreApplication.translate("app", 'Play together'),
            QCoreApplication.translate("app", 'Putting back the earlier version (asks for your password)…'),
            QCoreApplication.translate("app", 'Read aloud is on'),
            QCoreApplication.translate("app", 'Saved the list '),
            QCoreApplication.translate("app", 'Screenshot saved'),
            QCoreApplication.translate("app", "Testing the drive's speed (about half a minute on a slow card)…"),
            QCoreApplication.translate("app", "The earlier version is no longer in pacman's cache"),
            QCoreApplication.translate("app", "Added by you"),
            QCoreApplication.translate("app", "The Battle.net app, so you can install Blizzard games"),
            QCoreApplication.translate("app", "Lent to you by %1 through Steam Family"),
            QCoreApplication.translate("app", "your family"),
            QCoreApplication.translate("app", "Installed on this PC; your %1 account did not list it"),
            QCoreApplication.translate("app", "Claimed free on Epic"),
            QCoreApplication.translate("app", "In your %1 account"),
            QCoreApplication.translate("app", "arrived %1"),
            QCoreApplication.translate("app", "Ready to play"),
            QCoreApplication.translate("app", "Not played yet"),
            QCoreApplication.translate("app", "Playing"),
            QCoreApplication.translate("app", "Put away"),
            QCoreApplication.translate("app", "Out now"),
            QCoreApplication.translate("app", "Out today"),
            QCoreApplication.translate("app", "Tomorrow"),
            QCoreApplication.translate("app", "%1 days"),
            QCoreApplication.translate("app", "Coming soon"),
            QCoreApplication.translate("app", "Later"),
            QCoreApplication.translate("app", "Your package manager keeps Cornerplay up to date"),
            QCoreApplication.translate("app", "You have the newest Cornerplay"),
            QCoreApplication.translate("app", "under a minute left"),
            QCoreApplication.translate("app", "%1 min left"),
            QCoreApplication.translate("app", "%1 h %2 min left"),
            QCoreApplication.translate("app", "Launch options copied: paste them in Steam > Properties > Launch options"),
            QCoreApplication.translate("app", "Settings used in this game's Options"),
            QCoreApplication.translate("app", "This game already has these settings"),
            QCoreApplication.translate("app", "A command before the game did not work:"),
            QCoreApplication.translate("app", "Windows games can start now"),
            QCoreApplication.translate("app", "Program changed"),
            QCoreApplication.translate("app", "Not allowed. In a terminal: "),
            QCoreApplication.translate("app", "Games"),
            QCoreApplication.translate("app", "added to Favourites"),
            QCoreApplication.translate("app", "removed from Favourites"),
            QCoreApplication.translate("app", "marked"),
            QCoreApplication.translate("app", "hidden"),
            QCoreApplication.translate("app", "back in the library"),
            QCoreApplication.translate("app", "queued to install"),
            QCoreApplication.translate("app", "queued to update"),
            QCoreApplication.translate("app", "Graphics driver updated: getting games' shaders ready in the background"),
            QCoreApplication.translate("app", "Shaders are ready again for games:"),
            QCoreApplication.translate("app", "Could not reach GitHub to check for a new Cornerplay"),
            QCoreApplication.translate("app", "Checking for a new Cornerplay…"),
            QCoreApplication.translate("app", "The Cornerplay folder has changes of its own: update it with git yourself"),
            QCoreApplication.translate("app", "Cornerplay does not know your Steam account yet: open Steam once"),
            QCoreApplication.translate("app", "No friends to show (is your friends list public?)"),
            QCoreApplication.translate("app", "Add a Steam Web API key in Settings > Library to see your friends"),
            QCoreApplication.translate("app", "Steam did not accept the Web API key, or your friends list is private"),
            QCoreApplication.translate("app", "Want to play"),
            QCoreApplication.translate("app", "Finished"),
            QCoreApplication.translate("app", "Dropped"),
            QCoreApplication.translate("app", "Continue playing"),
            QCoreApplication.translate("app", "News from your games"),
            QCoreApplication.translate("app", "Because you played %1"),
            QCoreApplication.translate("app", "%1 is %2% off (%3): the price you were waiting for"),
            QCoreApplication.translate("app", "Price watch"),
            QCoreApplication.translate("app", "never played"),
            QCoreApplication.translate("app", "Battery at %1%: plug in for a long session"),
            QCoreApplication.translate("app", "Downloads pause while you play"),
            QCoreApplication.translate("app", "A download is running: the game may stutter"),
            QCoreApplication.translate("app", "No controller connected: this game is made for one"),
            QCoreApplication.translate("app", "Your home drive is almost full: the game may not save"),
            QCoreApplication.translate("app", "%1 battery is low"),
            QCoreApplication.translate("app", "Controller"),
            QCoreApplication.translate("app", "%1 battery is low (%2%)"),
            QCoreApplication.translate("app", "Controller battery"),
            QCoreApplication.translate("app", "The PC sleeps in %1 min"),
            QCoreApplication.translate("app", "Sleep timer: closing games, then the PC sleeps"),
            QCoreApplication.translate("app", "Sleep timer: the PC sleeps in a minute. Save your game."),
            QCoreApplication.translate("app", "Sleep timer"),
            QCoreApplication.translate("app", "Finish games"),
            QCoreApplication.translate("app", "Start games you never played"),
            QCoreApplication.translate("app", "Play hours"),
            QCoreApplication.translate("app", "Challenge done: %1 (%2 of %3) this month"),
            QCoreApplication.translate("app", "Challenge done"),
            QCoreApplication.translate("app", "Power limit not set: "),
            QCoreApplication.translate("app", "Clips need gpu-screen-recorder"),
            QCoreApplication.translate("app", "Clip saved: the last %1 seconds"),
            QCoreApplication.translate("app", "Clip saved"),
            QCoreApplication.translate("app", "Clips are off: Settings > Games > Clips"),
            QCoreApplication.translate("app", "No game is recording right now"),
            QCoreApplication.translate("app", "No such game"),
            QCoreApplication.translate("app", "Making your year's video…"),
            QCoreApplication.translate("app", "Your year's video is ready: "),
            QCoreApplication.translate("app", "Could not make the video: "),
            QCoreApplication.translate("app", "Lights did not answer: "),
            QCoreApplication.translate("app", "No Hue bridge there: "),
            QCoreApplication.translate("app", "Press the round button on the Hue bridge, then Pair again"),
            QCoreApplication.translate("app", "Paired with the Hue bridge"),
            QCoreApplication.translate("app", "Imported %1 games from Lutris"),
            QCoreApplication.translate("app", "Lutris is not installed"),
            QCoreApplication.translate("app", "That PIN is not right"),
            QCoreApplication.translate("app", "A PIN is 4 or more digits"),
            QCoreApplication.translate("app", "PIN saved"),
            QCoreApplication.translate("app", "PIN removed"),
            QCoreApplication.translate("app", "It is past bedtime: games are done for today"),
            QCoreApplication.translate("app", "Today's play time is used up"),
            QCoreApplication.translate("app", "Play time is over for today"),
            QCoreApplication.translate("app", "Family limits"),
            QCoreApplication.translate("app", "%1 minutes of play left: time to save"),
            QCoreApplication.translate("app", "This game is not in the games allowed for %1"),
            QCoreApplication.translate("app", "Favourites"),
            QCoreApplication.translate("app", "Recently added"),
            QCoreApplication.translate("app", "Library"),
            QCoreApplication.translate("app", "You're in the middle of it"),
            QCoreApplication.translate("app", "It's on your Want to play list"),
            QCoreApplication.translate("app", "You haven't started it yet"),
            QCoreApplication.translate("app", "played so far"),
            QCoreApplication.translate("app", "You left it "),
            QCoreApplication.translate("app", "months ago"),
            QCoreApplication.translate("app", "a month ago"),
            QCoreApplication.translate("app", "at"),
            QCoreApplication.translate("app", "pick it back up?"),
            QCoreApplication.translate("app", "you often play it at this time"),
            QCoreApplication.translate("app", "plays on one screen together"),
            QCoreApplication.translate("app", "usually about "),
            QCoreApplication.translate("app", "a session"))


def _short_date(stamp, with_year=False):
    """ "21 Oct" ("21 oct.") in the interface language, whatever the system's."""
    t = time.localtime(stamp)
    return f"{t.tm_mday} {statsdata.month(t.tm_mon - 1, True)}" + (f" {t.tm_year}" if with_year else "")


def ui_language():
    """The interface language as Cornerplay shows it: Settings > Appearance, else the system's,
    and English when there is no translation for that ("en", "ro")."""
    from PySide6.QtCore import QLocale
    lang = ((settings.get("language") or "").strip() or QLocale.system().name()).split("_")[0]
    return lang if lang in statsdata._NAMES else "en"


STEAM_ART = re.compile(r"/steam/apps/(\d+)/")


def _unique(urls):
    out = []
    for u in urls:
        if u and u not in out:
            out.append(u)
    return out


def _covers(g):
    """Portrait cover sources, best first; the UI moves to the next when one fails to load."""
    return _unique([_cover(g), *(g.extra.get("covers") or []), g.cover_fallback])


def _put_away(group) -> bool:
    """Put away to save space (Storage > Free up space): uninstalled, its saves kept, one press
    from coming back."""
    return not any(g.installed for g in group) and any(game_options.get(g.key).get("put_away") for g in group)


# Plugins (plugins.py): the loaded host, for the proxies' plugin rows.
_PLUGINS = {"host": {}, "game": lambda group: {}}

# Family limits: the games the current person may see (family.py), "" = every game.
_FAMILY = {"only": ""}

# Demo mode (set by the App): the library's DLC counts stay out of it (they are real data).
_DEMO = {"on": False}

# The "Because you played" row's test, set by App._because() (the proxies have no App to ask).
_BECAUSE = {"test": lambda group: False}


def _has_news(group, days=7):
    """News or patch notes in the last week (from the cache only: App.refreshNews fills it)."""
    return any(patchnotes.recent(_appid(g), days) for g in group)


def _appid(g):
    """The game's Steam app id, if known ("" if not)."""
    appid = g.id if g.store == "steam" else str(g.extra.get("steam_appid") or "")
    if not appid:  # covers that came from Steam's store carry the id in their URL
        m = STEAM_ART.search(_cover(g) or "")
        appid = m.group(1) if m else ""
    return appid if appid.isdigit() else ""


def _heroes(g):
    """Wide banner sources, best first (see covers.add_backup_art)."""
    heroes = list(g.extra.get("heroes") or g.extra.get("store_heroes") or [])
    if _appid(g):
        heroes.append(f"https://cdn.cloudflare.steamstatic.com/steam/apps/{_appid(g)}/library_hero.jpg")
    return _unique(heroes + [g.cover_fallback])


def _logos(g):
    """Transparent game logo sources, best first; the UI shows the title when none loads."""
    logos = list(g.extra.get("logos") or g.extra.get("store_logos") or [])
    if _appid(g):
        logos.append(f"https://cdn.cloudflare.steamstatic.com/steam/apps/{_appid(g)}/logo.png")
    return _unique(logos)


def _cover(g):
    custom = game_options.get(g.key).get("cover", "")
    if custom.startswith("/"):
        return "file://" + custom
    return custom or g.extra.get("current_cover") or g.cover


def _job(m, g):
    return m.jobs.get(g.key) or {}


_FIELDS = {
    "isNew": lambda m, g: m.group_value([g], "isNew"),
    "dlcToBuy": lambda m, g: 0 if _DEMO["on"] else dlcfinder.counts([g.key])[0],
    "dlcNew": lambda m, g: 0 if _DEMO["on"] else dlcfinder.counts([g.key])[1],
    "key": lambda m, g: g.key,
    "store": lambda m, g: g.store,
    "storeName": lambda m, g: m.stores[g.store].name,
    "storeColor": lambda m, g: m.stores[g.store].color,
    "title": lambda m, g: g.title,
    "cover": lambda m, g: _cover(g),
    "coverFallback": lambda m, g: g.cover_fallback,
    "favourite": lambda m, g: shelves.FAV in shelves.ids_of(g.key),
    "status": lambda m, g: shelves.meta([g], "status"),
    "rating": lambda m, g: int(shelves.meta([g], "rating") or 0),
    "sizeBytes": lambda m, g: float(g.extra.get("size", 0) or 0) if g.installed else 0.0,
    "installed": lambda m, g: g.installed,
    "job": lambda m, g: _job(m, g).get("kind", ""),
    "progress": lambda m, g: _job(m, g).get("progress", 0.0),
    "external": lambda m, g: m.stores[g.store].external_installs,
    "installPath": lambda m, g: g.install_path,
    "copies": lambda m, g: 1,
    "update": lambda m, g: bool(g.installed and g.extra.get("update")),
    "achieved": lambda m, g: achievements.progress(g.id) if g.store == "steam"
                             else achievements.progress("gog:" + g.id) if g.store == "gog"
                             else achievements.progress("xbox:" + g.extra["title_id"]) if g.store == "xbox" and g.extra.get("title_id")
                             else -1.0,
    "playtime": lambda m, g: playtime.of(g, m.played)[0],
    "lastPlayed": lambda m, g: playtime.of(g, m.played)[1],
    "covers": lambda m, g: _covers(g),
    "heroes": lambda m, g: _heroes(g),
    "logos": lambda m, g: _logos(g),
    # ProtonDB tier ("platinum" … "borked", "" if unknown). Steam games too: most are Windows builds.
    "protondb": lambda m, g: protondb.rating(_appid(g)).get("tier", "") if g.id != "battlenet-app" else "",
}
assert set(_FIELDS) == set(ROLES)



# Desktop notifications: notify-send on Linux; on Windows the tray icon's notification (a
# toast in the corner), which __main__ hands over as TRAY_NOTIFY once the tray exists.
TRAY_NOTIFY = None


def _can_notify() -> bool:
    return TRAY_NOTIFY is not None if os.name == "nt" else bool(shutil.which("notify-send"))


def _desktop_notify(args: list):
    """args as notify-send takes them ([--options..., "-u", "critical", title, body])."""
    if os.name != "nt":
        QProcess.startDetached("notify-send", args)
        return
    plain, skip = [], False
    for a in args:
        if skip:
            skip = False
        elif a == "-u":
            skip = True
        elif not a.startswith("--"):
            plain.append(a)
    if TRAY_NOTIFY and plain:
        TRAY_NOTIFY(plain[0], plain[1] if len(plain) > 1 else "", "critical" in args)

class LibraryModel(QAbstractListModel):
    """One row per game; copies of the same game on several stores share a row."""

    def __init__(self, stores):
        super().__init__()
        self.stores = stores
        self.games: list[Game] = []
        self.groups: list[list[Game]] = []
        self.jobs: dict[str, dict] = {}  # key -> {"kind": str, "progress": float}
        self.focus_store = ""            # the sidebar's store filter decides which copy is shown
        self.played = playtime.load()    # Cornerplay's own playtime record
        self.generation = 0              # bumped on every change, so cached sort keys know they are stale
        self._gids = {}                  # id(group) -> group id, worked out once per regroup
        self._reps = {}                  # id(group) -> the copy shown, for the current generation
        self._reps_gen = -1

    def roleNames(self):
        return {Qt.UserRole + i: QByteArray(r.encode()) for i, r in enumerate(ROLES)}

    def rowCount(self, parent=QModelIndex()):
        return 0 if parent.isValid() else len(self.groups)

    # --- grouping --------------------------------------------------------
    def group_id(self, g: Game) -> str:
        if settings.get("merge_duplicates") and g.id != "battlenet-app":
            n = covers.same_game(g.title)
            if n:
                return "group:" + n
        return g.key

    def regroup(self):
        order = list(self.stores)
        groups: dict[str, list] = {}
        for g in self.games:
            groups.setdefault(self.group_id(g), []).append(g)
        for copies in groups.values():
            copies.sort(key=lambda g: order.index(g.store))
        self.groups = list(groups.values())
        self._gids = {id(grp): gid for gid, grp in groups.items()}
        self._by_key = {g.key: g for g in self.games}
        self._group_by_key = {g.key: grp for grp in self.groups for g in grp}
        self._reps_gen = -1

    def is_hidden(self, group):
        """Hidden in Cornerplay, or hidden in Steam when every copy is a hidden Steam copy
        (a copy on another store keeps it visible). Unhiding in Cornerplay overrides Steam."""
        opts = [game_options.peek(g.key).get("hidden") for g in group]
        if any(o is True for o in opts):
            return True
        if any(o is False for o in opts):
            return False
        return bool(group) and all(g.extra.get("steam_hidden") for g in group)

    def group_of(self, key):
        return self._group_by_key.get(key, []) if hasattr(self, "_group_by_key") else []

    def rep(self, group):
        """The copy a row stands for: focused store, running job, user's pick, installed.
        Remembered until the library next changes (every change bumps the generation)."""
        if len(group) == 1:
            return group[0]
        if self._reps_gen != self.generation:
            self._reps, self._reps_gen = {}, self.generation
        hit = self._reps.get(id(group))
        if hit is None:
            gid = self._gids.get(id(group)) or self.group_id(group[0])
            prefer = game_options.peek(gid).get("prefer", "")
            hit = min(group, key=lambda g: (g.store != self.focus_store, g.key not in self.jobs,
                                            g.key != prefer, not g.installed))
            self._reps[id(group)] = hit
        return hit

    # --- data ------------------------------------------------------------
    def value(self, g: Game, role: str):
        """One field of one game; only the asked-for field is worked out (the grid asks a lot)."""
        return _FIELDS[role](self, g)

    def group_value(self, group, role):
        """Row-level values: a game owned on several stores counts the time played on each."""
        if role == "copies":
            return len(group)
        if role == "favourite":
            return shelves.in_group(group, shelves.FAV)
        if role == "status":
            return shelves.meta(group, "status")
        if role == "rating":
            return int(shelves.meta(group, "rating") or 0)
        if role == "isNew":
            return shelves.is_new(group) and not any(playtime.of(g, self.played)[0] for g in group)
        if role in ("dlcToBuy", "dlcNew"):  # looked up per copy; the row shows the most
            return 0 if _DEMO["on"] else dlcfinder.counts([g.key for g in group])[role == "dlcNew"]
        times = [playtime.of(g, self.played) for g in group]
        return sum(t[0] for t in times) if role == "playtime" else max(t[1] for t in times)

    # Plain ints: arithmetic on Qt's enum objects costs more than the rest of data() put together.
    _USER = int(Qt.UserRole.value) if hasattr(Qt.UserRole, "value") else int(Qt.UserRole)
    _DISPLAY = int(Qt.DisplayRole.value) if hasattr(Qt.DisplayRole, "value") else int(Qt.DisplayRole)
    _NROLES = len(ROLES)
    _GROUP = frozenset(GROUP_ROLES)

    def data(self, index, role=0):
        row = index.row()
        if row < 0 or row >= len(self.groups):
            return None
        role = role.value if hasattr(role, "value") else role
        group = self.groups[row]
        g = self.rep(group)
        if role == self._DISPLAY:
            return g.title
        i = role - self._USER
        if not 0 <= i < self._NROLES:
            return None
        name = ROLES[i]
        return self.group_value(group, name) if name in self._GROUP else _FIELDS[name](self, g)

    def find(self, key):
        return self._by_key.get(key) if hasattr(self, "_by_key") else None

    def as_dict(self, key):
        g = self.find(key)
        if not g:
            return {}
        d = {r: self.value(g, r) for r in ROLES}
        group = self.group_of(key)
        d["copies"] = [{"key": c.key, "storeName": self.stores[c.store].name,
                        "storeColor": self.stores[c.store].color, "installed": c.installed}
                       for c in group] if len(group) > 1 else []
        d["hasDlc"] = g.store not in ("retro", "prism") and g.id != "battlenet-app"  # its DLC on every store
        d["jobDetail"] = job_detail(self.jobs.get(key))
        d["hidden"] = self.is_hidden(group or [g])
        pdb = protondb.rating(_appid(g)) if g.id != "battlenet-app" else {}
        d["protondbTrending"] = pdb.get("trending", "")
        d["protondbReports"] = pdb.get("reports", 0)
        d["steamAppId"] = _appid(g)
        d["favourite"] = shelves.in_group(group or [g], shelves.FAV)
        d["collections"] = [c for c in shelves.names() if shelves.in_group(group or [g], c)]
        d["lanFrom"] = [] if g.installed else [dict(x) for x in getattr(self, "lan_have", {}).get(key, [])]
        d["bnetDirect"] = g.store == "battlenet" and g.installed and bool(battlenet.DIRECT.get(g.extra.get("uid") or g.id))
        d["linuxVersion"] = bool(g.extra.get("linux"))   # GOG: the game has a Linux version
        d["platform"] = g.extra.get("platform", "")      # installed as "linux" or "windows"
        d["status"] = shelves.meta(group or [g], "status")
        d["rating"] = int(shelves.meta(group or [g], "rating") or 0)
        d["note"] = shelves.meta(group or [g], "note")
        d["playtime"] = self.group_value(group or [g], "playtime")
        d["lastPlayed"] = self.group_value(group or [g], "lastPlayed")
        size = max([float(x.extra.get("size", 0) or 0) for x in group or [g] if x.installed] or [0])
        d["sizeText"] = storage.nice(size) if size else ""  # on disk (TV Library's list view)
        return d

    def set_games(self, games):
        self.generation += 1
        self.beginResetModel()
        self.games = list(games)
        self.regroup()
        self.endResetModel()

    def replace_store(self, store_id, games):
        """Put a store's fresh list in. Returns False (and changes nothing) when it is the same
        as what is shown: at start-up the library comes from the cache and most stores send
        back exactly that, and each full reset re-sorts and re-filters the whole library on the
        main thread (it froze the start-up animation)."""
        games = list(games)
        old = [g.to_dict() for g in self.games if g.store == store_id]
        if old == [g.to_dict() for g in games]:
            return False
        self.set_games([g for g in self.games if g.store != store_id] + games)
        return True

    def touch(self, key=None):
        self.generation += 1
        if key is None:
            if self.groups:
                self.dataChanged.emit(self.index(0), self.index(len(self.groups) - 1))
            return
        for row, group in enumerate(self.groups):
            if any(g.key == key for g in group):
                idx = self.index(row)
                self.dataChanged.emit(idx, idx)
                return


def _refilter(proxy):
    """Filter the list again. Qt 6.10 replaced invalidateFilter() (deprecated) with this pair."""
    if hasattr(proxy, "beginFilterChange"):
        proxy.beginFilterChange()
        proxy.endFilterChange()
    else:
        proxy.invalidateFilter()


class LibraryProxy(QSortFilterProxyModel):
    filterChanged = Signal()

    def __init__(self, model, sort_setting="sort"):
        super().__init__()
        self._sort_setting = sort_setting  # TV mode's Library keeps its own order, apart from the desktop's
        self._store, self._installed, self._search, self._hidden = "", False, "", False
        self._shelf = ""  # "", "fav", "c:<name>", "playing" (played, most recent first), "added" (newest first)
        self._tags = []   # filter chips: "unplayed", "linux", "controller", "protondb", "genre:<name>"
        self._sort = settings.get(sort_setting) if settings.get(sort_setting) in SORTS + ("added",) else "name"
        self._keys, self._keys_gen = {}, None
        self.setSourceModel(model)
        self.setSortCaseSensitivity(Qt.CaseInsensitive)
        self.setDynamicSortFilter(True)
        self.sort(0)

    def filterAcceptsRow(self, row, parent):
        model = self.sourceModel()
        group = model.groups[row]
        if model.is_hidden(group) != self._hidden:
            return False
        # A copy hidden in Steam does not count (unless it was unhidden here): the game then
        # only shows through its other stores' copies, and not at all under the Steam filter.
        if not self._hidden:
            group = [g for g in group if not g.extra.get("steam_hidden") or game_options.get(g.key).get("hidden") is False]
        if self._store:
            group = [g for g in group if g.store == self._store]
        if self._installed:
            group = [g for g in group if g.installed]
        if group and self._shelf and not self._on_shelf(model, model.groups[row]):
            return False
        if group and self._tags and not all(self._has_tag(model, model.groups[row], t) for t in self._tags):
            return False
        if group and _FAMILY["only"] and not shelves.in_group(model.groups[row], _FAMILY["only"]):
            return False
        return bool(group) and (not self._search or any(self._matches(g) for g in group))

    def _matches(self, g):
        """Search: the title (forgiving: search.py), and from the game's details its developer and genres."""
        if self._search in g.title.lower() or search.matches(self._search, g.title):
            return True
        d = details.cached(g.key) or {}
        return search.matches(self._search, "", [d.get("developer") or ""] + list(d.get("genres") or []))

    def _has_tag(self, model, group, tag):
        if tag == "unplayed":
            return model.group_value(group, "playtime") == 0
        if tag == "fav":
            return shelves.in_group(group, shelves.FAV)
        if tag == "dupes":  # owned on more than one store
            return len({g.store for g in group}) > 1
        if tag == "linux":
            return any(g.extra.get("linux") or g.extra.get("platform") == "linux" for g in group)
        if tag == "controller":
            return any((details.cached(g.key) or {}).get("controller") == "full" for g in group)
        if tag == "couch":
            return any(couch.local(_appid(g)) for g in group)
        if tag == "dlc":  # DLC to get, on any store (games whose DLC were looked up)
            return not _DEMO["on"] and dlcfinder.counts([g.key for g in group])[0] > 0
        if tag == "protondb":
            return any(protondb.rating(_appid(g)).get("tier") in ("platinum", "gold", "native") for g in group)
        if tag.startswith("genre:"):
            want = tag[6:]
            return any(want in ((details.cached(g.key) or {}).get("genres") or []) for g in group)
        return True

    def _on_shelf(self, model, group):
        s = self._shelf
        if s == "fav":
            return shelves.in_group(group, shelves.FAV)
        if s.startswith("c:"):
            return shelves.in_group(group, s[2:])
        if s == "playing":
            return model.group_value(group, "lastPlayed") > 0
        if s == "added":
            return shelves.is_recent(group)
        if s == "together":
            return any(couch.local(_appid(g)) for g in group)
        if s == "away":
            return _put_away(group)
        if s == "news":
            return _has_news(group)
        if s == "because":
            return _BECAUSE["test"](group)
        if s.startswith("p:"):
            from . import plugins
            test = plugins.test_of(_PLUGINS["host"], s)
            try:
                return bool(test and test(_PLUGINS["game"](group)))
            except Exception:
                return False
        if s.startswith("s:"):
            return shelves.meta(group, "status") == s[2:]
        return True

    def _sort_mode(self):
        return {"playing": "recent", "added": "added", "together": "recent"}.get(self._shelf, self._sort)

    def _key(self, row):
        """Sort key for a source row, worked out once per library change (a sort compares
        each row many times; recomputing titles and playtimes each time made it slow)."""
        model = self.sourceModel()
        sort = self._sort_mode()
        if self._keys_gen != (model.generation, sort):
            self._keys, self._keys_gen = {}, (model.generation, sort)
        key = self._keys.get(row)
        if key is None:
            group = model.groups[row]
            title = model.rep(group).title.lower()
            if sort == "name":
                key = (title,)
            elif sort == "added":
                key = (-shelves.added(group), title)
            elif sort == "size":  # biggest installed first
                sizes = [float(g.extra.get("size", 0) or 0) for g in group if g.installed]
                key = (-max(sizes) if sizes else 0, title)
            elif sort == "rating":  # your best-rated first, unrated last
                key = (-int(shelves.meta(group, "rating") or 0), title)
            else:  # most recent / most played first; never-played games fall to the end
                value = model.group_value(group, "lastPlayed" if sort == "recent" else "playtime")
                key = (-value, title)
            self._keys[row] = key
        return key

    def lessThan(self, left, right):
        return self._key(left.row()) < self._key(right.row())

    def _set_sort(self, mode):
        if mode in SORTS + ("added",) and mode != self._sort:
            self._sort = mode
            settings.set(self._sort_setting, mode)
            self.invalidate()
            self.filterChanged.emit()

    sortMode = Property(str, lambda s: s._sort, _set_sort, notify=filterChanged)

    def _set(self, attr, value):
        if getattr(self, attr) != value:
            setattr(self, attr, value)
            if attr == "_shelf":
                self.invalidate()  # the shelf can change the order too
            if attr == "_store":
                self.sourceModel().focus_store = value
                self.sourceModel().touch()
            _refilter(self)
            self.filterChanged.emit()

    storeFilter = Property(str, lambda s: s._store, lambda s, v: s._set("_store", v), notify=filterChanged)
    installedOnly = Property(bool, lambda s: s._installed, lambda s, v: s._set("_installed", v), notify=filterChanged)
    search = Property(str, lambda s: s._search, lambda s, v: s._set("_search", v.strip().lower()), notify=filterChanged)
    # False: the normal library (hidden games left out). True: only the hidden games.
    showHidden = Property(bool, lambda s: s._hidden, lambda s, v: s._set("_hidden", v), notify=filterChanged)
    shelf = Property(str, lambda s: s._shelf, lambda s, v: s._set("_shelf", v), notify=filterChanged)
    tags = Property("QVariantList", lambda s: list(s._tags), lambda s, v: s._set("_tags", list(v or [])), notify=filterChanged)

    def refilter(self):
        _refilter(self)
        self.filterChanged.emit()

    def uses_couch(self):
        """Whether couch.py's multiplayer data decides what this list shows (Play together)."""
        return self._shelf == "together" or "couch" in self._tags

    @Slot(int, result=str)
    def keyAt(self, row):
        idx = self.mapToSource(self.index(row, 0))
        model = self.sourceModel()
        return model.rep(model.groups[idx.row()]).key if idx.isValid() else ""


def _battery():
    """The battery's charge (0-100) and whether it charges, or {} on a desktop PC."""
    for d in sorted(Path("/sys/class/power_supply").glob("BAT*")):
        try:
            cap = int((d / "capacity").read_text().strip())
            state = (d / "status").read_text().strip()
        except (OSError, ValueError):
            continue
        return {"percent": cap, "charging": state in ("Charging", "Full")}
    return {}


class AioLaunch(QObject):
    # The interface's locale for dates and times in QML (Qt.locale(app.uiLocale)), so they follow
    # the interface language and not the system's.
    uiLocale = Property(str, lambda self: {"ro": "ro_RO"}.get(statsdata.LANG, "en_GB"), constant=True)
    storesChanged = Signal()
    nxmState = Signal(bool)  # is Cornerplay the handler for nxm:// links (answer to checkNxm / handleNxmLinks)
    refreshingChanged = Signal()
    themeChanged = Signal()
    settingsChanged = Signal()
    toast = Signal(str)
    gameChanged = Signal(str)
    loginReady = Signal(str, str, str)   # store, url, prompt
    loginWeb = Signal(str, str, str)     # store, store name, url (built-in sign-in window)
    storeSearchReady = Signal(str, "QVariantMap")  # query, storesearch.search() with "owned" marked
    storeShelvesReady = Signal("QVariantList")      # storesearch.shelves() with "owned" marked
    xboxSignin = Signal()                # Xbox on Linux: open XboxLogin.qml (it calls xboxLoginStart)
    xboxAuthOpen = Signal(int, str)      # session, Microsoft sign-in page to show
    xboxAuthContext = Signal(int, str)   # session, JavaScript to run in that page
    xboxAuthClose = Signal(int)          # session: that page is done with
    loginDone = Signal(str, bool, str)   # store, ok, message
    dlcsReady = Signal(str, "QVariantList", str)  # key, rows, note
    dlcsSearching = Signal(str, bool)  # key, still looking on the other stores
    saveConflict = Signal(str, str, str)          # key, local date, cloud date
    epicFreeChanged = Signal()
    humbleShopChanged = Signal()
    storageReady = Signal("QVariantMap")
    updateChanged = Signal()
    achievementsReady = Signal(str, "QVariantMap")  # key, {"done", "total"}
    blizzardSync = Signal()      # QML's hidden page reads the Blizzard account's games (BlizzardSync.qml)
    blizzardForget = Signal()    # QML clears the Blizzard sign-in it keeps

    _fetched = Signal(str, object, str)
    _worker_toast = Signal(str)
    _after = Signal(object)

    def __init__(self, demo=False):
        super().__init__()
        self.demo = demo
        _DEMO["on"] = bool(demo)
        statsdata.LANG = ui_language()  # month names in the interface language
        self.stores = {s.id: s for s in all_stores()}
        self.model = LibraryModel(self.stores)
        self.proxy = LibraryProxy(self.model)
        self.tvProxy = LibraryProxy(self.model)  # TV mode's own list: its shelves leave the main view alone
        self.tvNextProxy = LibraryProxy(self.model)  # the shelf below, shown as a preview under TV mode's row
        self.tvAllProxy = LibraryProxy(self.model, "tv_library_sort")  # TV mode's Library page: every game, off the home screen
        self.pool = ThreadPoolExecutor(min(4, os.cpu_count() or 2))
        self.anim_pool = ThreadPoolExecutor(2)  # animated covers: lookups, downloads and sheets
        # TV mode's system controls (syscontrol.py): one worker, so presses apply in order.
        self._sys_pool = ThreadPoolExecutor(1)
        self._system = {}
        self._sys_busy = set()
        self._focus = None          # focus.py's undo state while a game is being played
        self._focus_paused = []     # downloads paused for it
        self.nowPlayingChanged.connect(self._focus_check)
        self.nowPlayingChanged.connect(self._keys_check)
        self.nightChanged.connect(self.downloadsChanged)
        self.downloadsChanged.connect(self._night_done_check)
        self.procs: dict[str, QProcess] = {}
        self.logs: dict[str, list] = {}
        self._pending = set()
        # storesInfo is read by many bindings (sidebar, cards, TV mode) and each read used to
        # ask every store for its sign-in again: worked out once per storesChanged instead.
        # Connected before QML exists, so it runs before any binding re-reads the property.
        self._stores_cache = None
        self._per_change = {}  # other values that only change with storesChanged (recentGames, updateCount)
        self.storesChanged.connect(self._forget_stores_info)
        self._per_settings = {}  # settingsMap and light: hundreds of reads at start-up, one value per change
        self.settingsChanged.connect(self._per_settings.clear)
        settings.listeners.append(self._per_settings.clear)  # also changes made without the signal
        self._updates_seen = set()
        self._colour_pending = set()
        self._details_pending = set()
        self._sounds = None  # TV-mode sound effects, created on first use
        self._dlc_cache = {}  # key -> (time, rows)
        self._last_local = 0.0
        self._fetched.connect(self._on_fetched)
        personal.on_change(self._personal_changed)
        game_options.listeners.append(self._personal_changed)  # a game's settings travel too (gamesync.py)
        self._scheme_timer = QTimer(self, interval=20000)  # light/dark following the desktop or the clock
        self._scheme_timer.timeout.connect(self._check_scheme)
        self._scheme_timer.start()
        self._night = QTimer(self, interval=10 * 60 * 1000)
        self._night.timeout.connect(self._night_tick)
        self._night.timeout.connect(self._shader_tick)
        self._night.timeout.connect(self._reports_tick)
        self._night.start()
        QTimer.singleShot(3 * 60 * 1000, self._shader_tick)
        QTimer.singleShot(90 * 1000, self._reports_tick)
        QTimer.singleShot(4 * 60 * 1000, self._space_nudge)
        self._ab_timer = QTimer(self, interval=30000)
        self._ab_timer.timeout.connect(self._ab_timer_tick)
        self._ab_timer.start()
        self._worker_toast.connect(self.toast)
        self._after.connect(lambda fn: fn())
        # A Cornerplay (TV) session: gamescope starts with its defaults; put back the frame
        # limit, scaling and the rest chosen last time (syscontrol.gs_restore).
        if syscontrol.in_gamescope() and not demo:
            QTimer.singleShot(1500, lambda: self._sys(
                lambda: syscontrol.gs_restore({k: settings.get(k) for k in syscontrol.GS_SETTINGS})))

        self._theme = self._compose_theme()  # the same as _load_theme, from the first frame
        self._shortcut = {"accounts": 0, "added": 0, "steam": False, "running": False, "gameMode": False,
                          "busy": False, "games": 0, "gamesInSteam": 0, "inSync": False, "progress": ""}
        self._ge = {"latest": "", "installed": (proton.installed_ge() or [""])[0], "busy": False,
                    "progress": 0.0, "error": "", "upToDate": False}
        # Ryoku rewrites its palette file in place when the wallpaper changes; a folder watch only
        # sees files being added or replaced, so watch the file too (and again after a replace).
        self._watch = QFileSystemWatcher(self)
        self._palette_timer = QTimer(self, singleShot=True, interval=250)
        self._palette_timer.timeout.connect(self._load_theme)
        self._palette_tries = 0
        if PALETTE.parent.is_dir():
            self._watch.addPath(str(PALETTE.parent))
            self._watch.directoryChanged.connect(lambda _: self._palette_changed())
            self._watch.fileChanged.connect(lambda _: self._palette_changed())
            self._rewatch(self._watch, PALETTE)
        # Follow-wallpaper: react to the files desktops rewrite when the wallpaper changes (no polling).
        from . import wallpaper
        self._wall_watch = QFileSystemWatcher(wallpaper.watch_paths(), self)
        self._wall_pending = QTimer(self, singleShot=True, interval=800)
        self._wall_pending.timeout.connect(lambda: themes.follows_wallpaper() and (self._load_theme(), self._find_wallpaper()))
        self._wall_files = [p for p in wallpaper.watch_paths() if not os.path.isdir(p)]
        self._wall_watch.fileChanged.connect(lambda _: self._wall_changed())
        self._wall_watch.directoryChanged.connect(lambda _: self._wall_changed())
        # swww and swaybg keep the wallpaper in a running program, not in a file: ask them now and then.
        self._wall_poll = QTimer(self, interval=10000)
        self._wall_poll.timeout.connect(self._poll_wallpaper)
        # Evening warmth changes slowly: look again every ten minutes.
        self._warm_timer = QTimer(self, interval=10 * 60 * 1000)
        self._warm_timer.timeout.connect(self._load_theme)
        self._warm_timer.start()
        self._arm_wall_poll()
        self._find_wallpaper()

        session.SESSIONS.mkdir(parents=True, exist_ok=True)
        self._sessions = QFileSystemWatcher([str(session.SESSIONS)], self)
        self._sessions.directoryChanged.connect(lambda _: QTimer.singleShot(300, self._check_sessions))
        self._sessions_seen = {}
        self._check_sessions()
        # Steam games run outside Cornerplay's sessions: look for them every so often, so they
        # show as playing (and in the tray), and their sessions reach the weekly stats.
        self._steam_watch = QTimer(self, interval=15000)
        self._steam_watch.timeout.connect(self._check_steam_running)
        if not demo:
            self._steam_watch.start()
            QTimer.singleShot(3000, self._check_steam_running)
            QTimer.singleShot(2500, self._load_couch)

        if demo:
            self._load_demo()
            QTimer.singleShot(0, self._load_epic_free)  # real, public data: shown in the demo too
        else:
            cached = read_json(LIBRARY_CACHE) or []
            self.model.set_games(Game.from_dict(d) for d in cached if d.get("store") in self.stores)
            # With the library already on screen from the cache, the first refresh waits for the
            # start-up animation (startupAnimationDone): each store's answer makes the whole
            # interface re-count, and coming in during the first second it held up the animation.
            # The fallback covers a window that never shows. Nothing cached: refresh at once.
            self._first_refresh_done = False
            QTimer.singleShot(2500 if cached else 0, self._first_refresh)
        self._extras_start()

    def _first_refresh(self):
        if not self._first_refresh_done:
            self._first_refresh_done = True
            self.refresh()

    @Slot()
    def startupAnimationDone(self):
        """The splash (or TV mode's intro) has played: time for the first refresh."""
        if hasattr(self, "_first_refresh_done"):
            QTimer.singleShot(0, self._first_refresh)

    # --- theme -----------------------------------------------------------
    @staticmethod
    def _rewatch(watcher, path):
        """A file watch is dropped when an editor replaces the file: add it back if needed."""
        path = str(path)
        if os.path.exists(path) and path not in watcher.files():
            watcher.addPath(path)

    def _palette_changed(self):
        self._rewatch(self._watch, PALETTE)
        self._palette_tries = 0
        self._palette_timer.start()

    def _wall_changed(self):
        for f in self._wall_files:
            self._rewatch(self._wall_watch, f)
        self._wall_pending.start()

    def _compose_theme(self):
        """The chosen palette, then the evening's warmth, the season's hint and accessibility."""
        new = themes.current(self._dark_now())
        now = time.localtime()
        if settings.get("evening_warmth") is not False:
            new = themes.warmed(new, themes.evening_amount(now.tm_hour + now.tm_min / 60))
        if settings.get("seasonal"):
            new = themes.seasonal(new, themes.season(now.tm_mon, now.tm_mday, now.tm_hour))
        return themes.accessible(new, bool(settings.get("a11y_contrast")), settings.get("a11y_colours") or "")

    def _load_theme(self):
        # Caught Ryoku's palette half-written: try again shortly instead of flashing other colours.
        if (settings.get("theme_mode") == "ryoku" and PALETTE.exists() and not read_json(PALETTE)
                and self._palette_tries < 8):
            self._palette_tries += 1
            self._palette_timer.start()
            return
        new = self._compose_theme()
        if new != self._theme:
            self._theme = new
            self.themeChanged.emit()
        self._find_wallpaper()
        self._arm_wall_poll()

    # --- light and dark that follow the desktop or the clock (theme.auto_mode) -------------
    _scheme_dark = None

    def _dark_now(self):
        mode = settings.get("theme_auto")
        if mode == "sunset":
            now = time.localtime()
            return themes.sunset_dark(now.tm_hour)
        if mode == "system":
            if self._scheme_dark is None:
                self._scheme_dark = self._read_scheme()
            return self._scheme_dark
        return None

    @staticmethod
    def _read_scheme():
        """The desktop's light/dark choice: Qt's, else the portal's (org.freedesktop.appearance
        color-scheme: 1 dark, 2 light), else None (no preference: the chosen look stays)."""
        scheme = QGuiApplication.styleHints().colorScheme()
        if scheme == Qt.ColorScheme.Dark:
            return True
        if scheme == Qt.ColorScheme.Light:
            return False
        try:
            from PySide6.QtDBus import QDBusConnection, QDBusMessage
            msg = QDBusMessage.createMethodCall("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
                                                "org.freedesktop.portal.Settings", "ReadOne")
            msg.setArguments(["org.freedesktop.appearance", "color-scheme"])
            reply = QDBusConnection.sessionBus().call(msg, timeout=1500)
            args = reply.arguments() if reply.type() != QDBusMessage.ErrorMessage else []
            value = args[0] if args else None
            value = getattr(value, "variant", lambda: value)() if not isinstance(value, int) else value
            return {1: True, 2: False}.get(int(value)) if value is not None else None
        except Exception:
            return None

    def _check_scheme(self):
        mode = settings.get("theme_auto")
        if mode == "system":
            now = self._read_scheme()
            if now != self._scheme_dark:
                self._scheme_dark = now
                self._load_theme()
        elif mode == "sunset":
            self._load_theme()  # cheap when nothing changed (same theme: no signal)

    # The wallpaper image itself (Follow wallpaper): shown blurred behind the main window.
    wallpaperChanged = Signal()
    _wallpaper = ""

    _wallpaper_src = ""

    def _find_wallpaper(self):
        """The wallpaper behind the window: blurred once, in the background, into a small cached
        picture (wallpaper.backdrop), so showing it costs no GPU effect."""
        path = ""
        if settings.get("theme_mode") == "ryoku" and settings.get("wallpaper_backdrop") is not False:
            from . import wallpaper
            path = self._theme.get("wallpaper") or wallpaper.find()[1]
        if path == self._wallpaper_src:
            return
        self._wallpaper_src = path
        if not path:
            self._set_backdrop("")
            return

        def work():
            from . import wallpaper
            blurred = wallpaper.backdrop(path)
            return lambda: self._wallpaper_src == path and self._set_backdrop(blurred)
        self._bg(work)

    def _set_backdrop(self, path):
        if path != self._wallpaper:
            self._wallpaper = path
            self.wallpaperChanged.emit()

    wallpaperPath = Property(str, lambda s: s._wallpaper, notify=wallpaperChanged)  # the blurred copy

    POLLED_WALLPAPERS = ("swww", "awww", "swaybg")

    def _arm_wall_poll(self):
        poll = getattr(self, "_wall_poll", None)
        if poll is None:
            return
        if self._theme.get("wallpaperSource") in self.POLLED_WALLPAPERS:
            if not poll.isActive():
                poll.start()
        else:
            poll.stop()

    def _poll_wallpaper(self):
        if not themes.follows_wallpaper():
            return
        from . import wallpaper
        _source, path = wallpaper.find()
        if path and path != self._theme.get("wallpaper"):
            self._load_theme()

    theme = Property("QVariantMap", lambda s: s._theme, notify=themeChanged)
    TITLE_FONTS = {"": "Nunito", "condensed": "Barlow Condensed", "serif": "Lora", "pixel": "Silkscreen",
                   "geometric": "Outfit", "grotesk": "Space Grotesk"}
    titleFamily = Property(str, lambda s: s.TITLE_FONTS.get(settings.get("title_font") or "", "Nunito"), notify=settingsChanged)
    themePresets = Property("QVariantList", lambda s: list(themes.PRESETS), constant=True)
    lightPresets = Property("QVariantList", lambda s: [n for n, (bg, _a) in themes.PRESETS.items() if themes.luminance(bg) >= 0.5], constant=True)
    darkPresets = Property("QVariantList", lambda s: [n for n, (bg, _a) in themes.PRESETS.items() if themes.luminance(bg) < 0.5], constant=True)
    accentChoices = Property("QVariantList", lambda s: themes.ACCENTS, constant=True)
    backgroundChoices = Property("QVariantList", lambda s: themes.BACKGROUNDS, constant=True)

    @Slot(str, str)
    def setCustomColor(self, which, colour):
        """Switch to a custom theme, starting from the colours on screen now."""
        colour = colour.strip().lower()
        if which not in ("theme_bg", "theme_accent") or not themes.valid(colour):
            return
        if settings.get("theme_mode") != "custom":
            settings.set("theme_bg", self._theme["background"])
            settings.set("theme_accent", self._theme["primary"])
            settings.set("theme_mode", "custom")
        settings.set(which, colour)
        self.settingsChanged.emit()
        self._load_theme()

    # --- stores ----------------------------------------------------------
    def _forget_stores_info(self):
        self._stores_cache = None
        self._per_change.clear()

    def _once_per_change(self, name, work):
        if name not in self._per_change:
            self._per_change[name] = work()
        return self._per_change[name]

    def _stores_info(self):
        if self._stores_cache is None:
            self._stores_cache = self._work_out_stores_info()
        return self._stores_cache

    def _work_out_stores_info(self):
        out = []
        for s in self.stores.values():
            mine = [g for g in self.model.games if g.store == s.id
                    and not game_options.get(g.key).get("hidden")]
            try:
                logged, account, problem = s.logged_in(), s.account(), s.problem()
            except Exception as e:  # a broken config file must not take the UI down
                logged, account, problem = False, "", str(e)
            out.append({"id": s.id, "name": s.name, "color": s.color, "tile": getattr(s, "tile", s.color), "count": len(mine),
                        "inAccounts": getattr(s, "in_accounts", True),
                        "installed": sum(g.installed for g in mine), "loggedIn": logged,
                        "account": account, "problem": problem, "loginKind": s.login_kind,
                        "refreshing": s.id in self._pending})
        return out

    storesInfo = Property("QVariantList", _stores_info, notify=storesChanged)

    # Store logos as SVG text (white); QML recolours them (see qml/StoreIcon.qml).
    _icons = {p.stem: p.read_text() for p in (Path(__file__).parent / "icons").glob("*.svg")}
    storeIcons = Property("QVariantMap", lambda s: s._icons, constant=True)

    _art_checked = set()  # art links already asked about this session

    @Slot(str)
    def artFailed(self, url):
        """An ArtImage could not load url: find out off the UI thread whether the server says it
        is gone, so later runs skip it at once (deadart.py)."""
        if not url or url in self._art_checked or self.demo:
            return
        self._art_checked.add(url)
        from . import deadart
        self._bg(lambda: deadart.check(url) and None)

    # The screen's device pixel ratio, read once by Main.qml (Screen.devicePixelRatio) and shared:
    # every item that read Screen itself held its own connections to the one QScreen, and tearing
    # a list of covers down then searched them all for each item (a frozen window, seen in
    # QQuickScreenInfo::setWrappedScreen -> QObject::disconnect).
    dprChanged = Signal()
    _dpr = 0.0

    def _get_dpr(self):
        if not self._dpr:
            screen = QGuiApplication.primaryScreen()
            self._dpr = screen.devicePixelRatio() if screen else 1.0
        return self._dpr

    def _set_dpr(self, value):
        if value and value > 0 and value != self._dpr:
            self._dpr = float(value)
            self.dprChanged.emit()

    dpr = Property(float, _get_dpr, _set_dpr, notify=dprChanged)
    # Button and menu icons (Lucide, ISC licence), stroke="currentColor"; see qml/Icon.qml.
    _ui_icons = {p.stem: re.sub(r"<!--.*?-->", "", p.read_text(), flags=re.S).strip()
                 for p in (Path(__file__).parent / "icons" / "ui").glob("*.svg")}
    uiIcons = Property("QVariantMap", lambda s: s._ui_icons, constant=True)

    RUMBLE = {"move": (0.0, 0.12, 28), "select": (0.25, 0.35, 60), "back": (0.15, 0.0, 45)}  # low, high, ms

    @Slot(str)
    def uiSound(self, name):
        """A soft click in TV mode ("move", "select" or "back"), when turned on in Settings;
        "intro" is the TV intro's chime (its own setting). With rumble on, the pad buzzes too.
        "desk:select" and the like are the desktop's own clicks (Settings > Sound)."""
        desk = name.startswith("desk:")
        name = name.removeprefix("desk:")
        pad = getattr(self, "gamepad", None)
        if not desk and pad is not None and settings.get("tv_rumble") and name in self.RUMBLE:
            pad.rumble(*self.RUMBLE[name])
        if not settings.get("tv_intro" if name == "intro" else "desk_sounds" if desk else "tv_sounds"):
            return
        if self._sounds is None:
            self._sounds = {}
            try:  # Qt Multimedia is optional; without it there is simply no sound
                from PySide6.QtMultimedia import QSoundEffect
            except ImportError:
                return
            for n in ("move", "select", "back", "intro"):
                effect = QSoundEffect(self)
                effect.setSource(QUrl.fromLocalFile(str(Path(__file__).parent / "sounds" / f"{n}.wav")))
                effect.setVolume(0.6)
                self._sounds[n] = effect
        effect = self._sounds.get(name)
        if effect:
            effect.play()

    gameColourReady = Signal(str, str)  # key, accent ("" = no clear colour)
    detailsReady = Signal(str, "QVariantMap")  # key, {description, genres, developer, year}
    patchNotesReady = Signal(str, "QVariantList")  # key, [{title, when, text, url, patch, new}]

    @Slot(str)
    def loadPatchNotes(self, key):
        """The developer's latest announcements on Steam (patchnotes.py); patchNotesReady follows.
        Ones posted since you last played are marked new."""
        g = self.model.find(key)
        appid = _appid(g) if g and g.id != "battlenet-app" else ""
        if not appid:
            return self.patchNotesReady.emit(key, [])
        last = self.model.group_value(self.model.group_of(key) or [g], "lastPlayed") or 0
        this_year = time.localtime().tm_year

        def work():
            notes = patchnotes.get(appid)
            rows = [dict(n, when=_short_date(n["date"], time.localtime(n["date"]).tm_year != this_year) if n.get("date") else "",
                         new=bool(last and n.get("date", 0) > last)) for n in notes]
            return lambda: self.patchNotesReady.emit(key, rows)
        self._bg(work)

    @Slot(str, result="QVariantMap")
    def gameDetails(self, key):
        """Description, genres, developer and year; {} until known (detailsReady follows)."""
        g = self.model.find(key)
        if not g or g.id == "battlenet-app":
            return {}
        d = details.cached(key)
        if d is not None:
            return d
        if key not in self._details_pending:
            self._details_pending.add(key)
            appid = _appid(g)

            def work():
                d = details.fetch(g, appid)
                return lambda: (self._details_pending.discard(key), self.detailsReady.emit(key, d))
            self._bg(work)
        return {}

    @Slot(str, result="QVariantList")
    def similarGames(self, key):
        """Games in your library like this one: most shared genres, then the same developer."""
        mine = details.cached(key) or {}
        genres, dev = set(mine.get("genres") or []), (mine.get("developer") or "").split(",")[0].strip()
        if not genres and not dev:
            return []
        me = self.model.group_of(key)
        scored = []
        for grp in self.model.groups:
            if grp is me or self.model.is_hidden(grp):
                continue
            g = self.model.rep(grp)
            d = details.cached(g.key) or {}
            score = len(genres & set(d.get("genres") or [])) * 2 + (2 if dev and dev in (d.get("developer") or "") else 0)
            if score >= 2:
                scored.append((score, self.model.group_value(grp, "playtime") == 0, g))
        scored.sort(key=lambda x: (-x[0], not x[1], x[2].title.lower()))
        return [{"key": g.key, "title": g.title, "covers": _covers(g), "installed": g.installed,
                 "unplayed": unplayed} for _s, unplayed, g in scored[:12]]

    @Slot(result="QVariantList")
    def genreList(self):
        """Genres in the library (from the details fetched so far), most common first."""
        counts = {}
        for grp in self.model.groups:
            for x in (details.cached(self.model.rep(grp).key) or {}).get("genres") or []:
                counts[x] = counts.get(x, 0) + 1
        return [g for g, _n in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))]

    detailsGrew = Signal()

    def _prefetch_details(self):
        """Fetch every game's details slowly in the background (one each 1.5 s, inside Steam's
        rate limit), so filters, search and similar games can use genres and controller support."""
        if getattr(self, "_prefetching", False) or self.demo:
            return
        todo = [self.model.rep(grp) for grp in self.model.groups]
        todo = [g for g in todo if details.cached(g.key) is None and g.id != "battlenet-app"]
        if not todo:
            return
        self._prefetching = True

        def work():
            done = 0
            for g in todo:
                if getattr(self, "_quitting", False):
                    break
                try:
                    details.fetch(g, _appid(g))
                except Exception:
                    pass
                done += 1
                if done % 25 == 0:
                    self._after.emit(self.detailsGrew.emit)
                time.sleep(1.5)

            def finish():
                self._prefetching = False
                self.detailsGrew.emit()
                if self.proxy.tags or self.proxy.search:
                    self.proxy.refilter()
            return finish
        self._bg(work)

    @Slot(str, result=str)
    def gameColour(self, key):
        """Accent taken from a game's cover; "" until it is known (gameColourReady follows)."""
        g = self.model.find(key)
        if not g or g.id == "battlenet-app":
            return ""
        value = gamecolour.cached(key)
        if value is not None:
            return gamecolour.accent(value, self._theme.get("dark", True))
        if key not in self._colour_pending:
            self._colour_pending.add(key)
            urls = _covers(g)[:3]

            def work():
                value = gamecolour.compute(key, urls)

                def done():
                    self._colour_pending.discard(key)
                    if value is not None:
                        self.gameColourReady.emit(key, gamecolour.accent(value, self._theme.get("dark", True)))
                return done
            self._bg(work)
        return ""

    gamePaletteReady = Signal(str, "QVariantList")

    @Slot(str, result="QVariantList")
    def gamePalette(self, key):
        """Three colours from a game's cover (Look > Aurora); [] until known (gamePaletteReady)."""
        g = self.model.find(key)
        if not g:
            return []
        dark = self._theme.get("dark", True)
        value = gamecolour.cached_palette(key)
        if value is not None:
            return [gamecolour.accent(v, dark) for v in value]
        pend = self.__dict__.setdefault("_palette_pending", set())
        if key not in pend:
            pend.add(key)
            urls = _covers(g)[:3]

            def work():
                value = gamecolour.palette(key, urls)

                def done():
                    pend.discard(key)
                    if value is not None:
                        self.gamePaletteReady.emit(key, [gamecolour.accent(v, dark) for v in value])
                return done
            self._bg(work)
        return []

    def _recent_games(self):
        """The "Continue playing" row: games you have played (here or on another PC), most recent first."""
        m = self.model
        rows = []
        for group in m.groups:
            last = m.group_value(group, "lastPlayed")
            if last and not m.is_hidden(group):  # installed here or not: played is what counts
                rows.append((last, group))
        rows.sort(key=lambda r: -r[0])
        out = []
        for last, group in rows[:RECENT_ROW]:
            g = m.rep(group)
            out.append({"key": g.key, "store": g.store, "title": g.title, "cover": _cover(g), "coverFallback": g.cover_fallback,
                        "covers": _covers(g), "heroes": _heroes(g), "logos": _logos(g),
                        "storeName": self.stores[g.store].name, "storeColor": self.stores[g.store].color,
                        "lastPlayed": last})
        return out

    recentGames = Property("QVariantList", lambda s: s._once_per_change("recent", s._recent_games), notify=storesChanged)
    updateCount = Property(int, lambda s: s._once_per_change(
        "updates", lambda: sum(1 for g in s.model.games if g.installed and g.extra.get("update"))), notify=storesChanged)

    @Slot("QVariant", "QVariant", result=str)
    def playedText(self, seconds, last):
        """ "12 h played · last played 3 days ago", or "" for a game never played."""
        seconds, last = int(seconds or 0), int(last or 0)
        parts = []
        if seconds >= 3600:
            parts.append(QCoreApplication.translate("app", "%1 h played").replace("%1", f"{seconds / 3600:.1f}".rstrip("0").rstrip(".")))
        elif seconds >= 60:
            parts.append(QCoreApplication.translate("app", "%1 min played").replace("%1", str(seconds // 60)))
        if last:
            days = (time.mktime(time.localtime()[:3] + (0, 0, 0, 0, 0, -1)) - last) / 86400
            when = (QCoreApplication.translate("app", "today") if days < 0 else QCoreApplication.translate("app", "yesterday") if days < 1
                    else QCoreApplication.translate("app", "%1 days ago").replace("%1", str(int(days) + 1)) if days < 6
                    else _short_date(last, with_year=days > 300))
            parts.append(QCoreApplication.translate("app", "last played %1").replace("%1", when))
        text = " · ".join(parts)
        return text[:1].upper() + text[1:]

    def _reload_playtime(self):
        self.model.played = playtime.load()
        self.model.touch()
        self.storesChanged.emit()
    refreshing = Property(bool, lambda s: bool(s._pending), notify=refreshingChanged)
    totalCount = Property(int, lambda s: len(s.model.groups) - s._once_per_change("hidden", s._hidden_count),
                          notify=storesChanged)
    # The sidebar's "Installed" tab: games with a copy on this PC (hidden ones are not counted, as in totalCount).
    installedCount = Property(int, lambda s: s._once_per_change(
        "installed", lambda: sum(1 for grp in s.model.groups if any(g.installed for g in grp) and not s.model.is_hidden(grp))),
        notify=storesChanged)

    @Slot()
    @Slot(str)
    @Slot(str, bool)
    def refresh(self, store_id="", force=False):
        """force (the Refresh button): skip the stores' own caches so new purchases show at once."""
        if not store_id:
            self._load_epic_free(force)
            self._load_wishlist(force)
            self._load_other_free(force)
            self._check_update()
            self._check_host_import()
            self.syncPersonal()
        if self.demo:
            return
        for s in ([self.stores[store_id]] if store_id else self.stores.values()):
            if s.id in self._pending:
                continue
            self._pending.add(s.id)
            self.pool.submit(self._fetch, s, force)
        linked = battlenet.owned() if not store_id else None
        if linked is not None:
            # Blizzard's account site asks for the password again quite often, and owned games
            # rarely change: sync at most once a day (or on Refresh), never while the sign-in
            # has expired (only Refresh or a new link tries then). At start it waits a little:
            # the hidden page needs Chromium (~0.5 s to load), and the window comes first.
            stale = time.time() - linked.get("t", 0) > 86400
            if force or (stale and not linked.get("expired")):
                if getattr(self, "_blizzard_started", False):
                    self.blizzardSync.emit()
                else:
                    self._blizzard_started = True
                    QTimer.singleShot(6000, self.blizzardSync.emit)
        self.refreshingChanged.emit()
        self.storesChanged.emit()

    # --- add a game by hand, import installed games ---------------------------------
    @Slot(str, str, str)
    def addGame(self, exe, title, args):
        exe = QUrl(exe).toLocalFile() if exe.startswith("file:") else exe
        try:
            e = custom_games.add(exe, title, args)
        except StoreError as err:
            self.toast.emit(str(err))
            return
        self.toast.emit(f"Added {e['title']} ({'Linux program' if e['kind'] == 'linux' else 'Windows program, runs through Proton'})")
        self.refresh("custom")

    @Slot(str, result=str)
    def whyHere(self, key):
        """One line on the game page: where this game came from and when it arrived."""
        g = self.model.find(key)
        if g is None:
            return ""
        store = self.model.stores[g.store].name if g.store in self.model.stores else g.store
        src = g.extra.get("source", "")
        arrived = shelves._load()["keys"].get(key, 0)
        if g.store == "custom":
            text = _t("Added by you")
        elif g.id == "battlenet-app":
            text = _t("The Battle.net app, so you can install Blizzard games")
        elif src == "lent":
            text = _t("Lent to you by %1 through Steam Family").replace("%1", g.extra.get("lender") or _t("your family"))
        elif src == "installed":
            text = _t("Installed on this PC; your %1 account did not list it").replace("%1", store)
        elif g.store == "epic" and epicfree.giveaway(g.title, arrived):
            text = _t("Claimed free on Epic")
        else:
            text = _t("In your %1 account").replace("%1", store)
        if arrived:
            day = QDate.fromString(time.strftime("%Y-%m-%d", time.localtime(arrived)), "yyyy-MM-dd")
            text += " \u00B7 " + _t("arrived %1").replace("%1", QLocale(self.uiLocale).toString(day, "d MMMM yyyy"))
        return text

    @Slot(str, result=str)
    def customExe(self, key):
        """The program a game added by hand runs ("" for other games)."""
        store, _, gid = key.partition(":")
        if store != "custom":
            return ""
        return next((e["exe"] for e in custom_games.entries() if e["id"] == gid), "")

    @Slot(str, str)
    def setCustomExe(self, key, exe):
        exe = QUrl(exe).toLocalFile() if exe.startswith("file:") else exe
        try:
            kind = custom_games.set_exe(key.partition(":")[2], exe)
        except StoreError as err:
            self.toast.emit(str(err))
            return
        self.toast.emit(_t("Program changed") + f" ({'Linux' if kind == 'linux' else 'Windows, Proton'})")
        self.refresh("custom")

    @Slot(str, result="QVariantList")
    def ownedNotInstalled(self, store_id):
        return sorted(({"id": g.id, "title": g.title} for g in self.model.games
                       if g.store == store_id and not g.installed), key=lambda r: r["title"].lower())

    @Slot(str)
    def importFolder(self, folder):
        """GOG games in a folder (or its subfolders) are found from now on."""
        folder = QUrl(folder).toLocalFile() if folder.startswith("file:") else folder

        def work():
            n = importer.import_gog(folder)
            return lambda: (self.toast.emit(f"Found {n} GOG game{'s' if n != 1 else ''}" if n else
                                            "No GOG games in that folder. For an Epic or Amazon game, pick the game first."),
                            self.refresh("gog") if n else None)
        self._bg(work)

    @Slot(str, str, str)
    def importGame(self, store_id, gid, folder):
        folder = QUrl(folder).toLocalFile() if folder.startswith("file:") else folder
        g = self.model.find(f"{store_id}:{gid}")
        title = g.title if g else gid

        def work():
            try:
                tool = self.stores[store_id].tool()
            except StoreError as e:
                return lambda msg=str(e): self.toast.emit(msg)
            ok, msg = (importer.import_epic if store_id == "epic" else importer.import_amazon)(tool, gid, folder)
            return lambda: (self.toast.emit(f"Imported {title}" if ok else f"Could not import {title}: {msg[0][-140:]}"),
                            self.refresh(store_id))
        self._bg(work)

    @Slot(str)
    def testDriveSpeed(self, folder):
        """Storage: how fast a drive really is for games (drives.py), as a toast."""
        from . import drives
        if self.demo or not folder or not os.path.isdir(folder):
            return
        self.toast.emit(_t("Testing the drive's speed (about half a minute on a slow card)…"))

        # a folder on that drive you can write to (the drive's own top, "/", may not be yours)
        dev = os.stat(folder).st_dev
        spots = [folder, str(settings.games_dir), os.path.expanduser("~")] + list(settings.get("library_dirs") or [])
        folder = next((x for x in spots if os.path.isdir(x) and os.stat(x).st_dev == dev and os.access(x, os.W_OK)), "")
        if not folder:
            self.toast.emit(_t("Cornerplay cannot write on that drive, so it cannot test it"))
            return

        def work():
            r = drives.speed(folder)
            if r.get("error"):
                return lambda: self.toast.emit(f"Could not test that drive: {r['error']}")
            from . import toastsi18n
            v = toastsi18n.translate(drives.verdict(r["read"]))
            return lambda: self.toast.emit(f"Reads {r['read']} MB/s, writes {r['write']} MB/s: {v}")
        self._sys_pool.submit(lambda: self._after.emit(work()))

    @Slot(result=int)
    def heroicCount(self):
        return len(importer.heroic_installs())

    @Slot()
    def importHeroic(self):
        """Every game Heroic installed: Epic and Amazon through their import commands, GOG by folder."""
        def work():
            done, failed = 0, []
            for e in importer.heroic_installs():
                if e["store"] == "gog":
                    importer.add_library_dir(os.path.dirname(e["path"]))
                    done += 1
                    continue
                try:
                    tool = self.stores[e["store"]].tool()
                except StoreError:
                    failed.append(e["title"] or e["id"])
                    continue
                ok, _msg = (importer.import_epic if e["store"] == "epic" else importer.import_amazon)(tool, e["id"], e["path"])
                done += ok
                if not ok:
                    failed.append(e["title"] or e["id"])
            return lambda: (self.toast.emit(f"Imported {done} game{'s' if done != 1 else ''} from Heroic"
                                            + (f"; could not import {', '.join(failed[:3])}" if failed else "")),
                            self.refresh("", False))
        self._bg(work)

    @Slot(result=int)
    def lutrisCount(self):
        from .stores import custom
        have = {e.get("args") for e in custom.entries()}
        return sum(1 for g in importer.lutris_games() if importer.lutris_command(g)[1] not in have)

    @Slot()
    def importLutris(self):
        """Lutris's installed games, as games that start through Lutris (added once each)."""
        from .stores import custom
        have = {e.get("args") for e in custom.entries()}
        done, failed = 0, []
        for g in importer.lutris_games():
            exe, args = importer.lutris_command(g)
            if args in have:
                continue
            try:
                custom.add(exe, g["title"], args)
                done += 1
            except StoreError:
                failed.append(g["title"])
        self.toast.emit(_t("Imported %1 games from Lutris").replace("%1", str(done))
                        + (f"; {', '.join(failed[:3])}: " + _t("Lutris is not installed") if failed else ""))
        self.refresh("custom", False)

    @Slot(result=int)
    def bottlesCount(self):
        from .stores import custom
        have = {e.get("args") for e in custom.entries()}
        return sum(1 for g in importer.bottles_games() if importer.bottles_command(g)[1] not in have)

    @Slot()
    def importBottles(self):
        """Bottles' programs, as games that start through bottles-cli (added once each)."""
        from .stores import custom
        have = {e.get("args") for e in custom.entries()}
        done, failed = 0, []
        for g in importer.bottles_games():
            exe, args = importer.bottles_command(g)
            if args in have:
                continue
            try:
                custom.add(exe, g["title"], args)
                done += 1
            except StoreError:
                failed.append(g["title"])
        self.toast.emit(_t("Imported %1 games from Bottles").replace("%1", str(done))
                        + (f"; {', '.join(failed[:3])}: " + _t("Bottles is not installed") if failed else ""))
        self.refresh("custom", False)

    # --- save backups -----------------------------------------------------------------
    savesReady = Signal(str, "QVariantList")

    def _refresh_save_index(self):
        """The save-location index, once a week, in the background: 13 s of parsing, in a
        process of its own so the window never stops (savebackup.build_index_apart)."""
        if not settings.get("save_backups") or self.demo or not savebackup.index_is_old():
            return
        self._bg(lambda: (savebackup.build_index_apart(), None)[1])

    @Slot(str)
    def loadSaveBackups(self, key):
        g = self.model.find(key)
        if not g:
            return

        def work():
            rows = [dict(b, when=_short_date(b["made"], True) + time.strftime(", %H:%M", time.localtime(b["made"])),
                         sizeText=storage.nice(b["size"])) for b in savebackup.backups(g)]
            known = bool(savebackup.entry_for(g, _appid(g)))
            found = len(savebackup.paths_for(g, _appid(g))) if known else 0
            info = [{"_meta": True, "known": known, "found": found, "indexed": bool(savebackup.index().get("games"))}]
            return lambda: self.savesReady.emit(key, info + rows)
        self._bg(work)

    @Slot(str)
    def backupSavesNow(self, key):
        g = self.model.find(key)
        if not g:
            return

        def work():
            name = savebackup.backup(g, _appid(g), reason="by hand")
            return lambda: (self.toast.emit(f"Saves of {g.title} backed up" if name else
                                            f"No saves of {g.title} found on this PC yet"), self.loadSaveBackups(key))
        self._bg(work)

    @Slot(str, str)
    def restoreSaves(self, key, name):
        g = self.model.find(key)
        if not g or self._playing.get(key):
            self.toast.emit("Close the game first, then restore")
            return

        def work():
            n = savebackup.restore(g, name, _appid(g))
            return lambda: (self.toast.emit(f"Put back {n} save file{'s' if n != 1 else ''} of {g.title} "
                                            "(what was there is backed up too)"), self.loadSaveBackups(key))
        self._bg(work)

    @Slot(str)
    def openSaveBackups(self, key):
        g = self.model.find(key)
        if g:
            folder = savebackup.folder_of(g)
            os.makedirs(folder, exist_ok=True)
            QDesktopServices.openUrl(QUrl.fromLocalFile(folder))

    # --- health check ------------------------------------------------------------
    healthReady = Signal("QVariantList")

    @Slot()
    def checkHealth(self):
        runner.forget_vulkan_check()
        gp = getattr(self, "gamepad", None)
        pad = gp.property("available") if gp is not None else True
        pads = list(gp.property("pads") or []) if gp is not None else []  # read here, on the main thread

        def work():
            rows = health.checks(self.stores, pad, pads)
            from . import toastsi18n
            for r in rows:  # in the interface language (the templates come from health.py, see toastsi18n)
                r["name"], r["detail"] = toastsi18n.translate(r["name"]), toastsi18n.translate(r["detail"])
                if r["fix"].get("label"):
                    r["fix"] = dict(r["fix"], label=toastsi18n.translate(r["fix"]["label"]))
            return lambda: self.healthReady.emit(rows)
        self._bg(work)

    @Slot()
    def copyAppReport(self):
        """A report on Cornerplay itself (report.py: version, runtime, this PC, every Health check
        row, in English) on the clipboard, for a bug report. The checks take a moment: a worker."""
        gp = getattr(self, "gamepad", None)
        pad = gp.property("available") if gp is not None else True
        pads = list(gp.property("pads") or []) if gp is not None else []
        from . import report
        runtime = report.runtime_info()  # Qt objects: asked here, on the main thread

        def work():
            body = report.build_app(report.system_info(), health.checks(self.stores, pad, pads), runtime, __version__)

            def done():
                QGuiApplication.clipboard().setText(body)
                self.toast.emit("Report copied: paste it where you ask for help")
            return done
        self._bg(work)

    @Slot()
    def allowUserns(self):
        """Ubuntu: let Proton's container start (asks for the administrator password once)."""
        if self._demo_refuses():
            return
        from . import userns

        def work():
            ok = userns.allow()
            return lambda: self.toast.emit(_t("Windows games can start now") if ok else
                                           _t("Not allowed. In a terminal: ") + userns.manual_command())
        self._bg(work)

    @Slot()
    def fetchBackends(self):
        self.toast.emit("Downloading the store tools…")
        self._detach(python_argv("cornerplay", "--fetch-backends"),
                     {"PYTHONPATH": str(Path(__file__).resolve().parent.parent)}, "", "fetch-backends")
        QTimer.singleShot(20000, self.checkHealth)

    @Slot(str, result=str)
    def installHint(self, thing):
        """How to install a program on this distribution ("sudo apt-get install gamescope", ...)."""
        return pkgs.hint(thing)

    @Slot(str)
    def copyText(self, text):
        QGuiApplication.clipboard().setText(text)
        self.toast.emit("Copied: paste it into a terminal")

    # --- launch problems explained --------------------------------------------------
    launchProblem = Signal(str, "QVariantMap")  # key, {"title", "cause", "detail", "fix"}

    def _after_session(self, data):
        """A game started from Cornerplay ended: if it closed within seconds, say why when the log shows it."""
        key = data.get("key", "")
        ran = (data.get("since") or 0) - (data.get("started") or data.get("since") or 0)
        if not key or ran > 25:
            return
        text = ""
        try:
            with open(data.get("log") or "", errors="replace") as f:
                text = f.read()[-200000:]
        except OSError:
            pass
        found = problems.explain(text)
        if not found and data.get("exit") in (0, None):
            return  # closed quickly but cleanly: probably a launcher handing over
        found = found or dict(problems.FALLBACK, base=problems.FALLBACK["detail"], needs="", line="")
        if not hasattr(self, "_last_problem"):
            self._last_problem = {}
        self._last_problem[key] = found.get("fix", "") or "crash"  # the game's page then suggests tweaks
        # In the interface language (problems.py's words are templates too, see toastsi18n).
        from . import toastsi18n
        tr = toastsi18n.translate
        shown = dict(found, title=data.get("title", ""), cause=tr(found["cause"]),
                     detail=(tr("It needs %1. ").replace("%1", found["needs"]) if found.get("needs") else "") + tr(found["base"]))
        if found.get("fixLabel"):
            shown["fixLabel"] = tr(found["fixLabel"])
        self.launchProblem.emit(key, shown)

    @Slot()
    def openSteam(self):
        """Start Steam (signed-in games such as those that call SteamAPI_Init need it running)."""
        steam = self.stores.get("steam")
        client = steam.client() if steam else None
        if client:
            self._detach(client + ["steam://open/main"], {}, "", "steam-client")
            self.toast.emit("Starting Steam: play again once it has signed in")
        else:
            self.toast.emit("Steam is not installed")

    # The fixes people reach for with protontricks, for a game's Options > Common fixes.
    COMMON_FIXES = [
        ("vcrun2022", "Visual C++ 2015–2022 runtime"), ("vcrun2019", "Visual C++ 2019 runtime"),
        ("vcrun2013", "Visual C++ 2013 runtime"), ("vcrun2010", "Visual C++ 2010 runtime"),
        ("vcrun2008", "Visual C++ 2008 runtime"), ("dotnet48", ".NET Framework 4.8"),
        ("dotnet40", ".NET Framework 4.0"), ("dotnetdesktop6", ".NET 6 Desktop runtime"),
        ("d3dx9", "DirectX 9 libraries (d3dx9)"), ("d3dcompiler_47", "DirectX shader compiler"),
        ("xact", "DirectX audio (XACT)"), ("dxvk", "DXVK again (if a game replaced it)"),
        ("corefonts", "Microsoft core fonts (missing text)"), ("mf", "Media Foundation (videos, cutscenes)"),
        ("physx", "NVIDIA PhysX (older games)"), ("xna40", "XNA 4.0 (some indie games)"),
    ]

    # --- the "Cornerplay (TV)" login session (loginsession.py) ------------------------------------
    hyprland = Property(bool, lambda s: __import__("cornerplay.hypr", fromlist=["running"]).running(), constant=True)
    session_mode = False
    sessionMode = Property(bool, lambda s: s.session_mode, constant=True)
    sessionChanged = Signal()
    sessionInstalled = Property(bool, lambda s: __import__("cornerplay.loginsession", fromlist=["installed"]).installed(), notify=sessionChanged)
    sessionAvailable = Property(bool, lambda s: __import__("cornerplay.loginsession", fromlist=["available"]).available(), constant=True)

    @Slot(bool)
    def setLoginSession(self, on):
        """Settings: add or remove "Cornerplay (TV)" at the login screen (one password)."""
        from . import loginsession

        def work():
            err = loginsession.install() if on else loginsession.remove()

            def done():
                self.sessionChanged.emit()
                if err:
                    self.toast.emit(f"Login session not changed: {err}")
                elif on:
                    self.toast.emit("Added: pick Cornerplay (TV) at the login screen")
                else:
                    self.toast.emit("Removed Cornerplay (TV) from the login screen")
            return done
        self._bg(work)

    # --- known fixes from PCGamingWiki (pcgw.py) ---------------------------------------------------
    fixesReady = Signal(str, "QVariantMap")

    @Slot(str)
    def loadKnownFixes(self, key):
        g = self.model.find(key)
        if not g or self.demo or g.store in ("retro", "prism") or g.id == "battlenet-app":
            return
        from . import pcgw

        def work():
            try:
                data = pcgw.fixes(key, g.title)
            except Exception:  # noqa: BLE001 - the wiki unreachable: no card
                data = {}
            return lambda: self.fixesReady.emit(key, data)
        self._bg(work)

    @Slot(str, str)
    def addLaunchArgs(self, key, args):
        """A fix's command-line argument ("-NoLauncher") added to the game's launch arguments."""
        g = self.model.find(key)
        if not g or not re.fullmatch(r"-[A-Za-z0-9_.:=+/-]+", args or ""):
            return
        have = str(game_options.get(key).get("args") or "")
        if args not in have.split():
            game_options.set(key, "args", (have + " " + args).strip())
            self._touch(key)
        self.toast.emit(f"Added {args} to {g.title}'s launch arguments (Options)")

    @Slot(result="QVariantList")
    def commonFixes(self):
        return [{"label": _t(label), "value": verb} for verb, label in self.COMMON_FIXES]

    @Slot(str, str)
    def fixProblem(self, key, fix):
        g = self.model.find(key)
        if not g:
            return
        if fix == "repair":
            self.verifyGame(key)
        elif fix == "userns":
            self.allowUserns()
        elif fix == "steam":
            self.openSteam()
        elif fix in ("vcrun", "dotnet") or fix.startswith("winetricks:"):
            # winetricks through umu, into this game's own prefix
            verb = {"vcrun": "vcrun2022", "dotnet": "dotnet48"}.get(fix) or fix.split(":", 1)[1]
            if not re.fullmatch(r"[a-z0-9_]+", verb):
                return
            try:
                with runner.using(self._options_for(g)):
                    kind, run = runner.compat()
                    env = runner.wine_env(g.store, g.id)
            except StoreError as e:
                self.toast.emit(str(e))
                return
            if kind != "umu":
                self.toast.emit(f"Install {verb} with winetricks into {env.get('WINEPREFIX')}")
                return
            self._start_job(g, "fix", Command([run, "winetricks", "-q", verb], env))
            self.toast.emit(f"Installing {verb} for {g.title}; it can take a few minutes")

    # --- tools inside a game's own Proton prefix ------------------------------------------
    PREFIX_TOOLS = {"winecfg": ["winecfg"], "regedit": ["regedit"], "cmd": ["wineconsole", "cmd"],
                    "taskmgr": ["taskmgr"], "control": ["control"], "explorer": ["explorer"]}

    @Slot(str, result=bool)
    def prefixToolsFor(self, key):
        """A Windows game with a prefix of its own (or Steam's, through protontricks)."""
        g = self.model.find(key)
        if not g or not g.installed or g.extra.get("platform") == "linux" or g.store in ("retro", "prism"):
            return False
        if g.store == "steam":
            return bool(shutil.which("protontricks-launch")) and _appid(g) != ""
        return g.store in ("epic", "gog", "amazon", "custom", "humble", "battlenet")

    @Slot(str, str)
    def runInPrefix(self, key, what):
        """what: a tool (winecfg, regedit, cmd, taskmgr, control, explorer) or a file:// / path to an
        .exe, .msi or .bat: a trainer, a mod tool, an installer, run beside the game in its prefix."""
        g = self.model.find(key)
        if not g or self.demo or not self.prefixToolsFor(key):
            return
        if what in self.PREFIX_TOOLS:
            prog, cwd = list(self.PREFIX_TOOLS[what]), ""
        else:
            path = QUrl(what).toLocalFile() if what.startswith("file:") else what
            if not os.path.isfile(path):
                return
            low = path.lower()
            prog = (["msiexec", "/i", path] if low.endswith(".msi") else
                    ["wineconsole", "cmd", "/c", path] if low.endswith((".bat", ".cmd")) else [path])
            cwd = os.path.dirname(path)
        if g.store == "steam":  # Steam's own Proton and prefix, as Steam would run it (protontricks)
            env = {}
            if len(prog) == 1 and os.path.isfile(prog[0]):
                argv = ["protontricks-launch", "--appid", _appid(g), prog[0]]
            else:
                argv = ["protontricks", "-c", shlex.join(["wine", *prog]), _appid(g)]
        else:
            try:
                with runner.using(self._options_for(g)):
                    kind, run = runner.compat()
                    env = (self.stores["battlenet"].env() if g.store == "battlenet"
                           else runner.wine_env(g.store, g.id))
            except StoreError as e:
                self.toast.emit(str(e))
                return
            if kind != "umu":
                self.toast.emit(f"Run it with Wine in {env.get('WINEPREFIX', 'the game prefix')}")
                return
            argv = [run, *prog]
            if g.store == "battlenet":  # its own window class, so the Battle.net hiding rule leaves it be
                env = dict(env, GAMEID="umu-cornerplay-tools")
        ok = self._detach(argv, env, cwd, g.key + ".prefix")
        self.toast.emit(f"Starting {os.path.basename(prog[-1]) if cwd else what} in the prefix of {g.title}" if ok
                        else f"Could not start it in the prefix of {g.title}")

    # --- backup and restore -----------------------------------------------------------
    @Slot(str)
    def makeBackup(self, folder):
        folder = QUrl(folder).toLocalFile() if folder.startswith("file:") else (folder or "")
        try:
            path = backup.make(folder or None)
            self.toast.emit(f"Backup saved: {path}")
        except OSError as e:
            self.toast.emit(f"Backup failed: {e}")

    @Slot(result="QVariantList")
    def whatsNew(self):
        """The notes of every version since the one last seen ([] on a fresh install or none new)."""
        from . import whatsnew
        return whatsnew.pending()[:3]

    @Slot()
    def whatsNewSeen(self):
        from . import whatsnew
        whatsnew.mark_seen()

    @Slot(result=str)
    def updateBackup(self):
        """The backup made before the last update ("" when none): Settings offers to go back to it."""
        return backup.last_update_backup()

    @Slot(str)
    def restoreBackup(self, file):
        file = QUrl(file).toLocalFile() if file.startswith("file:") else file
        try:
            backup.restore(file)
        except (OSError, ValueError, KeyError) as e:
            self.toast.emit(f"Restore failed: {e}")
            return
        self.toast.emit("Restored. Cornerplay restarts to load it…")
        QTimer.singleShot(1500, self.restartApp)

    # --- leftover Proton prefixes -------------------------------------------------------
    prefixesReady = Signal("QVariantList")

    @Slot()
    def loadPrefixes(self):
        root = str(settings.games_dir / "prefixes")
        # Every game that may run through Proton keeps its prefix: also games added by hand
        # (their prefix holds their saves).
        wanted = {os.path.basename(runner.prefix_path(g.store, g.id)) for g in self.model.games
                  if g.installed and g.store in ("epic", "gog", "amazon", "custom", "humble")}
        if self.stores["battlenet"].launcher_exe():
            wanted.add(os.path.basename(runner.prefix_path("battlenet", "launcher")))

        def work():
            rows = storage.leftover_prefixes(root, wanted)
            return lambda: self.prefixesReady.emit(rows)
        self._bg(work)

    # --- Storage > Clean up (cleanup.py): shader caches, crash dumps, redist installers ---
    cleanupReady = Signal("QVariantMap")
    _cleanup_found = {}

    @Slot()
    def loadCleanup(self):
        games = [g for g in self.model.games if g.installed and g.install_path and os.path.isdir(g.install_path)]
        played = [g.install_path for g in games
                  if (self.model.group_value(self.model.group_of(g.key) or [g], "lastPlayed") or 0) > 0]

        def work():
            from .savebackup import prefix_for
            prefixes = []
            for g in games:
                try:
                    p = prefix_for(g, _appid(g))
                except Exception:
                    p = ""
                if p and os.path.isdir(p):
                    prefixes.append(p)
            found = cleanup.scan([g.install_path for g in games], played, prefixes)

            def done():
                self._cleanup_found = {grp["id"]: [i["path"] for i in grp["items"]] for grp in found["groups"]}
                self.cleanupReady.emit(found)
            return done
        self._bg(work)

    @Slot(str)
    def cleanUp(self, group):
        """Delete one group from the last scan (nothing else): shaders | crashes | redist."""
        if self._playing or self._steam_playing:
            return self.toast.emit("Close the game first: its files may be in use")
        paths = list(self._cleanup_found.get(group) or [])
        if not paths:
            return

        def work():
            freed = cleanup.delete(paths, set(paths))
            return lambda: (self.toast.emit(f"Freed {storage.nice(freed)}"), self.loadCleanup(), self.loadStorage())
        self._bg(work)

    @Slot(str)
    def deletePrefix(self, path):
        root = os.path.realpath(str(settings.games_dir / "prefixes"))
        real = os.path.realpath(path)
        if os.path.dirname(real) != root or not os.path.isdir(real):
            self.toast.emit("Refusing to delete a folder outside the prefixes folder")
            return

        def work():
            import shutil
            shutil.rmtree(real, ignore_errors=True)
            return lambda: (self.toast.emit(f"Deleted {os.path.basename(real)}"), self.loadPrefixes())
        self._bg(work)

    # --- game folders an uninstall left behind (storage.leftover_game_dirs) ------------------
    leftoverGamesReady = Signal("QVariantList")
    _leftover_paths = set()  # what the last scan listed: the only folders deleteLeftoverGame takes

    def _downloads_busy(self):
        """An install running, queued or paused: its half-made folder must not look left behind."""
        return bool(self.procs or self._queue or self._paused)

    @Slot()
    def loadLeftoverGames(self):
        if self.demo or self._downloads_busy():
            self._leftover_paths = set()
            return self.leftoverGamesReady.emit([])
        installed = [g.install_path for g in self.model.games if g.installed and g.install_path]
        root = str(settings.games_dir)

        def work():
            rows = storage.leftover_game_dirs(root, installed)

            def done():
                self._leftover_paths = {r["path"] for r in rows}
                self.leftoverGamesReady.emit(rows)
            return done
        self._bg(work)

    @Slot(str)
    def deleteLeftoverGame(self, path):
        """Zip the folder's saves into the backups, then delete it."""
        if path not in self._leftover_paths or self._downloads_busy():
            return self.toast.emit(_t("Look again: this folder is no longer listed"))
        self._leftover_paths.discard(path)
        from .savebackup import BACKUPS

        def work():
            try:
                kept, freed = storage.keep_saves_and_delete(path, BACKUPS)
            except OSError as e:
                why = _t("Kept the folder: its saves could not be copied (") + str(e)[:80] + ")"
                return lambda: (self.toast.emit(why), self.loadLeftoverGames())
            msg = _t("Freed %1").replace("%1", storage.nice(freed))
            if kept:
                msg += _t("; its saves are kept in %1").replace("%1", kept)
            return lambda: (self.toast.emit(msg), self.loadLeftoverGames(), self.loadStorage())
        self._bg(work)

    # --- shaders ready again after a driver update (shaders.py) ----------------------------
    _warming = False

    def _shader_tick(self):
        """Every 10 minutes: when the graphics driver changed since games' shaders were built,
        build them again, one game at a time, on mains power and while nothing is played."""
        if self._warming or self.demo or not settings.get("shader_warmup") or self._playing or self._steam_playing:
            return
        batt = self.battery()
        if batt and not batt.get("charging"):
            return
        from . import shaders
        self._warming = True

        def work():
            todo = shaders.pending() if shaders.available() else []
            if not todo:
                return lambda: setattr(self, "_warming", False)
            self._worker_toast.emit(_t("Graphics driver updated: getting games' shaders ready in the background"))
            driver = shaders.driver_id()
            done = 0
            for d in todo:
                if self._playing or self._steam_playing:
                    break  # a game started: the rest waits for the next quiet moment
                done += bool(shaders.replay(d, driver))

            def finish():
                self._warming = False
                if done:
                    self.toast.emit(_t("Shaders are ready again for games:") + f" {done}")
            return finish
        self._bg(work)

    # --- what players with a PC like yours did (pdbreports.py) -----------------------------
    _reports_busy = False

    def _reports_tick(self):
        if self._reports_busy or self.demo or not settings.get("peer_reports") or self._playing or not self._network_ok():
            return
        appids = sorted({_appid(g) for g in self.model.games if _appid(g)})
        if not appids:
            return
        self._reports_busy = True

        def work():
            from . import pdbreports
            try:
                pdbreports.refresh(appids)
            except Exception:
                pass
            return lambda: setattr(self, "_reports_busy", False)
        self._bg(work)

    # --- updates overnight ---------------------------------------------------------------
    def _in_night(self):
        hour = time.localtime().tm_hour
        start, end = int(settings.get("auto_update_from")), int(settings.get("auto_update_to"))
        return start <= hour < end if start < end else (hour >= start or hour < end)

    # --- install overnight ------------------------------------------------------------
    nightChanged = Signal()
    nightQueue = Property("QVariantList", lambda s: list(settings.get("night_queue") or []), notify=nightChanged)

    @Slot(str, bool)
    def installTonight(self, key, on):
        """Put a game on (or take it off) the overnight list: it installs in the overnight hours
        (Settings > Library), plugged in and not on a metered connection."""
        q = [k for k in (settings.get("night_queue") or []) if k != key]
        g0 = self.model.find(key)
        if on and g0 and (self.stores[g0.store].external_installs or g0.extra.get("owned_only")):
            self.toast.emit(f"{self.stores[g0.store].name} installs {g0.title} in its own app, so it can't wait for tonight")
            return
        if on:
            q.append(key)
        settings.set("night_queue", q)
        self.nightChanged.emit()
        self._touch(key)
        if on:
            start, end = int(settings.get("auto_update_from")), int(settings.get("auto_update_to"))
            g = self.model.find(key)
            self.toast.emit(f"{g.title if g else 'It'} will install tonight, between {start:02d}:00 and {end:02d}:00")
            if self._in_night():
                QTimer.singleShot(2000, self._night_tick)

    def _night_installs(self):
        q = list(settings.get("night_queue") or [])
        started = []
        for key in q:
            g = self.model.find(key)
            if not g or g.installed:
                started.append(key)  # installed some other way meanwhile
                continue
            if key in self.procs or self.model.jobs.get(key):
                continue
            # The usual Install: when the drive would get too full it asks first (the question
            # waits for the morning) instead of filling it up overnight.
            self.install(key)
            started.append(key)
            self._night_started = True
            self._night_keys = getattr(self, "_night_keys", []) + [key]
        if started:
            settings.set("night_queue", [k for k in q if k not in started])
            self.nightChanged.emit()

    def _night_done_check(self):
        """The overnight installs finished: sleep or shut down when asked to (a minute's notice)."""
        if not getattr(self, "_night_started", False) or self.demo:
            return
        busy = any((self.model.jobs.get(k) or {}).get("kind") in self.DOWNLOADS for k in self.procs) or self._queue
        if busy or settings.get("night_queue"):
            return
        # The store's own list says "installed" a little after its download ends: look then.
        if not getattr(self, "_night_finishing", False):
            self._night_finishing = True
            QTimer.singleShot(20000, self._night_finish)

    def _night_finish(self):
        self._night_finishing = False
        busy = any((self.model.jobs.get(k) or {}).get("kind") in self.DOWNLOADS for k in self.procs) or self._queue
        if busy or not getattr(self, "_night_started", False):
            return
        self._night_started = False
        keys, self._night_keys = getattr(self, "_night_keys", []), []
        missing = [self.model.find(k).title for k in keys if self.model.find(k) and not self.model.find(k).installed]
        if missing:  # one asked about space, failed or was cancelled: leave the PC on to say so
            self.toast.emit("Overnight installs finished, except " + ", ".join(missing[:3]))
            return
        what = settings.get("night_after") or ""
        if not what or self._playing or not self._in_night():
            self.toast.emit("Overnight installs are done")
            return
        word = {"suspend": "sleep", "shutdown": "shut down"}.get(what, what)
        msg = f"Overnight installs are done. The PC will {word} in a minute."
        self.toast.emit(msg)
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "Cornerplay", msg])
        QTimer.singleShot(60000, lambda: (not self._playing and not self._queue) and self.power(what))

    def _night_tick(self):
        """Every 10 minutes: in the chosen hours, on mains power and a normal (not metered)
        connection, install what waits for tonight, refresh once and update the games that
        have one."""
        if self.demo or not (settings.get("auto_update") or settings.get("night_queue")):
            return
        if not self._in_night():
            self._night_refreshed = False
            return
        batt = self.battery()
        if batt and not batt.get("charging"):
            return
        if not self._network_ok() or self._playing:
            return
        if settings.get("night_queue"):
            self._night_installs()
        if not settings.get("auto_update"):
            return
        if not getattr(self, "_night_refreshed", False):
            self._night_refreshed = True
            self.refresh("", True)  # find the updates first; the next tick installs them
            return
        for g in self.model.games:
            if g.installed and g.extra.get("update") and g.key not in self.procs \
                    and g.store in ("epic", "gog", "amazon") and self.model.jobs.get(g.key, {}).get("kind") not in ("queued", "paused"):
                self.update(g.key)

    @staticmethod
    def _network_ok():
        """Not on a metered connection (phone hotspot). Without NetworkManager: assume fine."""
        import shutil, subprocess
        if not shutil.which("nmcli"):
            return True
        try:
            out = subprocess.run(["nmcli", "-t", "-f", "GENERAL.METERED", "device", "show"],
                                 capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.TimeoutExpired):
            return True
        return not any(line.split(":", 1)[-1].startswith("yes") for line in out.splitlines())

    # --- Cornerplay's own updates ---------------------------------------------
    _update = {}
    _updating = False

    def _check_update(self, force=False):
        if self._update_timer is None and not self.demo:  # left open (in the tray) for days: look again hourly
            self._update_timer = QTimer(self)
            self._update_timer.setInterval(3600 * 1000)
            self._update_timer.timeout.connect(lambda: self._check_update())
            self._update_timer.start()
        if self.demo or not (force or settings.get("update_check")) or self._update.get("installed"):
            return
        mode = updates.mode()
        if mode == "package":
            if force:
                self.toast.emit(_t("Your package manager keeps Cornerplay up to date"))
            return
        if mode == "git" and not force and time.time() - self._git_checked < updates.TTL:
            return

        def work():
            if mode == "git":
                self._git_checked = time.time()
                info = updates.git_latest()
            else:
                info = updates.latest(force)  # a Flatpak from Flathub gets {} here: Flatpak updates it

            def apply():
                if info is None:  # GitHub could not be asked: keep any offer already showing
                    if force:
                        self.toast.emit(_t("Could not reach GitHub to check for a new Cornerplay"))
                    return
                self._update = info
                self.updateChanged.emit()
                if force and not info:
                    self.toast.emit(_t("You have the newest Cornerplay") + f" ({__version__})")
            return apply
        self._bg(work)

    _git_checked = 0.0
    _update_timer = None

    @Slot()
    def checkAppUpdate(self):
        """Settings > Advanced > Check now."""
        self.toast.emit(_t("Checking for a new Cornerplay…"))
        self._check_update(force=True)

    updateMode = Property(str, lambda s: updates.mode(), constant=True)
    appVersion = Property(str, lambda s: __version__, constant=True)

    appUpdate = Property("QVariantMap", lambda s: dict(s._update, busy=s._updating), notify=updateChanged)

    @Slot()
    def installUpdate(self):
        """Download the new installer and run it (no root: --no-system); then offer a restart."""
        if self._demo_refuses():
            return
        info = self._update
        if not info.get("asset") or self._updating:
            return
        self._updating = True
        self.updateChanged.emit()
        try:  # the settings as they were, for Settings > Back up > Undo the last update's settings
            backup.before_update(info.get("version") or "new")
        except (OSError, ValueError) as e:
            self.toast.emit(_t("Settings were not backed up before the update: %1").replace("%1", str(e)))

        if info.get("kind") == "git":
            if info.get("dirty"):
                self._updating = False
                self.updateChanged.emit()
                self.toast.emit(_t("The Cornerplay folder has changes of its own: update it with git yourself"))
                return
            p = QProcess(self)
            p.finished.connect(lambda code, _s: self._update_done(code, info["version"]))
            argv = updates.git_pull_argv()
            p.start(argv[0], argv[1:])
            self._update_proc = p
            return

        def work():
            try:
                path = updates.download(info["asset"], info.get("sha256", ""), info.get("version", ""))
            except Exception as e:
                def failed(msg=redact(e)):
                    self._updating = False
                    self.updateChanged.emit()
                    self.toast.emit(f"The update was not installed: {msg}")
                return failed

            def run():
                p = QProcess(self)
                p.finished.connect(lambda code, _s: self._update_done(code, info["version"]))
                if info.get("kind") == "windows":
                    # The installer replaces Cornerplay's files, so Cornerplay steps out of its way;
                    # the installer starts the new version when it is done.
                    self._updating = False
                    QProcess.startDetached(str(path), ["/VERYSILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/relaunch=yes"])
                    self.toast.emit(f"Installing Cornerplay {info['version']}: it opens again in a moment")
                    from PySide6.QtCore import QTimer
                    QTimer.singleShot(1500, QGuiApplication.quit)
                    return
                if info.get("kind") == "flatpak":
                    cmd = updates.install_flatpak_argv(path)  # the host's flatpak installs it over this one
                    p.start(cmd[0], cmd[1:])
                else:
                    p.start("sh", [str(path), "--yes", "--no-system"])
                self._update_proc = p
            return run
        self._bg(work)

    def _update_done(self, code, version):
        self._updating = False
        if code == 0:
            self._update = {"version": version, "installed": True}
            self.toast.emit(f"Cornerplay {version} is installed. Restart to use it.")
        else:
            self.toast.emit("The update did not install; try again, or download it from GitHub")
        self.updateChanged.emit()

    @Slot()
    def restartApp(self):
        args = [a for a in sys.argv[1:] if a == "--tv"]
        if host.IN_FLATPAK:
            # A new start of the Flatpak, from the host: it runs the newest installed version
            # (after an update), where a start from inside this sandbox would run this one again.
            cmd = host.argv(["flatpak", "run", host.APP_ID, *args])
            QProcess.startDetached(cmd[0], cmd[1:])
            QGuiApplication.quit()
            return
        from .osinfo import FROZEN
        if FROZEN:  # the Windows build: Cornerplay.exe again
            QProcess.startDetached(sys.executable, args)
            QGuiApplication.quit()
            return
        # The launcher the installer wrote knows where the new copy and its Python live.
        import shutil
        launcher = shutil.which("cornerplay") or str(Path.home() / ".local/bin/cornerplay")
        args = [a for a in sys.argv[1:] if a == "--tv"]
        if os.path.exists(launcher):
            QProcess.startDetached(launcher, args)
        else:
            _argv = python_argv("cornerplay", *args)
            QProcess.startDetached(_argv[0], _argv[1:])
        QGuiApplication.quit()

    # --- the tray and starting with the PC (tray.py) ---------------------------------
    tray = None  # set by tray.Tray

    trayAvailable = Property(bool, lambda s: bool(s.tray and s.tray.available), constant=True)

    @Slot(result=bool)
    def keepInTray(self):
        """Closing the window: stay in the tray instead of quitting."""
        return bool(self.tray and self.tray.keep_on_close())

    @Slot(bool)
    def setStartWithPc(self, on):
        from . import tray as tray_mod
        err = tray_mod.set_autostart(on)
        if err:
            self.toast.emit(f"Could not change starting with the PC: {err}")
            return
        settings.set("start_with_pc", bool(on))
        self.settingsChanged.emit()
        self.toast.emit("Cornerplay starts in the tray when you log in" if on else "Cornerplay no longer starts with the PC")

    @Slot()
    def dismissUpdate(self):
        self._update = {}
        self.updateChanged.emit()

    # --- the Flatpak: bring the regular install's library over ---------------------
    hostImportChanged = Signal()
    _host_import = {}
    _host_import_checked = False

    def _check_host_import(self):
        """Once per start, in the Flatpak: has the regular install been used on this PC?"""
        if self.demo or not host.IN_FLATPAK or self._host_import_checked:
            return
        self._host_import_checked = True

        def work():
            offer = hostimport.available()
            return lambda: (setattr(self, "_host_import", {"offer": offer}), self.hostImportChanged.emit())
        self._bg(work)

    inFlatpak = Property(bool, lambda s: host.IN_FLATPAK, constant=True)
    # Windows: games run natively, so Proton, gamescope, MangoHud and the other Linux tools are hidden.
    onWindows = Property(bool, lambda s: __import__("cornerplay.osinfo", fromlist=["WINDOWS"]).WINDOWS, constant=True)
    # Started as the whole session from the login screen (cornerplay/session/cornerplay-session).
    inSession = Property(bool, lambda s: os.environ.get("CORNERPLAY_SESSION") == "1", constant=True)
    hostImport = Property("QVariantMap", lambda s: dict(s._host_import), notify=hostImportChanged)

    @Slot()
    def importFromHost(self):
        """Copy the regular install's settings, sign-ins and library into the Flatpak, then restart."""
        if self._demo_refuses() or not host.IN_FLATPAK or self._host_import.get("busy"):
            return
        self._host_import = {"busy": True}
        self.hostImportChanged.emit()

        def work():
            try:
                hostimport.run()
            except RuntimeError as e:
                def failed(msg=redact(e)):
                    self._host_import = {}
                    self.hostImportChanged.emit()
                    self.toast.emit(f"Nothing was brought over: {msg}")
                return failed

            def done():
                self.toast.emit("Your library, settings and sign-ins are here. Cornerplay restarts to load them…")
                QTimer.singleShot(1500, self.restartApp)
            return done
        self._bg(work)

    @Slot()
    def dismissHostImport(self):
        hostimport.dismiss()
        self._host_import = {}
        self.hostImportChanged.emit()

    # --- storage: sizes, drives, moving installs ------------------------------
    MOVABLE = ("epic", "gog", "amazon")

    @Slot()
    def loadStorage(self):
        """Sizes of every installed game and how full each drive is; storageReady follows."""
        games = [g for g in self.model.games if g.installed and g.install_path and g.id != "battlenet-app"]
        last = {g.key: playtime.of(g, self.model.played)[1] for g in games}

        def work():
            rows, drives = [], {}
            for g in games:
                size = storage.size_of(g.install_path, g.extra.get("size", 0))
                d = storage.drive(g.install_path)
                if d:
                    drives.setdefault(d["mount"], dict(d, games=0, gameBytes=0))
                    drives[d["mount"]]["games"] += 1
                    drives[d["mount"]]["gameBytes"] += size
                rows.append({"key": g.key, "title": g.title, "store": g.store,
                             "storeName": self.stores[g.store].name, "storeColor": self.stores[g.store].color,
                             "path": g.install_path, "bytes": size, "size": storage.nice(size),
                             "mount": d["mount"] if d else "", "last": last.get(g.key, 0),
                             "lastText": _short_date(last[g.key], True) if last.get(g.key) else "never",
                             "covers": _covers(g), "movable": g.store in self.MOVABLE})
            for extra in [str(settings.games_dir)] + list(settings.get("library_dirs") or []):
                d = storage.drive(extra) if os.path.isdir(extra) else None
                if d and d["mount"] not in drives:
                    drives[d["mount"]] = dict(d, games=0, gameBytes=0)
            rows.sort(key=lambda r: -r["bytes"])
            out = {"games": rows, "total": storage.nice(sum(r["bytes"] for r in rows)),
                   "drives": [dict(d, freeText=storage.nice(d["free"]), totalText=storage.nice(d["total"]),
                                   gamesText=storage.nice(d["gameBytes"])) for d in drives.values()]}
            return lambda: self.storageReady.emit(out)
        self._bg(work)

    # --- putting games away to save space ---------------------------------------------
    @Slot("QVariantList")
    def putAway(self, keys):
        """Uninstall games you have not played in a long time, their saves zipped first
        (savebackup.py); they wait on the Put away shelf, one Install from coming back."""
        games = [self.model.find(k) for k in keys]
        games = [g for g in games if g and g.installed and g.key not in self.procs and g.store != "steam"]
        steam = [k for k in keys if self.model.find(k) and self.model.find(k).store == "steam"]
        if steam:
            self.toast.emit("Steam games are uninstalled in Steam; the others are being put away")
        if not games:
            return

        def work():
            saved = 0
            for g in games:
                try:
                    if savebackup.backup(g, _appid(g), reason="put away"):
                        saved += 1
                except Exception:
                    pass

            def go():
                for g in games:
                    game_options.set(g.key, "put_away", time.time())
                    self.uninstall(g.key)
                n = len(games)
                self.toast.emit(f"Putting away {n} game{'s' if n != 1 else ''}" + (f", saves of {saved} kept" if saved else "")
                                + ". Find them on the Put away shelf.")
            return go
        self._bg(work)

    def _space_nudge(self):
        """Once a week at most: say how much room games unplayed for a year take, when it is a lot."""
        if self.demo or time.time() - float(settings.get("space_nudge_at") or 0) < 7 * 86400:
            return
        year = time.time() - 365 * 86400
        games = [g for g in self.model.games if g.installed and g.install_path and g.store != "steam"
                 and 0 < playtime.of(g, self.model.played)[1] < year]
        if not games:
            return

        def work():
            total = sum(storage.size_of(g.install_path, g.extra.get("size", 0)) for g in games)
            if total < 30 * 1024 ** 3:
                return None

            def say():
                settings.set("space_nudge_at", time.time())
                self.toast.emit(f"Games you haven't played in a year use {storage.nice(total)}. "
                                "Storage > Free up space puts them away, saves kept.")
            return say
        self._bg(work)

    @Slot(str, str)
    def moveGame(self, key, dest_dir):
        """Move an installed game into dest_dir (a folder; the game keeps its own folder name)."""
        g = self.model.find(key)
        if not g or not g.installed or key in self.procs:
            return
        if g.store == "steam":
            self.toast.emit("Steam moves its own games: in Steam, Settings > Storage, pick the game, then Move")
            client = self.stores["steam"].client()
            if client:
                self._detach(client + ["steam://open/main"], {}, "", "steam-client")
            return
        if g.store not in self.MOVABLE:
            self.toast.emit(f"{self.stores[g.store].name} games can only be moved from the {self.stores[g.store].name} app")
            return
        dest_dir = QUrl(dest_dir).toLocalFile() if dest_dir.startswith("file:") else dest_dir
        src = os.path.realpath(g.install_path)
        dst = os.path.join(dest_dir, os.path.basename(src.rstrip("/")))
        if os.path.realpath(dest_dir) == os.path.dirname(src):
            self.toast.emit(f"{g.title} is already there")
            return
        if os.path.exists(dst):
            self.toast.emit(f"There is already a folder called {os.path.basename(dst)} there")
            return
        self._moves[key] = (src, dst, dest_dir)
        root = str(Path(__file__).resolve().parent.parent)
        env = {"PYTHONPATH": root + (":" + os.environ["PYTHONPATH"] if os.environ.get("PYTHONPATH") else "")}
        self._start_job(g, "move", Command(python_argv("cornerplay.mover", src, dst), env, root))

    _moves = {}

    def _after_move(self, g):
        """Tell the store where its game went (GOG finds it through library_dirs)."""
        src, dst, dest_dir = self._moves.pop(g.key, ("", "", ""))
        if not dst or not os.path.isdir(dst):
            return
        dirs = list(settings.get("library_dirs") or [])
        if dest_dir not in dirs:
            settings.set("library_dirs", dirs + [dest_dir])
        if g.store == "epic":
            tool = self.stores["epic"].tool()
            store_run([tool, "move", g.id, dest_dir, "--skip-move"], timeout=120)
        elif g.store == "amazon":
            from .stores.amazon import NILE_DIR
            path = NILE_DIR / "installed.json"
            data = read_json(path) or []
            for entry in data:
                if entry.get("id") == g.id:
                    entry["path"] = dst
            write_json(path, data)
        shelves.forget_install_times()

    # --- Epic's free games ---------------------------------------------------
    _epic_free = []

    def _load_epic_free(self, force=False):
        def work():
            games = epicfree.get(force)
            return lambda: (setattr(self, "_epic_free", games), self.epicFreeChanged.emit(), self._epic_free_remind())
        self._bg(work)

    def _epic_free_info(self, home=True):
        """This week's free Epic games (and the next ones), marked when already in the library.
        home: as the home page shows them (not while hidden there)."""
        owned = {covers.norm(g.title) for g in self.model.games if g.store == "epic"}
        now = time.time()
        out = []
        for g in self._epic_free:
            if g.get("end") and g["end"] < now:
                continue  # the offer ran out since the list was fetched
            live = g["now"] or (g.get("start") and g["start"] <= now)
            when = g["end"] if live else g.get("start", 0)
            mine = covers.norm(g["title"]) in owned
            out.append(dict(g, now=bool(live), owned=mine, page=g.get("url", ""),
                            # free now and not claimed: Get goes straight to Epic's checkout (one click)
                            url=g.get("checkout") if live and not mine and g.get("checkout") else g.get("url", ""),
                            when=_short_date(when) if when else ""))
        return out

    def _epic_free_remind(self):
        """Once per game: a free Epic game you have not claimed ends within a day."""
        if self.demo or not self.stores["epic"].logged_in():
            return
        owned = {epicfree._norm(g.title) for g in self.model.games if g.store == "epic"}
        if not owned:
            return  # the Epic library has not come in yet: every game would look unclaimed
        for g in epicfree.due_reminders(self._epic_free, owned):
            self.toast.emit(f"{g['title']} is free on Epic until {_short_date(g['end'])}. Get it from Home or the Store page.")

    epicFree = Property("QVariantList", _epic_free_info, notify=epicFreeChanged)
    epicFreeAll = Property("QVariantList", lambda s: s._epic_free_info(False), notify=epicFreeChanged)  # the Store page

    # --- Humble Bundle's shop window: this month's Choice and the game bundles ----
    _humble_shop = {}

    @Slot()
    @Slot(bool)
    def loadHumbleShop(self, force=False):
        """Read on the Humble Bundle page (cached for 3 hours)."""
        def work():
            shop = humbleshop.get(force)
            return lambda: (setattr(self, "_humble_shop", shop), self.humbleShopChanged.emit())
        self._bg(work)

    def _humble_shop_info(self):
        """{"month", "price", "url", "games": [... owned], "bundles": [... when]}: Choice games
        already in the library (any store, usually Steam once the key is redeemed) are marked."""
        shop = self._humble_shop or {}
        choice = shop.get("choice") or {}
        owned = {covers.norm(g.title) for g in self.model.games}
        now = time.time()
        games = [dict(g, owned=covers.norm(g.get("title", "")) in owned) for g in choice.get("games") or []]
        bundles = [dict(b, when=_short_date(b["ends"]) if b.get("ends") else "")
                   for b in shop.get("bundles") or [] if not b.get("ends") or b["ends"] > now]
        return {"month": choice.get("month", ""), "price": choice.get("price", ""),
                "url": choice.get("url") or humbleshop.CHOICE_URL, "games": games, "bundles": bundles,
                "bundlesUrl": humbleshop.BUNDLES_URL}

    humbleShop = Property("QVariantMap", _humble_shop_info, notify=humbleShopChanged)

    # --- Steam bundles (steambundles.py): with your wishlist games, extras for your games ----
    steamBundlesReady = Signal("QVariantMap")          # {wishlist: [...], extras: [...]}
    gameBundlesReady = Signal(str, "QVariantMap")      # key, {rows, total, url}
    _steam_bundles = {}

    def _bundle_row(self, b, owned, wish_ids=frozenset()):
        y = steambundles.for_you(b, owned)
        return {"id": b["id"], "name": b["name"], "url": b["url"], "image": b["image"], "price": b["price"],
                "forYou": y["price"], "alone": y["alone"], "saving": y["saving"], "ownedCount": y["ownedCount"],
                "newCount": y["newCount"], "count": len(b["items"]), "cents": y["cents"],
                "wish": [i["name"] for i in b["items"] if i["appid"] in wish_ids],
                "adds": [i["name"] for i in b["items"] if i["appid"] not in owned][:6]}

    def _steam_owned(self):
        games = [g for g in self.model.games if g.store == "steam" and g.id.isdigit()]
        return {int(g.id) for g in games}, [g.title for g in games]

    def _mark_owned(self, rows):
        """Each store result gets "owned": that store's copy is in the library (by id, else name)."""
        from .dlcfinder import norm
        ids, names = set(), set()
        for g in self.model.games:
            if g.extra.get("owned_only") or g.id.startswith("gp-"):
                continue
            ids.add((g.store, str(g.extra.get("store_id") or g.id)))
            names.add((g.store, norm(g.title)))
        for r in rows:
            r["owned"] = (r["store"], r["id"]) in ids or (r["store"], norm(r["title"])) in names
        return rows

    @Slot(str)
    def storeSearch(self, query):
        """The Store page's search: every store at once (storesearch.py); storeSearchReady follows."""
        query = (query or "").strip()
        self._store_query = query
        if not query:
            return self.storeSearchReady.emit("", {"groups": [], "failed": [], "links": []})

        def work():
            try:
                res = storesearch.search(query)
            except Exception:  # noqa: BLE001
                res = {"groups": [], "failed": list(storesearch.SEARCHERS), "links": storesearch.site_links(query)}

            def done():
                if getattr(self, "_store_query", "") != query:
                    return  # typed on since: a newer search is coming
                for g in res["groups"]:
                    self._mark_owned(g["offers"])
                    g["owned"] = any(o["owned"] for o in g["offers"])
                self.storeSearchReady.emit(query, res)
            return done
        self._bg(work)

    @Slot()
    def loadStoreShelves(self):
        def work():
            try:
                shelves = storesearch.shelves()
            except Exception:  # noqa: BLE001
                shelves = []

            def done():
                for s in shelves:
                    self._mark_owned(s["items"])
                self.storeShelvesReady.emit(shelves)
            return done
        self._bg(work)

    @Slot()
    @Slot(bool)
    def loadSteamBundles(self, force=False):
        """For the Steam page: bundles with games from your wishlist, and bundles that only add
        DLC / soundtracks to games you own, each priced for you."""
        wish = [str(w.get("id")) for w in self._wishlist if w.get("store") == "steam" and str(w.get("id", "")).isdigit()]
        made_for = (len(self.model.games), tuple(sorted(wish)))  # done again when the library or wishlist changes
        if self.demo or (self._steam_bundles and not force and getattr(self, "_steam_bundles_for", None) == made_for):
            return self.steamBundlesReady.emit(self._steam_bundles)
        self._steam_bundles_for = made_for
        owned, titles = self._steam_owned()
        by_id = {g.id: g.title for g in self.model.games if g.store == "steam"}

        def work():
            cc = wishlist.country()
            rows_wish, rows_extra = [], []
            try:
                wish_b = steambundles.bundle_ids(wish, cc) if wish else {}
                wanted = {b for ids in wish_b.values() for b in ids}
                own_b = steambundles.bundle_ids(sorted(str(a) for a in owned), cc, names=True) if owned else {}
                for appid, rows in own_b.items():  # only bundles named after the game: its DLC packs
                    t = (by_id.get(appid) or "").lower()
                    wanted |= {bid for bid, name in rows if t and len(t) >= 3 and t in name.lower()}
                found = steambundles.bundles(sorted(wanted), cc)
            except Exception as e:
                msg = f"Steam bundles: {type(e).__name__}"
                return lambda: self.toast.emit(msg)
            wish_ids = {int(w) for w in wish}
            for b in found.values():
                if any(i["appid"] in wish_ids for i in b["items"]):
                    rows_wish.append(self._bundle_row(b, owned, wish_ids))
                elif steambundles.is_extras_for(b, owned, titles):
                    rows_extra.append(self._bundle_row(b, owned))
            rows_wish.sort(key=lambda r: r["cents"] / max(1, len(r["wish"])))  # cheapest per wishlist game
            per_game, kept = {}, []
            for r in rows_wish:  # at most two bundles for the same wishlist game(s), so one game doesn't fill the row
                k = tuple(sorted(r["wish"]))
                if per_game.get(k, 0) < 2:
                    per_game[k] = per_game.get(k, 0) + 1
                    kept.append(r)
            rows_wish = kept
            rows_extra.sort(key=lambda r: (r["cents"]))
            data = {"wishlist": rows_wish[:30], "extras": rows_extra[:30]}

            def done():
                self._steam_bundles = data
                self.steamBundlesReady.emit(data)
            return done
        self._bg(work)

    @Slot(str)
    def loadGameBundles(self, key):
        """For a game's page: every Steam bundle it is in, cheapest for you first."""
        g = self.model.find(key)
        appid = _appid(g) if g else ""
        if not appid or self.demo:
            return self.gameBundlesReady.emit(key, {})
        owned, _titles = self._steam_owned()

        def work():
            try:
                cc = wishlist.country()
                ids = steambundles.bundle_ids([appid], cc).get(appid) or []
                found = steambundles.bundles(ids, cc)
            except Exception:
                return lambda: self.gameBundlesReady.emit(key, {})
            rows = sorted((self._bundle_row(b, owned) for b in found.values()), key=lambda r: r["cents"])
            data = {"rows": [r for r in rows if r["newCount"]][:8], "total": len(rows),
                    "url": f"https://store.steampowered.com/app/{appid}/#game_area_purchase"}
            return lambda: self.gameBundlesReady.emit(key, data)
        self._bg(work)

    bundleReady = Signal(str, "QVariantMap")  # url, its tiers priced against buying the games separately

    @Slot(str)
    def loadBundle(self, url):
        """A Humble bundle's tiers, each game marked when you own it and priced with today's best
        deal on any store (IsThereAnyDeal, with its key), and each tier's sums: what its games
        cost separately, and what the ones you don't own cost."""
        from . import itad
        key = str(settings.get("itad_key") or "").strip()
        owned = {covers.norm(g.title) for g in self.model.games}

        def work():
            b = humbleshop.bundle(url)
            tiers = b.get("tiers") or []
            titles = sorted({i["title"] for t in tiers for i in t["items"]})
            best, err = itad.prices(titles, key, wishlist.country()) if key and titles else ({}, "")
            out = []
            for t in tiers:
                items = [dict(i, owned=covers.norm(i["title"]) in owned, best=best.get(i["title"]) or {}) for i in t["items"]]
                priced = [i for i in items if i["best"] and i["best"]["currency"] == t["currency"]]
                fresh = [i for i in priced if not i["owned"]]
                sep = sum(i["best"]["amount"] for i in priced)
                sep_new = sum(i["best"]["amount"] for i in fresh)
                whole = len(priced) == len(items)  # every game has a price to compare with

                def fmt(x, cur=t["currency"]):
                    return itad.money({"amount": x, "currency": cur}) if x else ""
                out.append({"price": t["price"], "count": len(items), "items": items, "priced": len(priced),
                            "complete": whole, "separately": fmt(sep), "separatelyNew": fmt(sep_new),
                            "newCount": len([i for i in items if not i["owned"]]),
                            "saving": round(100 * (1 - t["amount"] / sep)) if sep > 0 else -999,
                            "savingNew": round(100 * (1 - t["amount"] / sep_new)) if sep_new > 0 else -999})
            data = {"url": url, "tiers": out, "itad": bool(key), "error": err, "read": bool(tiers)}
            return lambda: self.bundleReady.emit(url, data)
        self._bg(work)

    # --- mods (mods.py): Thunderstore and Nexus Mods, profiles, on and off ----------
    modsReady = Signal(str, "QVariantMap")         # key, everything the Mods page shows
    modSearchReady = Signal(str, str, "QVariantList")  # key, query, results
    modBusy = Signal(str, str)                     # key, what is happening ("" when done)

    def _mod_game(self, key):
        """(game, gid) for a library key: the copy of the game that is installed, if any."""
        g = self.model.find(key)
        if not g:
            return None, ""
        group = self.model.group_of(key) or [g]
        for c in sorted(group, key=lambda c: not c.installed):
            gid = mods.game_for(c.title, _appid(c))
            if gid:
                return c, gid
        return g, ""

    def _workshop_appid(self, key):
        """The Steam app id of the installed Steam copy of a game ("" without one)."""
        g = self.model.find(key)
        for c in (self.model.group_of(key) or ([g] if g else [])):
            if c.store == "steam" and c.installed and c.id.isdigit():
                return c.id
        return ""

    @Slot(str, result="QVariantMap")
    def modSupport(self, key):
        """{gid, name, source, installed, enabled, workshop}, or {} when there is nothing to show:
        gid is "" for a game with only Steam Workshop items."""
        if self.demo:
            return {}
        g, gid = self._mod_game(key)
        appid = self._workshop_appid(key)
        n = len(workshop.installed(appid)) if appid else 0
        if not gid and not n:
            return {}
        out = {"gid": gid, "workshop": n, "enabled": 0}
        if gid:
            out.update(name=mods.GAMES[gid]["name"], source=mods.GAMES[gid]["source"], **mods.summary(gid))
        return out

    workshopReady = Signal(str, "QVariantList")  # key, [{id, title, preview, size, updated, url, steam}]

    @Slot(str)
    def loadWorkshop(self, key):
        appid = self._workshop_appid(key)
        if not appid:
            return self.workshopReady.emit(key, [])

        def work():
            rows = [dict(r, when=_short_date(r["updated"], True) if r["updated"] else "") for r in workshop.items(appid)]
            return lambda: self.workshopReady.emit(key, rows)
        self._bg(work)

    @Slot(str)
    def browseWorkshop(self, key):
        appid = self._workshop_appid(key) or _appid(self.model.find(key)) if self.model.find(key) else ""
        if appid:
            self.openUrl(f"steam://url/SteamWorkshopPage/{appid}")

    def _mod_playing(self, g):
        return bool(self._playing.get(g.key) or self._steam_playing.get(g.key))

    def _mods_view(self, key, g, gid, ups=None):
        s = mods.load(gid)
        on = mods.enabled(s)
        rows = []
        for mid, m in s["mods"].items():
            rows.append({"id": mid, "name": m.get("name") or mid, "author": m.get("author") or "",
                         "version": m.get("version") or "", "icon": m.get("icon") or "", "url": m.get("url") or "",
                         "source": m.get("source") or "", "enabled": mid in on, "auto": bool(m.get("auto")),
                         "order": on.index(mid) if mid in on else 999, "update": (ups or {}).get(mid, ""),
                         "neededBy": mods.needed_by(s, mid), "options": m.get("options") or []})
        rows.sort(key=lambda r: (r["auto"], r["order"], r["name"].lower()))
        path = g.install_path if g.installed else ""
        acct = mods.nexus_account()
        return {"key": key, "gid": gid, "game": mods.GAMES[gid]["name"], "source": mods.GAMES[gid]["source"],
                "profile": s["profile"], "profiles": list(s["profiles"]), "mods": rows,
                "enabledCount": len([r for r in rows if r["enabled"]]),
                "notes": mods.setup_notes(gid, path, mods.needs_proton(path)) if path else [],
                "installed": bool(path), "playing": self._mod_playing(g),
                "nexus": {"hasKey": bool(acct.get("key")), "name": acct.get("name", ""), "premium": bool(acct.get("premium"))}}

    @Slot(str)
    @Slot(str, bool)
    def loadMods(self, key, check_updates=True):
        """modsReady follows (quickly), and again with updates once they are checked."""
        g, gid = self._mod_game(key)
        if not gid:  # only Steam Workshop items
            if g:
                self.modsReady.emit(key, {"key": key, "gid": "", "game": g.title, "workshopOnly": True, "mods": [],
                                          "profiles": [], "notes": [], "installed": g.installed,
                                          "playing": self._mod_playing(g), "enabledCount": 0})
            return
        self.modsReady.emit(key, self._mods_view(key, g, gid, getattr(self, "_mod_updates", {}).get(gid)))
        if check_updates:
            def work():
                ups = mods.updates(gid)
                def done():
                    self._mod_updates = {**getattr(self, "_mod_updates", {}), gid: ups}
                    self.modsReady.emit(key, self._mods_view(key, g, gid, ups))
                return done
            self._bg(work)

    @Slot(str, str)
    def searchMods(self, key, query):
        g, gid = self._mod_game(key)
        if not gid:
            return

        def work():
            find = mods.ts_search if mods.GAMES[gid]["source"] == "thunderstore" else mods.nexus_search
            try:
                rows = find(gid, query.strip())
            except Exception as e:
                rows, err = [], f"Couldn't search for mods ({type(e).__name__})"
                return lambda: (self.modSearchReady.emit(key, query, rows), self.toast.emit(err))
            have = mods.load(gid)["mods"]
            rows = [dict(r, installed=r["id"] in have) for r in rows]
            return lambda: self.modSearchReady.emit(key, query, rows)
        self._bg(work)

    def _mod_job(self, key, label, fn, deploy=True):
        """Run fn(g, gid, progress) in the background, then put the profile into the game folder."""
        g, gid = self._mod_game(key)
        if not gid:
            return
        if deploy and self._mod_playing(g):
            return self.toast.emit(f"Close {g.title} first: mods can't change while it runs")
        self.modBusy.emit(key, label)

        def work():
            last = [0.0]

            def progress(frac):
                if frac - last[0] >= 0.05 or frac >= 1:
                    last[0] = frac
                    self._after.emit(lambda t=f"{label} {int(frac * 100)}%": self.modBusy.emit(key, t))
            msg = ""
            try:
                msg = fn(g, gid, progress) or ""
                if deploy and g.installed and g.install_path:
                    from .savebackup import prefix_for
                    mods.deploy(gid, g.install_path, prefix_for(g, _appid(g)) if mods.GAMES[gid]["kind"] == "bethesda" else "")
            except mods.ModError as e:
                msg = str(e)
            except Exception as e:
                msg = f"Mods: {type(e).__name__}: {e}"

            def done():
                self.modBusy.emit(key, "")
                if msg:
                    self.toast.emit(msg)
                self.loadMods(key, False)
            return done
        self._bg(work)

    @Slot(str, str)
    def installMod(self, key, mod_id):
        """A search result: Thunderstore installs at once (with its dependencies); Nexus needs the
        API key, and a free account is sent to the mod's files page for "Mod Manager Download"."""
        g, gid = self._mod_game(key)
        if not gid:
            return
        if mod_id.startswith("nx:"):
            acct = mods.nexus_account()
            if not acct.get("key"):
                return self.toast.emit("Add your Nexus Mods API key in the Mods page first")
            if not acct.get("premium"):
                self.openUrl(mods.nexus_files_url(gid, int(mod_id[3:])))
                return self.toast.emit("On the Nexus page, press “Mod Manager Download” on the file you want: "
                                       "Cornerplay installs it from there")

            def nexus(g, gid, progress):
                name = mods.nexus_install(gid, int(mod_id[3:]), progress=progress)
                return f"Installed {name}"
            return self._mod_job(key, "Downloading", nexus)

        def thunderstore(g, gid, progress):
            mods.ts_install(gid, mod_id[3:], progress)
            return f"Installed {mod_id.split('-', 1)[-1].replace('_', ' ')}"
        self._mod_job(key, "Downloading", thunderstore)

    @Slot(str, str)
    def updateMod(self, key, mid):
        def upd(g, gid, progress):
            m = mods.load(gid)["mods"].get(mid) or {}
            if m.get("source") == "thunderstore":
                mods.ts_install(gid, m["package"], progress, auto=bool(m.get("auto")))
            else:
                acct = mods.nexus_account()
                if not acct.get("premium"):
                    self._after.emit(lambda: self.openUrl(m.get("url", "") + "?tab=files"))
                    return "On the Nexus page, press “Mod Manager Download” on the new file"
                mods.nexus_install(gid, int(mid[3:]), progress=progress)
            getattr(self, "_mod_updates", {}).get(gid, {}).pop(mid, None)
            return f"Updated {m.get('name', '')}"
        self._mod_job(key, "Updating", upd)

    @Slot(str, str, bool)
    def toggleMod(self, key, mid, on):
        self._mod_job(key, "Applying", lambda g, gid, p: mods.set_enabled(gid, mid, on))

    @Slot(str, str)
    def removeMod(self, key, mid):
        self._mod_job(key, "Removing", lambda g, gid, p: mods.uninstall(gid, mid))

    @Slot(str, str, str)
    def modProfile(self, key, action, name):
        """action: use | new | copy | delete."""
        def run(g, gid, p):
            if action == "use":
                mods.use_profile(gid, name)
            elif action in ("new", "copy"):
                mods.new_profile(gid, name, copy=action == "copy")
            elif action == "delete":
                mods.delete_profile(gid, name)
        self._mod_job(key, "Switching profile", run)

    @Slot(str)
    def turnOffMods(self, key):
        """Every file the mods placed out of the game folder (the mods stay installed)."""
        self._mod_job(key, "Turning mods off", lambda g, gid, p: (mods.undeploy(gid), None)[1], deploy=False)

    @Slot(str, str)
    def setNexusKey(self, key, api_key):
        def work():
            try:
                info = mods.nexus_set_key(api_key)
                msg = (f"Nexus Mods: signed in as {info['name']}" + (" (Premium)" if info.get("premium") else "")) if info else "Nexus Mods key removed"
            except mods.ModError as e:
                msg = str(e)
            except Exception as e:
                msg = f"Couldn't reach Nexus Mods ({type(e).__name__})"
            return lambda: (self.toast.emit(msg), self.loadMods(key, False))
        self._bg(work)

    @staticmethod
    def _nxm_handled():
        try:
            out = subprocess.run(["xdg-mime", "query", "default", "x-scheme-handler/nxm"], capture_output=True, text=True, timeout=5)
            return out.stdout.strip() == "cornerplay-nxm.desktop"
        except (OSError, subprocess.SubprocessError):
            return False

    @Slot()
    def checkNxm(self):
        """Is Cornerplay the handler for Nexus Mods' "Mod Manager Download" links? The answer comes
        as nxmState: asking xdg-mime takes a moment, and the Mods page must not wait for it."""
        def work():
            on = self._nxm_handled()
            return lambda: self.nxmState.emit(on)
        self._bg(work)

    @Slot()
    def handleNxmLinks(self):
        """Make Cornerplay open nxm:// links: a hidden desktop entry for them, set as the default."""
        def work():
            launcher = shutil.which("cornerplay") or os.path.expanduser("~/.local/bin/cornerplay")
            apps = os.path.expanduser("~/.local/share/applications")
            os.makedirs(apps, exist_ok=True)
            with open(os.path.join(apps, "cornerplay-nxm.desktop"), "w") as f:
                f.write("[Desktop Entry]\nType=Application\nName=Cornerplay (Nexus Mods downloads)\n"
                        f"Exec={launcher} --nxm %u\nIcon=cornerplay\nNoDisplay=true\nTerminal=false\n"
                        "MimeType=x-scheme-handler/nxm;\n")
            try:
                subprocess.run(["update-desktop-database", apps], capture_output=True, timeout=20)
                subprocess.run(["xdg-mime", "default", "cornerplay-nxm.desktop", "x-scheme-handler/nxm"], capture_output=True, timeout=10)
            except (OSError, subprocess.SubprocessError):
                pass
            on = self._nxm_handled()

            def done():
                self.toast.emit("Nexus Mods' “Mod Manager Download” buttons now open in Cornerplay")
                self.nxmState.emit(on)
                self.storesChanged.emit()
            return done
        self._bg(work)

    @Slot(str)
    def openNxm(self, url):
        """An nxm:// link from Nexus Mods' website (handed over by `cornerplay --nxm`)."""
        try:
            d = mods.parse_nxm(url)
        except mods.ModError as e:
            return self.toast.emit(str(e))
        g = next((c for c in self.model.games if c.installed and mods.game_for(c.title, _appid(c)) == d["gid"]), None) \
            or next((c for c in self.model.games if mods.game_for(c.title, _appid(c)) == d["gid"]), None)
        if not g:
            return self.toast.emit(f"{mods.GAMES[d['gid']]['name']} isn't in your library")
        if not mods.nexus_key():
            return self.toast.emit("Add your Nexus Mods API key in the game's Mods page, then press the button on Nexus again")

        def nexus(g, gid, progress):
            name = mods.nexus_install(gid, d["mod"], d["file"], d["key"], d["expires"], progress)
            return f"Installed {name} for {mods.GAMES[gid]['name']}"
        self.modsOpenRequested.emit(g.key)
        self._mod_job(g.key, "Downloading", nexus)

    modsOpenRequested = Signal(str)  # key: show that game's Mods page

    # --- wishlist sales ---------------------------------------------------------
    _wishlist = []
    wishlistChanged = Signal()

    def _load_wishlist(self, force=False):
        if self.demo or not settings.get("wishlist_sales"):
            return
        steamid = settings.get("steam_id").strip() or self.stores["steam"]._recent_user()[0] or ""
        gog = self.stores["gog"]
        token_fn = gog._token if gog.logged_in() else None

        key = str(settings.get("itad_key") or "").strip()
        cut = int(settings.get("deal_alert_cut") or 50)

        def work():
            res = wishlist.get(steamid, token_fn, force, key, cut)

            def done():
                self._wishlist = res["items"]
                self.wishlistChanged.emit()
                self._announce_releases()
                self._check_price_watch()
                deals = res.get("deals") or []
                if deals:
                    self._announce_deals(deals)
                elif res["new_sales"]:
                    names = res["new_sales"]
                    self.toast.emit(f"On sale from your wishlist: {names[0]}"
                                    + (f" and {len(names) - 1} more" if len(names) > 1 else ""))
            return done
        self._bg(work)

    # --- free to keep on other stores (IsThereAnyDeal giveaways, itad.py) -----------------
    _other_free = []
    otherFreeChanged = Signal()

    def _load_other_free(self, force=False):
        key = str(settings.get("itad_key") or "").strip()
        if self.demo or not key:
            if self._other_free:
                self._other_free = []
                self.otherFreeChanged.emit()
            return

        def work():
            from . import itad
            rows = itad.giveaways(key, force)
            return lambda: (setattr(self, "_other_free", rows), self.otherFreeChanged.emit())
        self._bg(work)

    def _other_free_info(self):
        owned = {covers.norm(g.title) for g in self.model.games}
        out = []
        for r in self._other_free:
            ends = r.get("ends") or 0
            out.append(dict(r, owned=covers.norm(r["title"]) in owned,
                            when=_short_date(ends) if ends else ""))
        return out

    otherFree = Property("QVariantList", _other_free_info, notify=otherFreeChanged)

    def _announce_deals(self, deals):
        """A desktop notification (it reaches you in a game or with Cornerplay in the tray), and a toast."""
        def line(d):
            return f"{d['title']}: {d['price']} on {d['shop']} (-{d['cut']}%{', lowest ever' if d['low'] else ''})"
        title = "Wishlist deal" if len(deals) == 1 else f"{len(deals)} wishlist deals"
        body = "\n".join(line(d) for d in deals[:5]) + (f"\nand {len(deals) - 5} more" if len(deals) > 5 else "")
        self.toast.emit(f"{title}: {line(deals[0])}" + (f" and {len(deals) - 1} more" if len(deals) > 1 else ""))
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", title, body])

    def _release_calendar(self):
        """Wishlist games not out yet (or out in the last two weeks), soonest first: the Store
        page's release calendar. Dated ones first; "Coming soon" ones after."""
        owned = {covers.norm(g.title) for g in self.model.games}
        now = time.time()
        out = []
        for w in self._wishlist:
            rel = int(w.get("release") or 0)
            upcoming = w.get("soon") or rel > now
            recent = 0 < rel <= now and now - rel < 14 * 86400
            if not (upcoming or recent) or covers.norm(w["title"]) in owned:
                continue
            days = int((rel - now) // 86400) if rel else None
            exact = rel and not w.get("releaseText")
            when = (w.get("releaseText") or (_short_date(rel) if rel else _t("Coming soon")))
            if recent:
                label = _t("Out now")
            elif exact and days is not None and days <= 0:
                label = _t("Out today")
            elif exact and days == 1:
                label = _t("Tomorrow")
            elif exact and days is not None and days < 60:
                label = _t("%1 days").replace("%1", str(days))
            else:
                label = ""
            month = time.strftime("%B %Y", time.localtime(rel)) if exact else _t("Later")
            out.append(dict(w, when=when, label=label, month=month, out=bool(recent), order=rel if exact else 9e12))
        out.sort(key=lambda w: (not w["out"], w["order"], w["title"].lower()))
        return out

    releaseCalendar = Property("QVariantList", _release_calendar, notify=wishlistChanged)

    def _announce_releases(self):
        """A wishlist game came out in the last three days: say so once (a toast and a notification)."""
        now = time.time()
        seen = set(settings.get("releases_announced") or [])
        owned = {covers.norm(g.title) for g in self.model.games}
        fresh = [w for w in self._wishlist if 0 < int(w.get("release") or 0) <= now and now - int(w["release"]) < 3 * 86400
                 and not w.get("releaseText") and f"{w['store']}:{w['id']}" not in seen and covers.norm(w["title"]) not in owned]
        if not fresh:
            return
        settings.set("releases_announced", sorted(seen | {f"{w['store']}:{w['id']}" for w in fresh})[-500:])
        names = ", ".join(w["title"] for w in fresh[:3]) + (f" and {len(fresh) - 3} more" if len(fresh) > 3 else "")
        self.toast.emit(f"Out now from your wishlist: {names}")
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "Out now from your wishlist", names])

    def _wishlist_sales(self, home=True):
        owned = {covers.norm(g.title) for g in self.model.games}
        sales = [w for w in self._wishlist
                 if (w.get("discount") or (w.get("best") or {}).get("cut")) and covers.norm(w["title"]) not in owned]
        return sales

    wishlistSales = Property("QVariantList", _wishlist_sales, notify=wishlistChanged)
    wishlistSalesAll = Property("QVariantList", lambda s: s._wishlist_sales(False), notify=wishlistChanged)  # the Store page

    # --- animated art (TV mode, and the library's covers when pointed at) ----------
    animatedArtReady = Signal(str, "QVariantMap")

    @Slot(str, result="QVariantMap")
    def animatedArt(self, key):
        """Animated cover and banner (SteamGridDB, needs its key); {} until known. With the library's
        animated covers on, the cover also comes as "sheet" (covers.animated_sheet), made once in
        the background; animatedArtReady follows either."""
        sgdb = settings.get("steamgriddb_key").strip()
        g = self.model.find(key)
        if not sgdb or not g or g.id == "battlenet-app" or not (settings.get("tv_animated") or settings.get("desk_animated")):
            return {}
        hit = covers.animated_cached(key)
        sheets = bool(settings.get("desk_animated"))
        if hit is not None:
            if not sheets or not hit.get("grid") or hit["grid"] in covers.SHEET_FAILED:
                return hit
            sheet = covers.animated_sheet_cached(hit["grid"])
            if sheet:
                return dict(hit, sheet=sheet)
        pend = "anim:" + key
        if pend not in self._details_pending:
            self._details_pending.add(pend)

            def work():
                d = hit if hit is not None else (covers.animated(key, g.title, _appid(g), sgdb) or {})
                sheet = covers.animated_sheet(d["grid"]) if sheets and d.get("grid") else None
                if sheet:
                    d = dict(d, sheet=sheet)
                return lambda: (self._details_pending.discard(pend), self.animatedArtReady.emit(key, d))
            self._bg(work, self.anim_pool)  # two at a time: a screen of covers is asked for at once
        return hit or {}

    # --- achievements (Steam) --------------------------------------------------
    @Slot(str, result="QVariantMap")
    def achievements(self, key):
        """Steam or GOG achievement progress for a game; {} until known (achievementsReady follows)."""
        g = self.model.find(key)
        if g and g.store == "xbox" and os.name != "nt":
            tid = g.extra.get("title_id") or ""
            if not tid:
                return {}
            hit = achievements.cached("xbox:" + tid)
            if hit is not None:
                return hit
            pend = "ach:" + key
            if pend not in self._details_pending:
                self._details_pending.add(pend)

                def xbox_work():
                    d = achievements.xbox_fetch(tid) or {}
                    return lambda: (self._details_pending.discard(pend), self.achievementsReady.emit(key, d))
                self._bg(xbox_work)
            return {}
        if g and g.store == "gog":
            hit = achievements.cached("gog:" + g.id)
            if hit is not None:
                return hit
            pend = "ach:" + key
            if pend not in self._details_pending and self.stores["gog"].logged_in():
                self._details_pending.add(pend)

                def gog_work():
                    d = achievements.gog_fetch(self.stores["gog"], g.id) or {}
                    return lambda: (self._details_pending.discard(pend), self.achievementsReady.emit(key, d))
                self._bg(gog_work)
            return {}
        key_, steamid = settings.get("steam_api_key").strip(), settings.get("steam_id").strip()
        if not g or g.store != "steam" or not key_:
            return {}
        if not steamid:
            steamid = self.stores["steam"]._recent_user()[0] or ""
        if not steamid:
            return {}
        hit = achievements.cached(g.id)
        if hit is not None:
            return hit
        pend = "ach:" + key
        if pend not in self._details_pending:
            self._details_pending.add(pend)

            def work():
                d = achievements.fetch(g.id, key_, steamid) or {}
                return lambda: (self._details_pending.discard(pend), self.achievementsReady.emit(key, d))
            self._bg(work)
        return {}

    # --- Blizzard account (owned Battle.net games) -------------------------
    BLIZZARD_LOGIN = "https://account.battle.net/oauth2/authorization/account-settings"

    blizzardLinked = Property(bool, lambda s: battlenet.owned() is not None, notify=storesChanged)

    @Slot()
    def blizzardLink(self):
        if not self.web_login:
            self.toast.emit(f"Linking a Blizzard account needs Qt WebEngine ({pkgs.hint('webengine')})")
            return
        self.loginWeb.emit("blizzard", "Blizzard", self.BLIZZARD_LOGIN)

    @Slot(str)
    def blizzardOwned(self, payload):
        """The hidden page read the account's games: keep them and show the new ones."""
        import json
        try:
            raw = json.loads(payload)
        except ValueError:
            return self.blizzardFailed("Blizzard sent something Cornerplay could not read")
        first = battlenet.owned() is None
        games = battlenet.save_owned(raw)
        if first:
            self.loginDone.emit("blizzard", True, f"Blizzard account linked: {len(games)} games found")
        self.refresh("battlenet")

    @Slot(str)
    def blizzardFailed(self, reason):
        if battlenet.owned() is None:
            self.loginDone.emit("blizzard", False, reason)  # still in the sign-in window
        elif "expired" in reason:
            if battlenet.mark_expired():  # told once; Accounts keeps saying it
                self.toast.emit("Battle.net: Blizzard wants your password again to update your owned games. "
                                "Your games stay listed; Accounts > Battle.net > Link account when you like.")
            self.storesChanged.emit()
        else:
            self.toast.emit(f"Battle.net: {reason}")

    # --- Humble Bundle: the sign-in window hands over its session cookies ---------------
    # Asking the cookie store for everything afterwards (loadAllCookies) only brings back a few
    # cookies, not the HttpOnly session ones, so the window's cookies are collected as they are set,
    # from a clean start: the private profile outlives one sign-in.
    @Slot(QObject)
    def humbleWebStart(self, profile):
        self._humble_jar = {}
        try:
            store = profile.cookieStore()
        except (AttributeError, RuntimeError):
            self._humble_store = None
            return
        old = getattr(self, "_humble_store", None)
        if old is not None:
            for sig, fn in ((old.cookieAdded, self._humble_added), (old.cookieRemoved, self._humble_removed)):
                try:
                    sig.disconnect(fn)
                except (RuntimeError, TypeError):
                    pass
        store.deleteAllCookies()
        store.cookieAdded.connect(self._humble_added)
        store.cookieRemoved.connect(self._humble_removed)
        self._humble_store = store

    @staticmethod
    def _humble_cookie(c):
        if not c.domain().lstrip(".").endswith("humblebundle.com"):
            return None
        return bytes(c.name()).decode(), bytes(c.value()).decode()

    def _humble_added(self, c):
        kv = self._humble_cookie(c)
        if kv:
            self._humble_jar[kv[0]] = kv[1]

    def _humble_removed(self, c):
        kv = self._humble_cookie(c)
        if kv and self._humble_jar.get(kv[0]) == kv[1]:
            self._humble_jar.pop(kv[0], None)

    @Slot(QObject)
    def humbleWebDone(self, profile):
        """The Humble sign-in reached the library: sign in with the humblebundle.com cookies the
        window was given (never the password)."""
        jar = dict(getattr(self, "_humble_jar", {}) or {})
        if getattr(self, "_humble_store", None) is None:
            return self.loginDone.emit("humble", False, "Could not read the Humble sign-in; paste the cookie instead")
        if not jar:
            return self.loginDone.emit("humble", False, "Humble did not keep you signed in; try again")
        self.loginFinish("humble", "; ".join(f"{k}={v}" for k, v in jar.items()))

    # --- Steam account on the web: for every owned game without a Web API key, and Steam Family ---
    steamWebLinked = Property(bool, lambda s: steamweb.signed_in(), notify=storesChanged)
    steamWebAccount = Property(str, lambda s: steamweb.account(), notify=storesChanged)

    @Slot()
    def steamWebLink(self):
        if not self.web_login:
            self.toast.emit(f"Signing in to Steam needs Qt WebEngine ({pkgs.hint('webengine')})")
            return
        web_types()
        self.loginWeb.emit("steamweb", "Steam", steamweb.LOGIN_URL)

    @Slot()
    def steamWebUnlink(self):
        steamweb.forget()
        self._dlc_cache.clear()  # which Steam DLC you own is no longer known
        self.storesChanged.emit()
        self.refresh("steam")

    @Slot(QObject)
    def steamWebStart(self, profile):
        """Collect the Steam cookies as the sign-in window is given them (HttpOnly ones included)."""
        self._steam_jar = {}
        try:
            store = profile.cookieStore()
        except (AttributeError, RuntimeError):
            self._steam_store = None
            return
        old = getattr(self, "_steam_store", None)
        if old is not None:
            for sig, fn in ((old.cookieAdded, self._steam_added), (old.cookieRemoved, self._steam_removed)):
                try:
                    sig.disconnect(fn)
                except (RuntimeError, TypeError):
                    pass
        store.deleteAllCookies()
        store.cookieAdded.connect(self._steam_added)
        store.cookieRemoved.connect(self._steam_removed)
        self._steam_store = store

    @staticmethod
    def _steam_cookie(c):
        domain = c.domain()
        if not steamweb.ours(domain):
            return None
        return {"name": bytes(c.name()).decode(), "value": bytes(c.value()).decode(),
                "domain": domain, "path": c.path() or "/"}

    def _steam_added(self, c):
        kv = self._steam_cookie(c)
        if kv:
            self._steam_jar[(kv["domain"], kv["name"])] = kv

    def _steam_removed(self, c):
        kv = self._steam_cookie(c)
        if kv and (self._steam_jar.get((kv["domain"], kv["name"])) or {}).get("value") == kv["value"]:
            self._steam_jar.pop((kv["domain"], kv["name"]), None)

    @Slot(QObject)
    def steamWebDone(self, profile):
        """The Steam sign-in reached the account page: keep the session (never the password)."""
        jar = list((getattr(self, "_steam_jar", {}) or {}).values())

        def work():
            try:
                steamweb.save(jar)
                sid = steamweb.steamid()
                steamweb.token()  # proves Steam accepts the session
            except (steamweb.NotSignedIn, OSError) as e:
                return lambda msg=str(e): self.loginDone.emit("steamweb", False, msg)
            except Exception as e:
                steamweb.forget()
                return lambda msg=f"Steam: {type(e).__name__}": self.loginDone.emit("steamweb", False, msg)
            name = steamweb.person(sid) if sid else ""
            steamweb.save(jar, name)

            def ok():
                self._dlc_cache.clear()  # DLC lists read before now did not know which Steam DLC you own
                self.loginDone.emit("steamweb", True, "Signed in to Steam" + (f" as {name}" if name else ""))
                self.storesChanged.emit()
                self.refresh("steam")
            return ok
        self._bg(work)

    @Slot(QObject)
    def blizzardClearCookies(self, profile):
        try:
            profile.cookieStore().deleteAllCookies()
            profile.clearHttpCache()
        except (AttributeError, RuntimeError):
            pass

    @Slot()
    def blizzardUnlink(self):
        battlenet.forget_owned()
        web_types()
        self.blizzardForget.emit()
        self.toast.emit("Blizzard account unlinked")
        self.refresh("battlenet")

    @Slot()
    def refreshArtwork(self):
        """Forget the remembered art (Steam's asset list, title lookups, GOG art, Epic's game
        data age) and refresh every store, so the newest covers, banners and logos come in."""
        from .stores import gog
        for f in (covers.ASSETS_FILE, covers.CACHE_FILE, gog.META_FILE, CACHE_DIR / "epic_full_refresh.json"):
            try:
                f.unlink()
            except OSError:
                pass
        self.toast.emit("Fetching the newest artwork from every store…")
        self.refresh()

    @Slot()
    def windowActivated(self):
        """Cheap catch-up when the window gets focus: wallpaper (for desktops without a watched file)."""
        if themes.follows_wallpaper():
            self._wall_pending.start()
        self.refreshLocal()

    @Slot()
    def refreshLocal(self):
        """Cheap rescan when the window regains focus (Steam / Battle.net change outside Cornerplay)."""
        if time.time() - self._last_local > 30 and not self._pending:
            self._last_local = time.time()
            self.refresh("steam")
            self.refresh("battlenet")

    def _fetch(self, store, force=False):
        games, error = None, ""
        try:
            if store.id in ("epic", "amazon") and store.problem():
                games = []
            elif force and store.id == "epic":
                games = store.fetch(force=True)
            else:
                games = store.fetch()
        except PartialResult as e:
            games, error = e.games, str(e)
        except StoreError as e:
            error = f"{store.name}: {e}"
        except Exception as e:
            error = f"{store.name}: {type(e).__name__}: {e}"
        error = redact(error)
        if games and store.id != "custom":  # test servers, betas, soundtracks listed as games
            kept = {i: g for i, g in enumerate(games)}
            drop_side_builds(kept)
            games = list(kept.values())
        if games:
            try:
                error = error or covers.fill(games)
            except Exception as e:  # cover art is never worth failing a refresh
                error = error or redact(f"Cover lookup: {type(e).__name__}: {e}")
        self._fetched.emit(store.id, games, error)
        # The library is on screen now. Backup covers, banners and logos can take a while the
        # first time (each game is matched to Steam once), so they fill in afterwards.
        if games:
            try:
                covers.add_backup_art(games)
            except Exception:
                pass
            try:  # ratings use the Steam matches made just above
                protondb.refresh(_appid(g) for g in games if g.id != "battlenet-app")
            except Exception:
                pass
            self._after.emit(self._art_added)

    def _art_added(self):
        self.model.touch()
        self.storesChanged.emit()
        write_json(LIBRARY_CACHE, [g.to_dict() for g in self.model.games])

    def _load_couch(self):
        """Which games have local or split-screen multiplayer (couch.py), off the main thread."""
        st = self.stores.get("steam")
        if not st or self.demo:
            return

        def work():
            couch.load(st.root())
            return lambda: ([p.refilter() for p in (self.proxy, self.tvProxy, self.tvNextProxy, self.tvAllProxy)
                             if p.uses_couch()], self.storesChanged.emit())  # the others do not change
        self._bg(work)

    def _on_fetched(self, store_id, games, error):
        self._pending.discard(store_id)
        if games:
            shelves.note(store_id, [g.key for g in games])
        if store_id == "epic":
            self.epicFreeChanged.emit()  # "In your library" marks
            self._epic_free_remind()
        if store_id == "steam":
            self._load_couch()
            self._steam_progress()
        if games is not None and self.model.replace_store(store_id, games):
            write_json(LIBRARY_CACHE, [g.to_dict() for g in self.model.games])
        if store_id == "battlenet" and games is not None:
            self._bnet_progress(games)
            self._battlenet_warm()
        if error:
            self.toast.emit(error)
        self.refreshingChanged.emit()
        self.storesChanged.emit()
        self.gameChanged.emit("")
        if not self._pending:
            QTimer.singleShot(20000, self._prefetch_details)  # after the library settles; slow, in the background
            QTimer.singleShot(45000, self._refresh_save_index)
            from . import safety  # safety copies from before updates go after a week
            paths = [g.install_path for g in self.model.games if g.installed and g.install_path]
            self._sys_pool.submit(lambda: safety.prune(paths))
            if not getattr(self, "_dlc_ticking", False):
                self._dlc_ticking = True
                QTimer.singleShot(3 * 60 * 1000, self._dlc_tick)
            self.checkSteamShortcut()
            self._auto_steam()
            self._announce_updates()
            self._keepalive_start()

    # --- store sign-ins kept fresh (keepalive.py) ------------------------------------------------
    signinsChanged = Signal()
    signins = Property("QVariantMap", lambda s: dict(s._signins), notify=signinsChanged)
    _signins = {}  # store id -> "ok" / "expired" / "offline" / "skipped", from the last round

    def _keepalive_start(self):
        if self.demo or getattr(self, "_keepalive_on", False) or not settings.get("keep_signed_in"):
            return
        from . import keepalive
        self._keepalive_on = True
        QTimer.singleShot(keepalive.FIRST * 1000, self._keepalive_round)

    def _keepalive_round(self):
        from . import keepalive
        if not settings.get("keep_signed_in"):
            self._keepalive_on = False  # turned off: the next refresh starts it again once it is on
            return
        stores = {sid: st for sid, st in self.stores.items() if sid in keepalive.CHECKS}

        def work():
            try:
                res = keepalive.refresh_all(stores)
            except Exception:
                res = {}
            return lambda: self._keepalive_done(res)
        self._bg(work)

    def _keepalive_done(self, results):
        from . import keepalive
        seen = getattr(self, "_keepalive_seen", None) or keepalive.Seen()
        self._keepalive_seen = seen
        for sid in seen.news(results):
            name = self.stores[sid].name if sid in self.stores else sid
            self.toast.emit(f"{name} wants you to sign in again (Accounts > {name}), so its games start without asking")
        if results != self._signins:
            self._signins = dict(results)
            self.signinsChanged.emit()
        QTimer.singleShot(keepalive.EVERY * 1000, self._keepalive_round)

    @Slot()
    def refreshSignins(self):
        """Settings > Accounts: renew every store's sign-in now."""
        self.toast.emit("Checking your store sign-ins…")
        from . import keepalive
        stores = {sid: st for sid, st in self.stores.items() if sid in keepalive.CHECKS}

        def work():
            res = keepalive.refresh_all(stores)

            def done():
                seen = getattr(self, "_keepalive_seen", None) or keepalive.Seen()
                self._keepalive_seen = seen
                seen.news(res)
                self._signins = dict(res)
                self.signinsChanged.emit()
                bad = [self.stores[s].name for s, r in res.items() if r == keepalive.EXPIRED]
                self.toast.emit(("Sign in again: " + ", ".join(bad)) if bad else "Every store sign-in is fresh")
            return done
        self._bg(work)

    def _bnet_progress(self, games):
        """Battle.net downloads its games itself: show its progress (from product.db) on their
        tiles and in Downloads, and look again every few seconds while it downloads (a local
        file: cheap), every half minute while the Battle.net app is open."""
        busy = False
        for g in games:
            if g.key in self.procs:
                continue
            b, cur = g.extra.get("bnet_busy"), self.model.jobs.get(g.key)
            if b:
                busy = True
                new = {"kind": b["kind"], "progress": float(b["progress"]), "external": True}
                if cur != new:
                    self.model.jobs[g.key] = new
                    self.model.touch(g.key)
            elif cur and cur.get("external"):
                self.model.jobs.pop(g.key, None)
                self.model.touch(g.key)
        self.downloadsChanged.emit()
        if getattr(self, "_bnet_poll", False) or self.demo:
            return
        store = self.stores.get("battlenet")
        if busy or (store and store.launcher_exe() and battlenet.launcher_running(store)):
            self._bnet_poll = True

            def again():
                self._bnet_poll = False
                self.refresh("battlenet")
            QTimer.singleShot(4000 if busy else 30000, again)

    def _steam_progress(self):
        """The Steam client downloads its games itself (from Cornerplay's Install, Steam's own
        window or its automatic updates): show its progress, read from the app manifests, on
        their tiles and in Downloads. Every few seconds while it downloads, every 15 otherwise."""
        store = self.stores.get("steam")
        if self.demo or getattr(self, "_steam_poll", False) or not store or not store.root():
            return
        self._steam_poll = True

        def work():
            try:
                busy = store.busy()
            except Exception:
                busy = {}
            return lambda: self._steam_busy(busy)
        self._bg(work)

    def _steam_busy(self, busy):
        changed, finished = False, False
        for appid, b in busy.items():
            key = f"steam:{appid}"
            if key in self.procs:
                continue
            new = {"kind": b["kind"], "progress": float(b["progress"]), "external": True, "title": b["title"]}
            if self.model.jobs.get(key) != new:
                self.model.jobs[key] = new
                self.model.touch(key)
                changed = True
        for key, job in list(self.model.jobs.items()):
            if key.startswith("steam:") and job.get("external") and key[6:] not in busy:
                self.model.jobs.pop(key, None)
                self.model.touch(key)
                changed = finished = True
        if changed:
            self.downloadsChanged.emit()
            self.gameChanged.emit("")
        if finished:
            self.refresh("steam")  # installed now / updated: the library shows it

        def again():
            self._steam_poll = False
            self._steam_progress()
        QTimer.singleShot(3000 if busy else 15000, again)

    def _external_job(self, key):
        """A download another app runs (Steam, Battle.net): it is paused or cancelled there."""
        if (self.model.jobs.get(key) or {}).get("external"):
            g = self.model.find(key)
            self.toast.emit(f"Pause or cancel {g.title if g else 'it'} in the {g and self.stores[g.store].name or 'store'} app")
            return True
        return False

    def _announce_updates(self):
        """One toast per newly found update (not again on every refresh)."""
        found = {g.key: g.title for g in self.model.games if g.installed and g.extra.get("update")
                 and not game_options.get(g.key).get("hidden")}
        new = [t for k, t in found.items() if k not in self._updates_seen]
        self._updates_seen = set(found)
        if len(new) == 1:
            self.toast.emit(f"Update available: {new[0]}")
        elif new:
            self.toast.emit(f"{len(new)} game updates available")

    # --- sign-in ---------------------------------------------------------
    def _bg(self, fn, pool=None):
        """Run fn on a worker (of pool, else the shared one); it returns a callable to run back on
        the UI thread."""
        def work():
            try:
                done = fn()
            except StoreError as e:
                done = lambda msg=str(e): self.toast.emit(msg)
            except Exception as e:
                done = lambda msg=f"{type(e).__name__}: {e}": self.toast.emit(msg)
            if done:
                self._after.emit(done)
        (pool or self.pool).submit(work)

    web_login = False  # set by __main__ when Qt's web engine is available

    @Slot(str)
    @Slot(str, bool)
    def loginBegin(self, store_id, browser=False):
        """browser=True forces the old open-in-browser-and-paste flow."""
        store = self.stores[store_id]

        def work():
            info = store.login_begin()
            if info.get("xbox_signin") and self.web_login and not browser:
                from . import xodus  # Xbox on Linux: Microsoft's page in Cornerplay's own window
                if not xodus.backend():
                    xodus.install_backend(log=lambda *_: None)
                return lambda: (web_types(), self.xboxSignin.emit())
            if "command" in info:
                first_nexus = store_id == "xbox" and os.name != "nt" and not store.logged_in()

                def start():
                    self._detach(info["command"], info.get("env", {}), "", f"{store_id}-client")
                    if first_nexus:  # stores/xbox.py: Nexus Launcher is downloaded first (about 130 MB)
                        self.toast.emit(_t("Installing Nexus Launcher for Xbox and Game Pass (about 130 MB); it opens when ready: sign in there, then press Refresh"))
                    else:
                        self.toast.emit(f"Opening {store.name}; sign in there, then press Refresh")
                return start
            if self.web_login and not browser:
                return lambda: (web_types(), self.loginWeb.emit(store_id, store.name, info["url"]))
            return lambda: (self.loginReady.emit(store_id, info["url"], info["prompt"]))
        self._bg(work)

    # --- Xbox sign-in inside Cornerplay (xboxauth.py) -------------------------------------------
    @Slot(QObject)
    def xboxLoginStart(self, profile):
        """XboxLogin.qml is ready: start the backend's sign-in, showing its pages in that window.
        The profile gets the sign-in host's browser name and, for each page the backend opens, the
        headers it asked for (on that page's first request only)."""
        from . import xboxauth, xodus
        old = getattr(self, "_xbox_login", None)
        if old:
            old.cancel()
        try:
            from PySide6.QtWebEngineCore import QWebEngineUrlRequestInterceptor, QWebEngineUrlRequestInfo

            class Headers(QWebEngineUrlRequestInterceptor):
                pending = None

                def interceptRequest(self, info):
                    h = self.pending
                    if (h is not None and info.resourceType() == QWebEngineUrlRequestInfo.ResourceType.ResourceTypeMainFrame
                            and xboxauth.trusted(info.requestUrl().toString())):
                        self.pending = None
                        for k, v in h.items():
                            info.setHttpHeader(QByteArray(k.encode()), QByteArray(v.encode()))
            self._xbox_headers = Headers(profile)
            profile.setUrlRequestInterceptor(self._xbox_headers)
            profile.setHttpUserAgent(xboxauth.USER_AGENT)
        except (ImportError, AttributeError, RuntimeError, TypeError):
            self._xbox_headers = None
        exe = xodus.backend()
        if not exe:
            self.loginDone.emit("xbox", False, _t("The Xbox backend could not be downloaded: check the connection"))
            return

        def on_open(session, url, headers):
            def show():
                if self._xbox_headers is not None:
                    self._xbox_headers.pending = headers
                self.xboxAuthOpen.emit(session, url)
            self._after.emit(show)

        def on_done(ok, message):
            def work():
                if ok:
                    xodus.read_profile(force=True)
                    from . import nexus
                    nexus.owned(force=True)
                    tag = nexus.gamertag()

                    def done():
                        self.loginDone.emit("xbox", True, f"Signed in to Xbox as {tag}" if tag else "Signed in to Xbox")
                        self.refresh("xbox")
                    return done
                return lambda: self.loginDone.emit("xbox", False, message)
            self._bg(work)

        self._xbox_login = xboxauth.Login(
            exe, on_open,
            lambda session, ctx: self._after.emit(lambda: self.xboxAuthContext.emit(session, xboxauth.context_script(ctx))),
            lambda session: self._after.emit(lambda: self.xboxAuthClose.emit(session)),
            on_done)
        try:
            self._xbox_login.start()
        except OSError as e:
            self.loginDone.emit("xbox", False, f"The Xbox backend could not start: {e}")

    @Slot(int, str)
    def xboxAuthNotify(self, session, payload):
        login = getattr(self, "_xbox_login", None)
        if login:
            login.notify(session, payload)

    @Slot(int)
    def xboxAuthCancel(self, session):
        login = getattr(self, "_xbox_login", None)
        if login:
            login.cancel(session)

    @Slot(str, result=bool)
    def xboxAuthTrusted(self, url):
        from .xboxauth import trusted
        return trusted(url)

    @Slot(str, str)
    def loginFinish(self, store_id, text):
        store = self.stores[store_id]

        def work():
            try:
                store.login_finish(text)
            except StoreError as e:
                return lambda msg=str(e): self.loginDone.emit(store_id, False, msg)

            def ok():
                self.loginDone.emit(store_id, True, f"Signed in to {store.name}")
                self.refresh(store_id)
            return ok
        self._bg(work)

    @Slot(str)
    def logout(self, store_id):
        store = self.stores[store_id]

        def work():
            store.logout()
            return lambda: (self.toast.emit(f"Signed out of {store.name}"), self.refresh(store_id))
        self._bg(work)

    # --- games -----------------------------------------------------------
    @Slot(str, result="QVariantMap")
    def game(self, key):
        return self.model.as_dict(key)

    @Slot(str, int, result="QVariantList")
    def quickFind(self, query, limit):
        """Ctrl+K: the games the query finds best, best first (recently played breaks ties)."""
        query = (query or "").strip()
        if not query:
            return []
        found = []
        for group in self.model.groups:
            if self.model.is_hidden(group):
                continue
            g = self.model.rep(group)
            sc = max(search.score(query, c.title) for c in group)
            if sc:
                found.append((sc, self.model.group_value(group, "lastPlayed"), g))
        found.sort(key=lambda x: (-x[0], -x[1], x[2].title.lower()))
        return [{"key": g.key, "title": g.title, "store": g.store, "storeName": self.stores[g.store].name,
                 "covers": self.model.value(g, "covers"), "installed": g.installed}
                for _, _, g in found[:max(1, limit)]]

    @Slot(str, result="QVariantMap")
    def gameSessions(self, key):
        """A game's page: its last sessions (newest first) and the hours of the last 30 days,
        from the sessions Cornerplay saw (playtime.sessions())."""
        group = self.model.group_of(key) or ([self.model.find(key)] if self.model.find(key) else [])
        keys = {g.key for g in group}
        log = sorted((s for s in playtime.sessions() if s[0] in keys), key=lambda s: -s[1])
        month_ago = time.time() - 30 * 86400
        recent = [{"when": _short_date(s[1]), "minutes": max(1, int((s[2] - s[1]) // 60)),
                   "hour": time.strftime("%H:%M", time.localtime(s[1]))} for s in log[:6]]
        month = sum(max(0, s[2] - max(s[1], month_ago)) for s in log if s[2] > month_ago)
        return {"recent": recent, "count": len(log), "monthHours": round(month / 3600, 1)}

    @Slot(result="QVariantList")
    def jobList(self):
        """Installs, updates and the like under way or waiting, for TV mode's quick access."""
        out = []
        for key, job in list(self.model.jobs.items()):
            g = self.model.as_dict(key)
            out.append({"key": key, "title": g.get("title") or key, "job": job.get("kind", ""),
                        "progress": float(job.get("progress", -1.0)), "detail": job_detail(job)})
        return out

    def _env(self, extra):
        env = QProcessEnvironment.systemEnvironment()
        for k, v in extra.items():
            env.insert(k, v)
        return env

    def _detach(self, argv, env, cwd, log_name):
        p = QProcess()
        p.setProgram(argv[0])
        p.setArguments(argv[1:])
        p.setProcessEnvironment(self._env(env))
        if cwd and os.path.isdir(cwd):
            p.setWorkingDirectory(cwd)
        log = str(LOG_DIR / (re.sub(r"[^A-Za-z0-9_.-]", "_", log_name) + ".log"))
        p.setStandardOutputFile(log)
        p.setStandardErrorFile(log)
        result = p.startDetached()
        return result[0] if isinstance(result, tuple) else bool(result)

    cloudSaveStores = Property("QVariantList", lambda s: list(saves.SUPPORTED), constant=True)
    hasGamescope = Property(bool, lambda s: bool(shutil.which("gamescope")), constant=True)
    languages = Property("QVariantList", lambda s: [{"label": n, "value": c} for c, n in LANGUAGES.items()], constant=True)
    retroProblem = Property(str, lambda s: s.stores["retro"].problem(), notify=settingsChanged)

    @Slot(str)
    def addRomFolder(self, url):
        path = QUrl(url).toLocalFile() if url.startswith("file:") else url
        if not path or not os.path.isdir(path):
            return
        dirs = [d for d in (settings.get("rom_dirs") or []) if d != path] + [path]
        settings.set("rom_dirs", dirs)
        self.settingsChanged.emit()
        self.refresh("retro")

    def _light(self):
        """Light mode skips per-cover GPU effects, blur and animations, for older PCs."""
        mode = settings.get("performance")
        if mode in ("light", "full"):
            return mode == "light"
        from .osinfo import total_ram_gb
        ram_gb = total_ram_gb()
        from PySide6.QtQuick import QQuickWindow, QSGRendererInterface
        software = QQuickWindow.graphicsApi() == QSGRendererInterface.GraphicsApi.Software
        return software or (os.cpu_count() or 2) <= 2 or ram_gb < 6

    # Nothing slides, zooms or drifts: Light mode, or Reduce motion (Accessibility).
    still = Property(bool, lambda s: bool(settings.get("a11y_motion")) or s.light, notify=settingsChanged)

    @Slot(str)
    def say(self, text):
        """TV mode reads out what is selected (Accessibility > Read aloud): speech.py."""
        if settings.get("a11y_speak") and text and not self.demo:
            from . import speech
            speech.say(text)

    speechChanged = Signal()
    speechAvailable = Property(bool, lambda s: __import__("cornerplay.speech", fromlist=["x"]).available(), notify=speechChanged)
    canGetVoice = Property(bool, lambda s: __import__("cornerplay.speech", fromlist=["x"]).can_fetch(), constant=True)

    @Slot()
    def getVoice(self):
        """Read aloud with nothing installed: download Cornerplay's own eSpeak NG (speech.py)."""
        if self._sys_busy.__contains__("voice"):
            return
        self._sys_busy.add("voice")
        self.systemChanged.emit()
        self.toast.emit("Downloading a voice (10 MB)…")

        def work():
            from . import speech
            try:
                speech.fetch()
                msg = "Voice ready: Read aloud works now"
            except Exception as e:
                msg = f"Could not get a voice: {e}"

            def done():
                self._sys_busy.discard("voice")
                self.systemChanged.emit()
                self.speechChanged.emit()
                self.toast.emit(msg)
                if "ready" in msg:
                    self.say(_t("Read aloud is on"))
            return done
        self._bg(work)

    light = Property(bool, lambda s: s._per_settings["light"] if "light" in s._per_settings
                     else s._per_settings.setdefault("light", s._light()), notify=settingsChanged)

    def _demo_refuses(self):
        """--demo runs in a throwaway home (__main__.demo_home); what reaches past it (this PC's
        system, the Cornerplay install itself, the Flatpak's host) is refused there."""
        if self.demo:
            self.toast.emit("Demo mode: nothing on this PC is changed")
        return self.demo

    def _guard(self, key):
        g = self.model.find(key)
        if not g:
            return None, None
        if self.demo:
            self.toast.emit("Demo mode: nothing is really launched or installed")
            return None, None
        return g, self.stores[g.store]

    @Slot(result="QVariantMap")
    def battery(self):
        """The first battery's charge (Steam Deck, laptops) for TV mode's top bar; {} on desktops."""
        for dev in sorted(Path("/sys/class/power_supply").glob("*")):
            try:
                if (dev / "type").read_text().strip() != "Battery" or (dev / "scope").exists():
                    continue  # "scope" marks a controller's or mouse's battery
                level = int((dev / "capacity").read_text().strip())
                status = (dev / "status").read_text().strip()
            except (OSError, ValueError):
                continue
            return {"level": level, "charging": status in ("Charging", "Full")}
        return {}

    @Slot(str, result=str)
    def launchTarget(self, key):
        """Which copy Play should start: the only installed one, or the user's pick. "" = ask."""
        group = self.model.group_of(key)
        installed = [g.key for g in group if g.installed]
        if len(installed) == 1:
            return installed[0]
        if group and installed:
            prefer = game_options.get(self.model.group_id(group[0])).get("prefer", "")
            if prefer in installed:
                return prefer
        return ""

    @Slot(str, bool)
    def setHidden(self, key, hidden):
        """Hide or show a game; every store's copy of it goes together."""
        group = self.model.group_of(key)
        for g in group:
            # Unhiding a game Steam hides stores False, so it stays shown here (Steam is not changed).
            game_options.set(g.key, "hidden", True if hidden else (False if g.extra.get("steam_hidden") else None))
        self.proxy.refilter()
        self.storesChanged.emit()
        self.gameChanged.emit(key)
        title = group[0].title if group else "Game"
        self.toast.emit(f"{title} hidden. Find it under Hidden games." if hidden else f"{title} is back in your library")

    # --- people and sync ------------------------------------------------------------
    profilesChanged = Signal()
    syncChanged = Signal()

    profiles = Property("QVariantList", lambda s: personal.profiles(), notify=profilesChanged)
    profile = Property(str, lambda s: personal.current(), notify=profilesChanged)

    def _personal_reloaded(self):
        self.model.played = playtime.load()
        self.model.generation += 1
        self._refilter_all()
        self.profilesChanged.emit()

    @Slot(str)
    def switchProfile(self, name):
        if name == personal.current():
            return
        if family.limited(personal.current()) and family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("switch", name)  # leaving a limited person takes the PIN
            return
        self._do_switch(name)

    def _do_switch(self, name):
        personal.switch(name)
        self._family_unlocked = False
        _FAMILY["only"] = family.rules(name)["only"]
        self._personal_reloaded()
        self.familyChanged.emit()
        self.toast.emit(f"Hi {name}: your favourites, collections and stats")

    # --- family limits (family.py) -----------------------------------------------------------
    pinNeeded = Signal(str, str)   # what for ("switch", "family"), and its argument (a person)
    familyChanged = Signal()
    _family_unlocked = False

    def _family_info(self):
        return {"people": [dict(family.rules(p), name=p, limited=family.limited(p)) for p in personal.profiles()],
                "hasPin": family.has_pin(), "unlocked": self._family_unlocked or not family.has_pin(),
                "limitedNow": family.limited(personal.current())}

    familyInfo = Property("QVariantMap", _family_info, notify=familyChanged)

    @Slot(str, str, str, result=bool)
    def enterPin(self, pin, what, arg):
        """The PIN typed for `what`: carries on with it when right."""
        if not family.pin_ok(pin):
            wait = family.pin_wait()
            self.toast.emit(_t("Too many wrong PINs: try again in %1 s").replace("%1", str(wait)) if wait
                            else _t("That PIN is not right"))
            return False
        self._family_unlocked = True
        self.familyChanged.emit()
        if what == "switch" and arg:
            self._do_switch(arg)
        return True

    @Slot(str, int, str, str)
    def setFamily(self, person, limit, bedtime, only):
        if family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("family", person)
            return
        family.set_rules(person, limit, bedtime, only)
        _FAMILY["only"] = family.rules(personal.current())["only"]
        self._refilter_all()
        self.familyChanged.emit()

    @Slot(str, result=bool)
    def setFamilyPin(self, pin):
        """A new PIN ("" removes it); needs the old one first (enterPin) when there is one."""
        if family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("family", "")
            return False
        if pin and (not pin.isdigit() or len(pin) < 4):
            self.toast.emit(_t("A PIN is 4 or more digits"))
            return False
        family.set_pin(pin)
        self._family_unlocked = False
        self.familyChanged.emit()
        self.toast.emit(_t("PIN saved") if pin else _t("PIN removed"))
        return True

    def _family_running(self):
        return [v.get("since", 0) for v in list(self._playing.values()) + list(self._steam_playing.values())]

    def _family_block(self):
        """Why the current person may not start a game now ("" when they may)."""
        who = personal.current()
        if not family.limited(who):
            return ""
        why = family.blocked(who, playtime.sessions(), running_since=self._family_running())
        return {"bedtime": _t("It is past bedtime: games are done for today"),
                "limit": _t("Today's play time is used up")}.get(why, "")

    def _check_family(self):
        """While a limited person plays: a warning five minutes before, then the games close."""
        who = personal.current()
        if not self._now_playing() or not family.limited(who):
            self._family_warned = False
            return
        left = family.minutes_left(who, playtime.sessions(), running_since=self._family_running())
        if left is None:
            return
        if left <= 0:
            for p in list(self._now_playing()):
                self.quitGame(p["key"], False)
            msg = _t("Play time is over for today")
            self.toast.emit(msg)
            self._notify(_t("Family limits"), msg)
        elif left <= 5 and not getattr(self, "_family_warned", False):
            self._family_warned = True
            msg = _t("%1 minutes of play left: time to save").replace("%1", str(max(1, round(left))))
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Family limits"), msg])

    # --- play on another screen (stream.py) ----------------------------------------------
    def _sun_login(self):
        d = read_json(CONFIG_DIR_STREAM / "sunshine-login.json") or {}
        return d if d.get("username") else None

    def _sun_save_login(self, username, password):
        from .config import write_private
        write_private(CONFIG_DIR_STREAM / "sunshine-login.json", json.dumps({"username": username, "password": password}))

    sunshineChanged = Signal()
    sunshine = Property("QVariantMap", lambda s: s._sunshine, notify=sunshineChanged)
    _sunshine = {}

    @Slot()
    def refreshSunshine(self):
        """This PC hosts: is Sunshine installed and running, can Cornerplay sign in to it, which
        devices are paired; and this PC plays: is Moonlight there."""
        def work():
            from . import stream
            st = {"kind": stream.sunshine_kind(), "running": False, "login": False, "needLogin": False,
                  "devices": [], "username": "", "installCmd": "", "installNote": "",
                  "moonlight": bool(stream.moonlight()), "moonlightCmd": pkgs.install_command("moonlight"),
                  "backend": stream.display_backend()}
            if not st["kind"]:
                st["installCmd"] = pkgs.install_command("sunshine")
                st["installNote"] = pkgs.note("sunshine")
            else:
                st["running"] = stream.sunshine_running()
                fixed = False
                try:  # address_family = both with no IPv6 here: Sunshine crashes as each stream starts
                    fixed = stream.fix_conf()
                except (OSError, subprocess.SubprocessError):
                    pass
                if fixed:
                    if st["running"]:
                        stream.restart_sunshine(self._sun_login())
                    st["fixedConf"] = True
            login = self._sun_login()
            if st["running"] and not login and not stream.has_login():
                # Sunshine's first run: give its web page a login Cornerplay keeps (shown in Settings).
                import secrets
                user, pw = "cornerplay", secrets.token_urlsafe(12)
                try:
                    stream.create_login(user, pw)
                    self._sun_save_login(user, pw)
                    login = {"username": user, "password": pw}
                except RuntimeError:
                    pass
            if st["running"] and login:
                try:
                    st["devices"] = stream.paired_devices(login)
                    st["login"], st["username"] = True, login["username"]
                except RuntimeError:
                    st["needLogin"] = True
            elif st["running"]:
                st["needLogin"] = True

            def done():
                self._sunshine = st
                self.sunshineChanged.emit()
                if st.get("fixedConf"):
                    self.toast.emit("Sunshine was set to use IPv6, which this network does not have, "
                                    "so streams would crash. Cornerplay switched it to IPv4.")
            return done
        self._bg(work)

    @Slot()
    def startSunshine(self):
        def work():
            from . import stream
            try:
                unit = stream.start_sunshine()
            except RuntimeError as e:
                return lambda msg=str(e): (self.toast.emit(f"Sunshine: {msg}"), self.refreshSunshine())
            msg = "Sunshine is running" + (" and starts with the desktop" if unit else "")
            return lambda: (self.toast.emit(msg), self.refreshSunshine())
        self._bg(work)

    @Slot(str, str)
    def setSunshineLogin(self, username, password):
        """The login of Sunshine's web page, when it had one before Cornerplay (checked first)."""
        def work():
            from . import stream
            login = {"username": username.strip(), "password": password}
            try:
                stream.paired_devices(login)
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(msg)
            self._sun_save_login(login["username"], password)
            return lambda: (self.toast.emit("Signed in to Sunshine"), self.refreshSunshine())
        self._bg(work)

    @Slot(result=str)
    def sunshinePassword(self):
        return (self._sun_login() or {}).get("password", "")

    @Slot(str, str)
    def pairDevice(self, pin, name):
        """Accept the Moonlight that shows this PIN (this PC hosts)."""
        def work():
            from . import stream
            try:
                stream.pair_device(pin, name, self._sun_login() or {})
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(f"Not paired: {msg}")
            return lambda: (self.toast.emit(f"Paired with {name.strip() or 'Moonlight'}"), self.refreshSunshine())
        self._bg(work)

    @Slot(str, str)
    def unpairDevice(self, uuid, name):
        def work():
            from . import stream
            stream.unpair_device(uuid, self._sun_login() or {})
            return lambda: (self.toast.emit(f"{name} can no longer stream from this PC"), self.refreshSunshine())
        self._bg(work)

    @Slot()
    def openSunshinePage(self):
        from . import stream
        QDesktopServices.openUrl(QUrl(f"https://localhost:{stream.API_PORT}"))

    def _sunshine_art(self, key, urls):
        """A PNG of the game's cover for Sunshine (Moonlight shows it), or ""."""
        from PySide6.QtGui import QImage
        out = DATA_DIR_STREAM / "sunshine-art" / (re.sub(r"[^A-Za-z0-9_.-]", "_", key) + ".png")
        if out.exists():
            return str(out)
        for url in urls or []:
            try:
                if url.startswith(("http://", "https://")):
                    import urllib.request
                    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Cornerplay"}), timeout=15) as r:
                        data = r.read(8 << 20)
                else:
                    data = Path(url.removeprefix("file://")).read_bytes()
            except (OSError, ValueError):
                continue
            img = QImage.fromData(data)
            if img.isNull():
                continue
            out.parent.mkdir(parents=True, exist_ok=True)
            if img.width() > 600:
                img = img.scaledToWidth(600, Qt.SmoothTransformation)
            if img.save(str(out), "PNG"):
                return str(out)
        return ""

    @Slot()
    def addToSunshine(self):
        """This PC hosts: TV mode, your favourites and your recently played installed games (with
        their covers) in Sunshine's app list, for Moonlight on the TV, the laptop or the Deck."""
        m = self.model
        groups = [g for g in m.groups if not m.is_hidden(g) and any(x.installed for x in g)]
        favs = [g for g in groups if shelves.in_group(g, shelves.FAV)]
        recent = sorted((g for g in groups if g not in favs and m.group_value(g, "lastPlayed")),
                        key=lambda g: -m.group_value(g, "lastPlayed"))
        pick = (favs + recent)[:30]
        games = [{"key": self.launchTarget(m.rep(g).key) or m.rep(g).key, "title": m.rep(g).title,
                  "covers": _covers(m.rep(g))} for g in pick]
        icon = str(Path(__file__).parent / "icons" / "app" / "cornerplay-256.png")
        fit = settings.get("stream_fit", True) is not False

        def work():
            from . import stream
            for g in games:
                g["image"] = self._sunshine_art(g["key"], g.pop("covers"))
            try:
                n = stream.add_to_sunshine(games, icon if os.path.exists(icon) else "", fit)
            except Exception as e:  # unreadable JSON, no permission, the host's shell failing
                return lambda msg=str(e): self.toast.emit(f"Not added to Sunshine: {msg}")
            what = "Cornerplay's TV mode" + (f" and {n - 1} game{'s' if n > 2 else ''}" if n > 1 else "")
            if stream.sunshine_running():
                stream.restart_sunshine(self._sun_login())
                return lambda: self.toast.emit(f"Added {what} to Sunshine")
            return lambda: self.toast.emit(f"Added {what} to Sunshine. Start Sunshine to see them in Moonlight.")
        self._bg(work)

    # --- Play on TV: one game, ready for Moonlight on the TV, phone or tablet ----------------------
    tvPlayChanged = Signal()
    tvPlay = Property("QVariantMap", lambda s: dict(s._tv_play), notify=tvPlayChanged)
    _tv_play = {}
    MOONLIGHT_URL = "https://moonlight-stream.org"

    def _set_tv_play(self, **st):
        self._tv_play = st
        self.tvPlayChanged.emit()

    @Slot(str)
    def playOnTv(self, key):
        """Start Sunshine if needed, put this game in Moonlight's list, and say how to connect:
        this PC's name and address, a QR code to get Moonlight, and the PIN step the first time."""
        target = self.launchTarget(key) or key
        g = self.model.find(target)
        if not g or not g.installed:
            self.toast.emit("Install the game first, then it can play on the TV")
            return
        if self.demo:
            self._set_tv_play(key=key, title=g.title, phase="ready", host="demo-pc", addresses=["192.168.1.20"],
                              devices=[], qr="", moonlight=self.MOONLIGHT_URL)
            return
        self._set_tv_play(key=key, title=g.title, phase="working", message="")
        game = {"key": g.key, "title": g.title, "covers": _covers(g)}

        def work():
            from . import remote, stream
            base = {"key": key, "title": g.title, "moonlight": self.MOONLIGHT_URL}
            if not stream.sunshine_kind():
                st = dict(base, phase="install", installCmd=pkgs.install_command("sunshine"), installNote=pkgs.note("sunshine"))
                return lambda: self._set_tv_play(**st)
            try:
                if not stream.sunshine_running():
                    stream.start_sunshine()
                login = self._sun_login()
                if not login and not stream.has_login():  # Sunshine's first run: a login Cornerplay keeps
                    import secrets
                    user, pw = "cornerplay", secrets.token_urlsafe(12)
                    stream.create_login(user, pw)
                    self._sun_save_login(user, pw)
                    login = {"username": user, "password": pw}
                game["image"] = self._sunshine_art(game["key"], game.pop("covers"))
                stream.ensure_game(game, login)
                devices = stream.paired_devices(login) if login else []
            except Exception as e:  # Sunshine missing pieces, a refused login, a broken apps.json
                st = dict(base, phase="error", message=str(e))
                return lambda: self._set_tv_play(**st)
            import socket
            svg = remote.qr_svg(self.MOONLIGHT_URL)
            qr = ("data:image/svg+xml;utf8," + QUrl.toPercentEncoding(svg).data().decode()) if svg else ""
            st = dict(base, phase="ready", host=socket.gethostname(), addresses=stream.lan_addresses(),
                      devices=devices, qr=qr)
            return lambda: self._set_tv_play(**st)
        self._bg(work)

    @Slot(str, str)
    def tvPair(self, pin, name):
        """The PIN Moonlight shows the first time it connects: pairs it, then Play on TV again."""
        key = self._tv_play.get("key", "")

        def work():
            from . import stream
            try:
                stream.pair_device(pin, name or "TV", self._sun_login() or {})
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(f"Not paired: {msg}")
            return lambda: (self.toast.emit(f"Paired with {name.strip() or 'Moonlight'}"), key and self.playOnTv(key))
        self._bg(work)

    @Slot()
    def closeTvPlay(self):
        self._set_tv_play()

    @Slot()
    def wakePc(self):
        from . import stream
        mac = str(settings.get("stream_mac") or "").strip()
        try:
            stream.wake(mac)
            self.toast.emit(f"Woke {settings.get('stream_pc') or 'the gaming PC'} (it can take a few seconds to start)")
        except (ValueError, OSError) as e:
            self.toast.emit(f"Could not wake it: {e}")

    def _stream_size(self):
        """The stream's size for this PC's screen (Settings > Stream at), or () for Moonlight's own."""
        from . import stream
        want = str(settings.get("stream_size", "screen") or "")
        if not want:
            return ()
        real = stream.screen_mode()   # the compositor's real pixels; Qt rounds fractional scales
        if real:
            w, h, fps = real
        else:
            scr = QGuiApplication.primaryScreen()
            if scr is None:
                return ()
            dpr = scr.devicePixelRatio()
            w, h = round(scr.size().width() * dpr), round(scr.size().height() * dpr)
            fps = scr.refreshRate() or 60
        if want in ("1080", "1440", "2160"):
            target = int(want)
            if h > target:
                w, h = round(w * target / h), target
        return stream.stream_size(w, h, fps)

    pairPinChanged = Signal()
    pairPin = Property(str, lambda s: s._pair_pin, notify=pairPinChanged)
    _pair_pin = ""

    @Slot()
    def pairWithPc(self):
        """This PC plays: Moonlight pairs with the gaming PC using a PIN shown here, to type on the
        gaming PC (Cornerplay > Settings > Pair a device, or Sunshine's page)."""
        from . import stream
        pc = str(settings.get("stream_pc") or "").strip()
        pin = stream.new_pin()
        try:
            cmd = stream.pair_argv(pc, pin)
        except RuntimeError as e:
            self.toast.emit(str(e))
            return
        self._pair_pin = pin
        self.pairPinChanged.emit()

        def work():
            mac = str(settings.get("stream_mac") or "").strip()
            if mac:
                try:
                    stream.wake(mac)
                except (ValueError, OSError):
                    pass
            try:
                r = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
                ok = r.returncode == 0
                err = (r.stderr or r.stdout).strip().splitlines()
            except subprocess.TimeoutExpired:
                ok, err = False, ["the PIN was not typed in time"]

            def done():
                self._pair_pin = ""
                self.pairPinChanged.emit()
                self.toast.emit(f"Paired with {pc}" if ok else f"Not paired: {err[-1] if err else 'Moonlight gave up'}")
                if ok:
                    self.loadHostApps()
            return done
        self._bg(work)

    hostAppsChanged = Signal()
    hostApps = Property("QVariantMap", lambda s: s._host_apps, notify=hostAppsChanged)
    _host_apps = {}

    @Slot()
    def loadHostApps(self):
        """This PC plays: what the gaming PC offers through Sunshine (TV mode, games)."""
        pc = str(settings.get("stream_pc") or "").strip()
        self._host_apps = {"pc": pc, "busy": True, "apps": [], "error": ""}
        self.hostAppsChanged.emit()

        def work():
            from . import stream
            try:
                apps, err = stream.list_apps(pc), ""
            except (RuntimeError, OSError, subprocess.TimeoutExpired) as e:
                apps, err = [], str(e) or "the gaming PC did not answer"

            def done():
                self._host_apps = {"pc": pc, "busy": False, "apps": apps, "error": err}
                self.hostAppsChanged.emit()
            return done
        self._bg(work)

    @Slot()
    def streamFromPc(self):
        """Wake the gaming PC (when its MAC address is set) and stream its Cornerplay TV mode."""
        self.streamApp("")

    @Slot(str)
    def streamApp(self, app_name):
        """Stream one of the gaming PC's apps ("" = Cornerplay's TV mode) at this screen's size."""
        pc = str(settings.get("stream_pc") or "").strip()
        mac = str(settings.get("stream_mac") or "").strip()
        size = self._stream_size()

        def work():
            from . import stream
            if mac:
                try:
                    stream.wake(mac)
                except (ValueError, OSError):
                    pass
            try:
                cmd = stream.stream_argv(pc, app_name or stream.TV_APP, size)
            except RuntimeError as e:
                return lambda msg=str(e): self.toast.emit(msg)

            def start():
                # Detached, so the stream outlives Cornerplay; its log is watched for a while because
                # Moonlight exits 0 (or sits on its own error dialog) when the stream never starts.
                LOG_DIR.mkdir(parents=True, exist_ok=True)
                log = LOG_DIR / "moonlight.log"
                p = QProcess()
                p.setProgram(cmd[0])
                p.setArguments(cmd[1:])
                p.setStandardOutputFile(QProcess.nullDevice())
                p.setStandardErrorFile(str(log))
                ok = p.startDetached()
                ok = ok[0] if isinstance(ok, tuple) else ok   # PySide6 versions differ
                if not ok:
                    self.toast.emit("Moonlight did not start")
                    return
                what = f"{app_name} from {pc}" if app_name else f"from {pc}"
                self.toast.emit(f"Streaming {what}…")
                self._watch_stream(log, pc, app_name or stream.TV_APP)
            return start
        self._bg(work)

    def _watch_stream(self, log, pc, name, polls=120):
        """Read Moonlight's log for a minute (every half second): its first "Critical" line is a
        stream that did not start, and says why; a stream that got going ends the watch."""
        def poll(left=polls):
            try:
                text = log.read_text(errors="replace")
            except OSError:
                text = ""
            for line in text.splitlines():
                if "Critical" in line:
                    problem = line.split("Critical:", 1)[-1].strip()
                    if "Failed to find application" in problem:
                        self.toast.emit(f"{pc} does not offer {name} yet: on it, open Cornerplay > Settings > Advanced > Add Cornerplay to Sunshine")
                    else:
                        self.toast.emit(f"Stream did not start: {problem}")
                    return
            if "Received first video packet" in text or left <= 0:
                return
            QTimer.singleShot(500, lambda: poll(left - 1))
        QTimer.singleShot(500, poll)


    # --- TV mode's system controls (syscontrol.py), like SteamOS's quick access ---------
    systemChanged = Signal()
    system = Property("QVariantMap", lambda s: dict(s._system, busy=sorted(s._sys_busy)), notify=systemChanged)

    def _sys(self, fn, busy="", refresh=True, scan=False):
        """Run fn on the system worker, then read the state again. busy names what is working
        (a row shows a spinner-like "…" meanwhile). fn may return a message for a toast.
        Demo mode reads the PC but never changes it."""
        if self.demo:
            fn = None
        if busy:
            self._sys_busy.add(busy)
            self.systemChanged.emit()

        def work():
            try:
                msg = fn() if fn else None
            except Exception as e:
                msg = f"{type(e).__name__}: {e}"
            fresh = syscontrol.state(scan) if refresh else None

            def done():
                self._sys_busy.discard(busy)
                if fresh is not None:
                    nearby = self._system.get("nearby", [])
                    self._system = dict(fresh, nearby=[d for d in nearby
                                                       if d["mac"] not in {x["mac"] for x in fresh.get("bluetooth", {}).get("devices", [])}])
                if isinstance(msg, str) and msg:
                    self.toast.emit(msg)
                self.systemChanged.emit()
            self._after.emit(done)
        self._sys_pool.submit(work)

    @Slot()
    def refreshSystem(self):
        self._sys(None)

    @Slot()
    def scanNetworks(self):
        self._sys(None, busy="wifi-scan", scan=True)

    @Slot(str, "QVariant")
    def setSystem(self, what, value):
        """One control: volume, muted, mic, output, brightness, wifi, bluetooth, power, or a
        gamescope setting (gs_*). The menus show the new value at once; the PC follows."""
        s = self._system
        if what == "volume":
            value = max(0, min(100, int(value)))
            s.setdefault("audio", {}).update(volume=value, muted=False if value > 0 else s.get("audio", {}).get("muted", False))
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_volume(value) else "Could not change the volume", refresh=False)
        elif what == "muted":
            s.setdefault("audio", {})["muted"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_muted(bool(value)) and None, refresh=False)
        elif what == "mic":
            s.setdefault("audio", {})["micMuted"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_mic_muted(bool(value)) and None, refresh=False)
        elif what == "output":
            s.setdefault("audio", {})["output"] = str(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_output(str(value)) else "Could not switch the sound output")
        elif what == "brightness":
            s["brightness"] = max(5, min(100, int(value)))
            self.systemChanged.emit()
            self._sys(lambda: syscontrol.set_brightness(int(value)) and None, refresh=False)
        elif what == "wifi":
            s.setdefault("network", {})["wifi"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_wifi(bool(value)) else "Could not switch Wi-Fi", busy="wifi")
        elif what == "bluetooth":
            s.setdefault("bluetooth", {})["on"] = bool(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_bluetooth(bool(value)) else "Could not switch Bluetooth", busy="bluetooth")
        elif what == "power":
            s.setdefault("power", {})["profile"] = str(value)
            self.systemChanged.emit()
            self._sys(lambda: None if syscontrol.set_power_profile(str(value)) else "Could not change the power mode")
        elif what.startswith("gs_"):
            if what != "gs_refresh":
                self.setSetting(what, value)  # remembered, and set again in the next session
            gs = s.get("gamescope", {})
            field = {"gs_fps_limit": "fpsLimit", "gs_filter": "filter", "gs_scaler": "scaler", "gs_sharpness": "sharpness",
                     "gs_tearing": "tearing", "gs_hdr": "hdr", "gs_refresh": "refreshTarget"}.get(what)
            if field and gs:
                gs[field] = value
                self.systemChanged.emit()
            atom = gs.get("refreshAtom", "") if what == "gs_refresh" else ""
            self._sys(lambda: None if syscontrol.gs_apply(what, value, atom) else "gamescope did not take the change",
                      refresh=what in ("gs_hdr", "gs_refresh"))

    @Slot(str, str, bool)
    def wifiConnect(self, ssid, password, saved):
        def work():
            why = syscontrol.connect_wifi(ssid, password, saved)
            return f"Connected to {ssid}" if not why else f"Could not connect to {ssid}: {why}"
        self._sys(work, busy="wifi:" + ssid)

    @Slot(str)
    def wifiDisconnect(self, ssid):
        self._sys(lambda: None if syscontrol.disconnect_wifi(ssid) else f"Could not disconnect from {ssid}", busy="wifi:" + ssid)

    @Slot(str)
    def wifiForget(self, ssid):
        self._sys(lambda: f"Forgot {ssid}" if syscontrol.forget_wifi(ssid) else f"Could not forget {ssid}", busy="wifi:" + ssid)

    @Slot(str, bool)
    def btConnect(self, mac, connect):
        name = next((d["name"] for d in self._system.get("bluetooth", {}).get("devices", []) if d["mac"] == mac), mac)
        def work():
            ok = syscontrol.bt_connect(mac, connect)
            if connect:
                return f"{name} connected" if ok else f"{name} did not connect (is it on, and near?)"
            return None
        self._sys(work, busy="bt:" + mac)

    @Slot()
    def btScan(self):
        """Look for devices to pair for ten seconds (a controller in pairing mode, headphones)."""
        def work():
            near = syscontrol.bt_scan(10)
            def keep():
                self._system["nearby"] = near
            self._after.emit(keep)
            return None if near else "Nothing new found. Put the device in pairing mode and search again."
        self._sys(work, busy="bt-scan")

    @Slot(str)
    def btPair(self, mac):
        name = next((d["name"] for d in self._system.get("nearby", []) if d["mac"] == mac), mac)
        self._sys(lambda: f"{name} paired" if syscontrol.bt_pair(mac) else f"Could not pair {name}", busy="bt:" + mac)

    @Slot(str)
    def btForget(self, mac):
        self._sys(lambda: None if syscontrol.bt_forget(mac) else "Could not forget the device", busy="bt:" + mac)

    # --- TV mode's power menu ---------------------------------------------------------
    @Slot(str)
    def power(self, what):
        """Suspend, restart or shut down the PC (TV mode's Guide menu): systemd on the host."""
        verb = {"suspend": "suspend", "restart": "reboot", "shutdown": "poweroff"}.get(what)
        if not verb or self.demo:
            return
        cmd = host.argv(["systemctl", verb])
        if not QProcess.startDetached(cmd[0], cmd[1:])[0]:
            self.toast.emit("Could not ask the PC to " + {"suspend": "sleep", "reboot": "restart", "poweroff": "shut down"}[verb])

    @Slot(str, result=str)
    def addProfile(self, name):
        made = personal.add_profile(name)
        if made:
            self.profilesChanged.emit()
        return made

    @Slot(str)
    def removeProfile(self, name):
        if personal.remove_profile(name):
            self._personal_reloaded()

    def _sync_info(self):
        last = personal.last_sync()
        return {"dir": settings.get("sync_dir"), "error": last["error"], "busy": self._syncing,
                "when": time.strftime("%H:%M", time.localtime(last["t"])) if last["t"] else ""}

    _syncing = False
    syncState = Property("QVariantMap", _sync_info, notify=syncChanged)

    @Slot(str)
    def setSyncDir(self, folder):
        folder = QUrl(folder).toLocalFile() if folder.startswith("file:") else folder.strip()
        settings.set("sync_dir", folder)
        self.syncChanged.emit()
        self.syncPersonal()

    @Slot()
    def syncPersonal(self):
        if not settings.get("sync_dir") or self._syncing:
            return
        self._syncing = True
        self.syncChanged.emit()

        def work():
            err = personal.sync()

            def done():
                self._syncing = False
                self._personal_reloaded()
                self.storesChanged.emit()  # a game hidden on another PC
                self.syncChanged.emit()
                if err:
                    self.toast.emit(f"Sync: {err}")
            return done
        self._bg(work)

    def _personal_changed(self):
        """A local change (star, collection, note...): sync it out a few seconds later."""
        if settings.get("sync_dir"):
            if not hasattr(self, "_sync_soon"):
                self._sync_soon = QTimer(self, singleShot=True, interval=4000)
                self._sync_soon.timeout.connect(self.syncPersonal)
            self._after.emit(self._sync_soon.start)  # from any thread, onto the UI thread

    # --- favourites and collections ---------------------------------------
    collectionsChanged = Signal()

    def _refilter_all(self, key=None):
        self.proxy.refilter()
        self.tvProxy.refilter()
        self.tvAllProxy.refilter()
        self.model.touch(key)
        self.collectionsChanged.emit()
        self.storesChanged.emit()  # the sidebar's counts
        if key:
            self.gameChanged.emit(key)

    collections = Property("QVariantList", lambda s: shelves.names(), notify=collectionsChanged)

    @Slot(str, str, bool)
    def setInCollection(self, key, cid, on):
        """cid: "fav" for favourites, else a collection's name."""
        group = self.model.group_of(key)
        if not group:
            return
        shelves.set_member(group, cid, on)
        self._refilter_all(key)

    @Slot(str)
    def toggleFavourite(self, key):
        group = self.model.group_of(key)
        if not group:
            return
        on = not shelves.in_group(group, shelves.FAV)
        self.setInCollection(key, shelves.FAV, on)
        self.toast.emit(f"{group[0].title} added to Favourites" if on else f"{group[0].title} removed from Favourites")

    @Slot(str, result=str)
    def createCollection(self, name):
        made = shelves.create(name)
        if made:
            self.collectionsChanged.emit()
            self.storesChanged.emit()  # the sidebar lists collections (it showed a new, empty one only later)
        return made

    @Slot(str)
    def deleteCollection(self, name):
        shelves.delete(name)
        for proxy in (self.proxy, self.tvProxy):
            if proxy.shelf == "c:" + name:
                proxy.shelf = ""
        self._refilter_all()

    @Slot(result="QVariantList")
    def shelfRows(self):
        """The desktop's Shelves view: TV mode's shelves (Continue playing, your lists, Play
        together, ...) and your biggest genres, each with its first games."""
        m = self.model
        groups = [g for g in m.groups if not m.is_hidden(g)]
        tests = {
            "playing": lambda g: m.group_value(g, "lastPlayed") > 0,
            "s:playing": lambda g: shelves.meta(g, "status") == "playing",
            "fav": lambda g: shelves.in_group(g, shelves.FAV),
            "s:want": lambda g: shelves.meta(g, "status") == "want",
            "added": shelves.is_recent,
            "s:finished": lambda g: shelves.meta(g, "status") == "finished",
            "together": lambda g: any(couch.local(_appid(x)) for x in g),
            "away": _put_away,
        }
        genres = {}
        for grp in groups:
            for name in {x for g in grp for x in ((details.cached(g.key) or {}).get("genres") or [])}:
                genres[name] = genres.get(name, 0) + 1
        rows = []
        for shelf in self.shelfList():
            sid = shelf["id"]
            if not sid:
                continue
            test = tests.get(sid) or (lambda g, c=sid[2:]: shelves.in_group(g, c))
            rows.append((sid, shelf["name"], "", test))
        # Look > Home as rows: two more, near the top (installed games to start right away, and
        # the ones never started).
        if settings.get("look_shelves"):
            at = 1 if rows and rows[0][0] == "playing" else 0
            rows[at:at] = [("ready", _t("Ready to play"), "", lambda g: any(x.installed for x in g)),
                           ("unplayed", _t("Not played yet"), "",
                            lambda g: m.group_value(g, "lastPlayed") <= 0 and m.group_value(g, "playtime") <= 0)]
        for name, n in sorted(genres.items(), key=lambda kv: -kv[1])[:4]:
            if n >= 4:
                rows.append(("", name, "genre:" + name,
                             lambda g, name=name: any(name in ((details.cached(x.key) or {}).get("genres") or []) for x in g)))
        out = []
        for sid, name, tag, test in rows:
            hits = [g for g in groups if test(g)]
            if sid in ("playing", "together", "ready"):
                hits.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
            elif sid == "added":
                hits.sort(key=lambda g: -shelves.installed_at(g))
            else:
                hits.sort(key=lambda g: m.rep(g).title.lower())
            games = []
            for grp in hits[:24]:
                g = m.rep(grp)
                games.append({"key": g.key, "title": g.title, "covers": _covers(g), "installed": any(x.installed for x in grp)})
            if games:
                out.append({"id": sid, "tag": tag, "name": name, "count": len(hits), "games": games})
        return out

    def _home_shelves(self):
        """Every row TV mode's home can show, with its game count (0: empty right now), in the
        default order."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        out = []

        def add(sid, name, test):
            out.append({"id": sid, "name": name, "count": sum(1 for g in groups if test(g))})
        add("playing", _t("Continue playing"), lambda g: self.model.group_value(g, "lastPlayed") > 0)
        because = self._because()
        # One match looks random (a lone Terraria after Elden Ring): the row needs two, and says
        # what they share.
        if because and sum(1 for g in groups if self._because_has(g, because)) >= 2:
            why = " · ".join(sorted(because["genres"])[:2])
            add("because", _t("Because you played %1").replace("%1", because["title"]) + (f"  ·  {why}" if why else ""),
                lambda g: self._because_has(g, because))
        add("news", _t("News from your games"), _has_news)
        add("s:playing", _t("Playing"), lambda g: shelves.meta(g, "status") == "playing")
        add("fav", _t("Favourites"), lambda g: shelves.in_group(g, shelves.FAV))
        add("s:want", _t("Want to play"), lambda g: shelves.meta(g, "status") == "want")
        for c in shelves.names():
            add("c:" + c, c, lambda g, c=c: shelves.in_group(g, c))
        add("added", _t("Recently added"), shelves.is_recent)
        add("s:finished", _t("Finished"), lambda g: shelves.meta(g, "status") == "finished")
        add("together", _t("Play together"), lambda g: any(couch.local(_appid(x)) for x in g))
        add("away", _t("Put away"), _put_away)
        for ps in (_PLUGINS["host"].get("shelves") or []):
            def ptest(g, t=ps["test"]):
                try:
                    return bool(t(self._plugin_game(g)))
                except Exception:
                    return False
            add(ps["id"], ps["name"], ptest)
        # Each person's own order and choice of rows (personal.py: synced with their favourites).
        layout = personal.home_layout()
        order, off = layout.get("order") or [], set(layout.get("off") or [])
        rank = {sid: i for i, sid in enumerate(order)}
        default = {s["id"]: i for i, s in enumerate(out)}  # new rows (a new collection) go after the ordered ones
        out.sort(key=lambda s: rank.get(s["id"], len(order) + default[s["id"]]))
        for s in out:
            s["on"] = s["id"] not in off
        return out

    @Slot(result="QVariantList")
    def homeShelves(self):
        """TV mode's Edit Home: every row, in this person's order, on or off."""
        return self._home_shelves()

    @Slot("QVariantList", "QVariantList")
    def setHomeShelves(self, order, off):
        personal.set_home_layout([str(x) for x in order or []], [str(x) for x in off or []])
        self.collectionsChanged.emit()  # TV mode reloads its rows

    @Slot(result="QVariantList")
    def shelfList(self):
        """TV mode's home rows, in this person's order; empty and switched-off ones are left out.
        Every game is on the Library page (TvLibrary.qml), not here; Library is a home row only
        while there is no other row."""
        out = [{"id": s["id"], "name": s["name"], "count": s["count"]}
               for s in self._home_shelves() if s["on"] and s["count"]]
        if not out:
            out.append({"id": "", "name": _t("Library"),
                        "count": sum(1 for g in self.model.groups if not self.model.is_hidden(g))})
        # Two or more controllers: friends are on the sofa, so games to play together come first.
        pads = len(getattr(getattr(self, "gamepad", None), "_pads", None) or {})
        if pads >= 2:
            out.sort(key=lambda s: s["id"] != "together")
        return out

    @Slot()
    def refreshNews(self):
        """Patch notes for the 20 games played last, in the background (each at most every 6 h),
        for TV mode's "News from your games" row."""
        if self.demo or getattr(self, "_news_busy", False):
            return
        m = self.model
        groups = [g for g in m.groups if m.group_value(g, "lastPlayed") > 0]
        groups.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
        ids = [a for a in dict.fromkeys(_appid(x) for grp in groups[:20] for x in grp) if a]
        if not ids:
            return
        self._news_busy = True

        def work():
            try:
                for a in ids:
                    patchnotes.get(a)
            finally:
                self._news_busy = False
            return lambda: self.collectionsChanged.emit()
        self._bg(work)

    def _sidebar_shelves(self):
        """Favourites and the collections, with counts, for the sidebar (shown even when empty)."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        out = [{"id": "fav", "name": _t("Favourites"),
                "count": sum(1 for g in groups if shelves.in_group(g, shelves.FAV))}]
        for c in shelves.names():
            out.append({"id": "c:" + c, "name": c, "count": sum(1 for g in groups if shelves.in_group(g, c))})
        return out

    def _sidebar_statuses(self):
        """Backlog statuses that have games, for the sidebar."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        counts = {}
        for g in groups:
            st = shelves.meta(g, "status")
            if st:
                counts[st] = counts.get(st, 0) + 1
        return [{"id": "s:" + sid, "name": _t(name), "count": counts[sid]} for sid, name in shelves.STATUSES if counts.get(sid)]

    sidebarStatuses = Property("QVariantList", lambda s: s._once_per_change("statuses", s._sidebar_statuses), notify=storesChanged)

    # --- smart lists: a set of filters saved under a name, in the sidebar with a live count --------
    def _count_filter(self, f):
        p = LibraryProxy(self.model)
        p._store, p._installed, p._tags = f.get("store") or "", bool(f.get("installed")), list(f.get("tags") or [])
        _refilter(p)
        return p.rowCount()

    def _smart_lists(self):
        return [dict(f, count=self._count_filter(f)) for f in settings.get("smart_lists") or [] if f.get("name")]

    smartLists = Property("QVariantList", lambda s: s._once_per_change("smart", s._smart_lists), notify=storesChanged)

    def _store_smart(self, lists):
        settings.set("smart_lists", lists)
        self._per_change.pop("smart", None)
        self.storesChanged.emit()

    @Slot(str, result=bool)
    def saveSmartList(self, name):
        """Save the library's current filters (store, installed only, filter chips) under a name."""
        name = (name or "").strip()[:40]
        f = {"name": name, "store": self.proxy.storeFilter, "installed": self.proxy.installedOnly,
             "tags": list(self.proxy.tags)}
        if not name or not (f["store"] or f["installed"] or f["tags"]):
            return False
        lists = [x for x in settings.get("smart_lists") or [] if x.get("name") != name] + [f]
        self._store_smart(lists)
        self.toast.emit(_t("Saved the list ") + name)
        return True

    @Slot(str)
    def removeSmartList(self, name):
        self._store_smart([x for x in settings.get("smart_lists") or [] if x.get("name") != name])

    @Slot(str, str)
    def renameSmartList(self, old, new):
        new = (new or "").strip()[:40]
        if not new:
            return
        self._store_smart([dict(x, name=new) if x.get("name") == old else x
                           for x in settings.get("smart_lists") or [] if x.get("name") != new or old == new])

    @Slot("QVariantList", str, str)
    def bulk(self, keys, action, arg=""):
        """One action for several games picked in the library (Ctrl / Shift + click)."""
        keys = [k for k in dict.fromkeys(keys or []) if self.model.find(k)]
        if not keys:
            return
        n = 0
        for k in keys:
            g = self.model.find(k)
            group = self.model.group_of(k) or [g]
            if action in ("fav", "unfav"):
                shelves.set_member(group, shelves.FAV, action == "fav")
            elif action == "collection" and arg:
                shelves.set_member(group, arg, True)
            elif action == "status":
                shelves.set_meta(group, "status", arg if arg in shelves.STATUS_NAMES else "")
            elif action in ("hide", "unhide"):
                for x in group:
                    game_options.set(x.key, "hidden", True if action == "hide" else (False if x.extra.get("steam_hidden") else None))
            elif action == "install":
                if g.installed or k in self.procs:
                    continue
                self.install(k)
            elif action == "update":
                if not (g.installed and g.extra.get("update")) or k in self.procs:
                    continue
                self.update(k)
            else:
                continue
            n += 1
        self._refilter_all()
        self.storesChanged.emit()
        for k in keys:
            self.gameChanged.emit(k)
        if action == "collection":
            self.toast.emit(_t("Games") + f": {n} \u2192 {arg}")
            return
        done = {"fav": "added to Favourites", "unfav": "removed from Favourites", "status": "marked",
                "hide": "hidden", "unhide": "back in the library", "install": "queued to install",
                "update": "queued to update"}.get(action, "")
        self.toast.emit(_t("Games") + f": {n} " + _t(done))

    @Slot(str)
    def openInPrism(self, key):
        """A Minecraft instance's window in Prism Launcher (mods, worlds, resource packs)."""
        g = self.model.find(key)
        if not g or g.store != "prism" or self.demo:
            return
        try:
            cmd = self.stores["prism"].open_instance(g)
        except StoreError as e:
            self.toast.emit(str(e))
            return
        self._detach(cmd.argv, cmd.env, cmd.cwd, g.key + ".prism")

    @Slot(str, str)
    def setStatus(self, key, status):
        group = self.model.group_of(key)
        if group:
            shelves.set_meta(group, "status", status if status in shelves.STATUS_NAMES else "")
            self._refilter_all(key)

    @Slot(str, int)
    def setRating(self, key, stars):
        group = self.model.group_of(key)
        if group:
            shelves.set_meta(group, "rating", max(0, min(5, int(stars))))
            self._refilter_all(key)

    @Slot(str, str)
    def setNote(self, key, text):
        group = self.model.group_of(key)
        if group and text.strip() != (shelves.meta(group, "note") or ""):
            shelves.set_meta(group, "note", text.strip()[:2000])
            self.gameChanged.emit(key)

    statusNames = Property("QVariantList", lambda s: [{"id": i, "name": _t(n)} for i, n in shelves.STATUSES], constant=True)

    @Slot(result="QVariantMap")
    def stats(self):
        """Play stats: totals, per store, most played, and the last weeks from Cornerplay's session log."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        rows = []
        for grp in groups:
            secs = self.model.group_value(grp, "playtime")
            rep_ = self.model.rep(grp)
            rows.append((secs, grp, rep_))
        played = [r for r in rows if r[0] > 0]
        per_store = {}
        for secs, grp, rep_ in played:
            name = self.stores[rep_.store].name
            per_store[name] = per_store.get(name, 0) + secs
        top = sorted(played, key=lambda r: -r[0])[:10]
        now = time.time()
        log = playtime.sessions()
        week = sum(e - s for _, s, e in log if e > now - 7 * 86400)
        month = sum(e - s for _, s, e in log if e > now - 30 * 86400)
        days = []  # hours per day, last 14 days (oldest first)
        for d in range(13, -1, -1):
            lo = now - (d + 1) * 86400
            hi = now - d * 86400
            days.append(round(sum(max(0, min(e, hi) - max(s, lo)) for _, s, e in log) / 3600, 2))
        statuses, by_id = {}, {}
        for grp in groups:
            st = shelves.meta(grp, "status")
            if st:
                statuses[shelves.STATUS_NAMES[st]] = statuses.get(shelves.STATUS_NAMES[st], 0) + 1
                by_id[st] = by_id.get(st, 0) + 1
        years = sorted(set(statsdata.years(log)) | {time.localtime(now).tm_year}, reverse=True)
        return {
            "weeks": statsdata.weekly(log, now),
            "backlog": statsdata.backlog(by_id),
            "years": years,
            "year": self.yearStats(years[0]),
            "totalHours": round(sum(r[0] for r in played) / 3600),
            "games": len(groups), "played": len(played), "neverPlayed": len(groups) - len(played),
            "installed": sum(1 for g in groups if any(x.installed for x in g)),
            "weekHours": round(week / 3600, 1), "monthHours": round(month / 3600, 1),
            "sessions": len(log), "days": days, "streak": statsdata.streaks(log, now),
            "perStore": [{"name": n, "hours": round(v / 3600)} for n, v in sorted(per_store.items(), key=lambda kv: -kv[1])],
            "top": [{"key": r[2].key, "title": r[2].title, "hours": round(r[0] / 3600, 1),
                     "cover": _cover(r[2]), "covers": _covers(r[2])} for r in top],
            "statuses": [{"name": n, "count": c} for n, c in statuses.items()],
        }

    @Slot(result="QVariantList")
    def journal(self):
        """Stats > Journal: month by month, the games you played (with their covers)."""
        def title_of(key):
            grp = self.model.group_of(key)
            g = self.model.find(key)
            return self.model.rep(grp).title if grp else (g.title if g else "")
        finished_at = {}
        for grp in self.model.groups:
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    finished_at[self.model.rep(grp).key] = when
        out = statsdata.journal(playtime.sessions(), title_of, finished_at)
        for m in out:
            for g in m["games"]:
                game = self.model.find(g["key"])
                g["covers"] = self.model.value(game, "covers") if game else []
        return out

    @Slot(int, result="QVariantMap")
    def yearStats(self, year):
        """Your year in Cornerplay. Hours come from the session log; for the current year the
        games played also count those whose last-played date (Steam's too) is this year."""
        titles = {}

        def title_of(key):
            if key not in titles:
                grp = self.model.group_of(key)
                g = self.model.find(key)
                titles[key] = self.model.rep(grp).title if grp else (g.title if g else "")
            return titles[key]
        finished_at, played_now = {}, set()
        lo = time.mktime((year, 1, 1, 0, 0, 0, 0, 0, -1))
        hi = time.mktime((year + 1, 1, 1, 0, 0, 0, 0, 0, -1))
        for grp in self.model.groups:
            if self.model.is_hidden(grp):
                continue
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    finished_at[self.model.rep(grp).key] = when
            if year == time.localtime().tm_year and lo <= self.model.group_value(grp, "lastPlayed") < hi:
                played_now.add(self.model.rep(grp).title)
        out = statsdata.year_summary(playtime.sessions(), year, title_of, finished_at)
        if played_now:
            out["games"] = len(played_now | {t["title"] for t in out["top"]} | set(out["newGames"]))
        return out

    # --- your year as a video (recapvideo.py) --------------------------------------------------
    videoBusyChanged = Signal()
    videoBusy = Property(bool, lambda s: getattr(s, "_video_busy", False), notify=videoBusyChanged)

    @Slot(int)
    def makeYearVideo(self, year):
        """A short video of the year's stats, into ~/Videos/Cornerplay/ (opened when done)."""
        if getattr(self, "_video_busy", False):
            return
        yr = dict(self.yearStats(year))
        covers_of = {}
        for t in (yr.get("top") or [])[:3]:
            g = self.model.find(t.get("key", ""))
            if g:
                covers_of[t["title"]] = (_covers(g) or [""])[0]
        yr["covers"] = covers_of
        person = personal.current() if len(personal.profiles()) > 1 else ""
        accent = self._theme.get("primary", "#f0a868")
        from . import clips
        out_dir = clips.folder("x").parent
        self._video_busy = True
        self.videoBusyChanged.emit()
        self.toast.emit(_t("Making your year's video…"))

        def work():
            from . import recapvideo
            try:
                path, err = recapvideo.make(yr, person, accent, out_dir)
            except Exception as e:
                path, err = "", str(e)

            def done():
                self._video_busy = False
                self.videoBusyChanged.emit()
                if path:
                    self.toast.emit(_t("Your year's video is ready: ") + os.path.basename(path) + (f" ({err})" if err else ""))
                    QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path) if path.endswith(".mp4") else path))
                else:
                    self.toast.emit(_t("Could not make the video: ") + err)
            return done
        self._bg(work)

    # --- monthly challenges (personal.goals, statsdata.month_progress) --------------------------
    challengesChanged = Signal()

    def _finished_at(self):
        out = {}
        for grp in self.model.groups:
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    out[self.model.rep(grp).key] = when
        return out

    @Slot(result="QVariantMap")
    def challenges(self):
        """This month's goals and how far along they are: {month, daysLeft, items: [{id, label,
        goal, done, unit}]}. A goal of 0 is off."""
        def title_of(key):
            grp = self.model.group_of(key)
            return self.model.rep(grp).title if grp else ""
        prog = statsdata.month_progress(playtime.sessions(), title_of, self._finished_at())
        goals = personal.goals()
        names = {"finish": _t("Finish games"), "new": _t("Start games you never played"), "hours": _t("Play hours")}
        items = [{"id": k, "label": names[k], "goal": goals[k], "done": prog[k],
                  "unit": "h" if k == "hours" else ""} for k in personal.GOALS]
        return {"month": prog["month"], "daysLeft": prog["daysLeft"], "items": items,
                "any": any(i["goal"] for i in items)}

    @Slot(str, int)
    def setGoal(self, name, value):
        personal.set_goal(name, value)
        self.challengesChanged.emit()

    def _check_goals(self):
        """After a session: a goal reached this month is celebrated once."""
        c = self.challenges()
        told = set(settings.get("goals_told") or [])
        stamp = time.strftime("%Y-%m")
        for i in c["items"]:
            tag = f"{personal.current()}:{stamp}:{i['id']}:{i['goal']}"
            if i["goal"] and i["done"] >= i["goal"] and tag not in told:
                told.add(tag)
                msg = _t("Challenge done: %1 (%2 of %3) this month").replace("%1", i["label"]) \
                    .replace("%2", str(i["done"])).replace("%3", str(i["goal"]))
                self.toast.emit(msg)
                self._notify(_t("Challenge done"), msg)
        settings.set("goals_told", sorted(told)[-200:])
        self.challengesChanged.emit()

    # --- your screenshots of a game (screenshots.py) ------------------------------------
    screenshotsReady = Signal(str, "QVariantList")  # key, [{"thumb", "full", "path", "time", "source"}]

    @Slot(str)
    def loadScreenshots(self, key):
        group = self.model.group_of(key) or ([self.model.find(key)] if self.model.find(key) else [])
        if not group or self.demo:
            return
        keys = {g.key for g in group}
        steam = next((g for g in group if g.store == "steam"), None)
        st = self.stores.get("steam")

        def work():
            from . import screenshots
            steam_dir = None
            if steam and st:
                try:
                    sid = settings.get("steam_id").strip() or st._recent_user()[0]
                    steam_dir = screenshots.steam_folder(st.root(), int(sid) - 76561197960265728, steam.id)
                except (TypeError, ValueError):
                    steam_dir = None
            rows = screenshots.for_game(keys, playtime.sessions(), steam_dir)
            out = [{"thumb": QUrl.fromLocalFile(r["path"]).toString(), "full": QUrl.fromLocalFile(r["path"]).toString(),
                    "path": r["path"], "time": r["time"], "source": r["source"]} for r in rows]
            return lambda: self.screenshotsReady.emit(key, out)
        self._bg(work)

    # --- Proton A/B test (abtest.py) --------------------------------------------------
    abChanged = Signal(str)

    @Slot(str, result="QVariantMap")
    def abTest(self, key):
        from . import abtest
        return abtest.get(key)

    @Slot(str, str, int)
    def abStart(self, key, other, minutes):
        """Compare the game's Proton version with another: a few minutes on each."""
        g = self.model.find(key)
        if not g:
            return
        if g.store == "steam":
            self.toast.emit("Steam picks the Proton version of its games: compare them in Steam's Properties > Compatibility")
            return
        if not shutil.which("mangohud"):
            self.toast.emit(f"The Proton test measures with MangoHud: install it first ({pkgs.hint('mangohud')})")
            return
        from . import abtest
        mine = game_options.get(key).get("proton") or settings.get("proton") or ""
        if other == mine:
            self.toast.emit("Pick a different Proton version to compare with")
            return
        abtest.start(key, mine, other, minutes)
        self.abChanged.emit(key)
        self.toast.emit(f"Proton test: play {g.title} for {minutes} minutes, then quit. Then once more, on the other version.")

    @Slot(str)
    def abStop(self, key):
        from . import abtest
        abtest.stop(key)
        self.abChanged.emit(key)

    @Slot(str, str)
    def abKeep(self, key, proton):
        from . import abtest
        self.setGameOption(key, "proton", proton or "default")
        abtest.stop(key)
        self.abChanged.emit(key)
        self.toast.emit("Kept " + (os.path.basename(proton.rstrip("/")) if proton else "the default Proton") + " for this game")

    def _ab_next(self, g, t):
        self.abChanged.emit(g.key)
        if not t:
            return
        name = lambda p: os.path.basename((p or "").rstrip("/")) or "UMU-Proton"  # noqa: E731
        if t.get("step") == "b" and not t.get("short"):
            self.toast.emit(f"Proton test, half-way: now play {g.title} again for {t['minutes']} minutes; it starts on {name(t['b'])}")
        elif t.get("step") == "done":
            v = t.get("verdict") or {}
            self.toast.emit(f"Proton test done: {'keep ' + name(v.get('keep')) if not v.get('same') else 'both ran about the same'}. Details on the game's page.")
        elif t.get("short"):
            self.toast.emit(f"Proton test: that was too short to compare. Play {g.title} for {t['minutes']} minutes, then quit.")

    def _ab_timer_tick(self):
        """Time's up for the step being played: say so (the game is never closed for you)."""
        from . import abtest
        for key, info in list(self._playing.items()):
            t = abtest.get(key)
            if t.get("step") in ("a", "b") and info.get("since") and time.time() - info["since"] >= t["minutes"] * 60 \
                    and not info.get("ab_told"):
                info["ab_told"] = True
                msg = "Proton test: that's enough for this version. Quit the game when you can."
                self.toast.emit(msg)
                if _can_notify():
                    _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "Cornerplay", msg])

    @Slot(str, result="QVariantMap")
    def perfHistory(self, key):
        """A game's page: how its recorded sessions ran (perf.py)."""
        h = perf.history(key)
        for r in h["runs"]:
            r["when"] = _short_date(r.get("t", 0))
        return h

    # --- play with friends (friends.py) --------------------------------------------------
    friendsReady = Signal("QVariantList", str)   # friends, a problem to show ("" when fine)
    sharedReady = Signal("QVariantList")          # games everyone chosen owns

    DEMO_FRIENDS = [("Ana", "online", "Stardew Valley"), ("Mihai", "online", ""), ("Ioana", "away", ""),
                    ("Radu", "offline", ""), ("Elena", "offline", "")]
    DEMO_MULTI = {"1245620", "413150", "105600", "268910", "1091500"}

    def _my_steam_games(self):
        out = {}
        for grp in self.model.groups:
            for g in grp:
                if g.store == "steam" and not self.model.is_hidden(grp):
                    out[str(g.id)] = g.title
        return out

    @Slot()
    def loadFriends(self):
        if self.demo:
            fr = [{"id": f"demo{i}", "name": n, "avatar": "", "state": s, "playing": p, "playingId": ""}
                  for i, (n, s, p) in enumerate(self.DEMO_FRIENDS)]
            QTimer.singleShot(200, lambda: self.friendsReady.emit(fr, ""))
            return
        st = self.stores.get("steam")

        def work():
            from . import friends
            try:
                me = settings.get("steam_id").strip() or (st._recent_user()[0] if st else "")
                if not me:
                    raise friends.FriendsError("Cornerplay does not know your Steam account yet: open Steam once")
                fr = friends.friends(me)
                return lambda: self.friendsReady.emit(fr, "" if fr else _t("No friends to show (is your friends list public?)"))
            except friends.FriendsError as e:
                return lambda m=str(e): self.friendsReady.emit([], _t(m))
        self._bg(work)

    @Slot("QVariantList")
    def loadShared(self, ids):
        """The multiplayer games you and the chosen friends all (or some) own, best first."""
        ids = [str(i) for i in ids]
        mine = self._my_steam_games()
        demo = self.demo

        def work():
            from . import friends
            import random
            if demo:
                rnd = random.Random(7)
                chosen = {i: {a: round(rnd.uniform(2, 90), 1) for a in mine if rnd.random() < 0.7} for i in ids}
                multi = lambda a: a in self.DEMO_MULTI
            else:
                chosen = {i: friends.owned(i) for i in ids}
                multi = lambda a: couch.online(a) or not couch.known(a)
            rows = friends.shared(mine, chosen, multi) if ids else []
            for r in rows:
                g = self.model.find("steam:" + r["appid"])
                r["key"] = g.key if g else ""
                r["covers"] = self.model.value(g, "covers") if g else []
                r["installed"] = bool(g and g.installed)
            return lambda: self.sharedReady.emit(rows[:30])
        self._bg(work)

    @Slot(str, str)
    def copyInvite(self, appid, title):
        QGuiApplication.clipboard().setText(f"Game night? Let's play {title} together: steam://run/{appid}")
        self.toast.emit(f"Invite for {title} copied: paste it in your chat")

    @Slot(str)
    def messageFriend(self, steamid):
        self.openUrl(f"steam://friends/message/{steamid}")

    # --- will it run on this PC? (compat.py) ---------------------------------------------
    compatReady = Signal(str, "QVariantMap")

    @Slot(str)
    def loadCompat(self, key):
        """A game's page: its requirements against this PC, Linux reports, and tweaks to try."""
        g = self.model.find(key)
        if not g:
            return
        appid = _appid(g)
        tier = protondb.rating(appid) if appid else ""
        installed = g.installed
        opts = game_options.get(key)
        windows = g.store in ("epic", "gog", "amazon", "custom", "humble") and g.extra.get("platform") != "linux"
        problem = (self._last_problem.get(key) or "") if hasattr(self, "_last_problem") else ""

        def work():
            from . import compat
            me = compat.system()
            req = compat.requirements(appid) if appid else {}
            ac = compat.anticheat(appid) if appid else {}
            v = compat.verdict(req, me, tier.get("tier", "") if isinstance(tier, dict) else (tier or ""), ac,
                               installed=installed)
            sug = compat.suggest(me, tier.get("tier", "") if isinstance(tier, dict) else (tier or ""), problem)
            v["tweaks"] = [{"id": t["id"], "label": t["label"], "why": t["why"], "on": compat.tweak_on(t, opts),
                            "suggested": t["id"] in sug}
                           for t in compat.TWEAKS if windows and (t["id"] != "nvapi" or "nvapi" in sug or compat.tweak_on(t, opts))
                           and (t["id"] != "hidenv" or "nvidia" in str(me.get("gpus") or me.get("gpu") or "").lower()
                                or compat.tweak_on(t, opts))]
            v["system"] = {"gpu": me.get("gpu", ""), "cpu": me.get("cpu", ""), "ram": me.get("ram", 0), "vram": me.get("vram", 0)}
            v["denuvo"] = bool(appid) and compat.denuvo(appid)
            if windows and ac and str(ac.get("status", "")).lower() in ("supported", "running"):
                names = " ".join(ac.get("anticheats") or []).lower()
                have = runner.anticheat_runtimes()
                for var, (folder, rt_app) in runner.ANTICHEAT_RUNTIMES.items():
                    wanted = "easy" in names if var == "PROTON_EAC_RUNTIME" else "battleye" in names
                    if wanted and var not in have:
                        v["acRuntime"] = {"name": folder, "url": f"steam://install/{rt_app}"}
            if appid and settings.get("peer_reports"):
                from . import pdbreports
                v["peers"] = [dict(r, apply=pdbreports.settings_from(r), when=_short_date(r["t"]))
                              for r in pdbreports.similar(appid, me.get("gpu", ""))]
            return lambda: self.compatReady.emit(key, v)
        self._bg(work)

    @Slot(str, "QVariantMap")
    def usePeerSettings(self, key, s):
        """A game's page > players with a PC like yours > Use these settings."""
        g = self.model.find(key)
        if not g:
            return
        if g.store == "steam":  # Steam keeps its own launch options: hand them over to paste
            opts = (s.get("raw") or "").strip()
            if opts and "%command%" not in opts:
                opts += " %command%"
            if opts:
                QGuiApplication.clipboard().setText(opts)
                self.toast.emit(_t("Launch options copied: paste them in Steam > Properties > Launch options"))
            return
        from . import gamesync
        cur = game_options.get(key)
        changed = []
        if s.get("env"):
            have = cur.get("env", "")
            names = {w.split("=", 1)[0] for w in have.split()}
            add = [w for w in s["env"].split() if w.split("=", 1)[0] not in names]
            if add:
                game_options.set(key, "env", " ".join([have] + add).strip())
                changed.append("env")
        if s.get("args") and s["args"] not in cur.get("args", ""):
            game_options.set(key, "args", (cur.get("args", "") + " " + s["args"]).strip())
            changed.append("args")
        p = s.get("proton") or ""
        if p:
            local = gamesync.local_proton({"name": p}) or gamesync.local_proton({"name": p + "-x86_64"})
            if not local and p.lower().startswith("ge-proton"):
                local = "GE-Proton"
            if local and local != cur.get("proton"):
                game_options.set(key, "proton", local)
                changed.append("proton")
        for opt in ("gamemode", "mangohud"):
            if s.get(opt) and not cur.get(opt):
                game_options.set(key, opt, True)
                changed.append(opt)
        self.gameChanged.emit(key)
        self.toast.emit(_t("Settings used in this game's Options") if changed else _t("This game already has these settings"))
        self.loadCompat(key)

    @Slot(str, result=str)
    def trToast(self, message):
        """A toast in the interface language (toastsi18n.py)."""
        from . import toastsi18n
        return toastsi18n.translate(message)

    @Slot(str, result=bool)
    def usesDenuvo(self, key):
        """Asked before a Proton change: Denuvo may count it as a new PC (compat cache only)."""
        from . import compat
        g = self.model.find(key)
        appid = _appid(g) if g else ""
        return bool(appid) and compat.denuvo(appid)

    @Slot(str, str, bool)
    def setTweak(self, key, tweak_id, on):
        """Turn one of compat.TWEAKS on or off for a game (its Proton version or environment)."""
        from . import compat
        t = next((x for x in compat.TWEAKS if x["id"] == tweak_id), None)
        if not t:
            return
        opts = game_options.get(key)
        if t.get("proton"):
            game_options.set(key, "proton", t["proton"] if on else "")
        else:
            env = compat.parse_env(opts.get("env", ""))
            for k, v in t["env"].items():
                if on:
                    env[k] = v
                else:
                    env.pop(k, None)
            game_options.set(key, "env", compat.env_string(env))
        self._touch(key)
        self.toast.emit(("Turned on: " if on else "Turned off: ") + t["label"] + ". It applies the next time the game starts.")
        self.loadCompat(key)

    # --- the Screenshots page: every game's screenshots, newest game first --------------
    allScreenshotsReady = Signal("QVariantList")

    @Slot()
    def loadAllScreenshots(self):
        if self.demo:  # the sample library has no screenshots of yours: the stores' stand in
            out, t = [], time.time()
            for i, group in enumerate(self.model.groups[:6]):
                g = self.model.rep(group)
                d = details.cached(g.key) or {}
                shots = [{"thumb": s.get("thumb", ""), "full": s.get("full", ""), "path": "", "time": t - i * 86400 - j * 600,
                          "when": _short_date(t - i * 86400)} for j, s in enumerate(d.get("screenshots") or [])][:8]
                if shots:
                    out.append({"key": g.key, "title": g.title, "count": len(shots), "when": shots[0]["when"], "shots": shots})
            QTimer.singleShot(300, lambda: self.allScreenshotsReady.emit(out))
            return
        st = self.stores.get("steam")
        titles = {}
        for group in self.model.groups:
            for c in group:
                titles[c.key] = self.model.rep(group).title

        def work():
            from . import screenshots
            remote = None
            if st:
                try:
                    sid = settings.get("steam_id").strip() or st._recent_user()[0]
                    remote = Path(st.root()) / "userdata" / str(int(sid) - 76561197960265728) / "760" / "remote"
                except (TypeError, ValueError, OSError):
                    remote = None
            rows = screenshots.library(playtime.sessions(), remote, lambda k: titles.get(k, ""))
            out = [{"key": g["key"], "title": g["title"], "count": g["count"], "when": _short_date(g["latest"], True),
                    "shots": [{"thumb": QUrl.fromLocalFile(r["path"]).toString(), "full": QUrl.fromLocalFile(r["path"]).toString(),
                               "path": r["path"], "time": r["time"], "when": _short_date(r["time"])} for r in g["shots"]]}
                   for g in rows]
            return lambda: self.allScreenshotsReady.emit(out)
        self._bg(work)

    @Slot(str)
    def showInFolder(self, path):
        """The folder a screenshot is in (the file manager selects it where it can)."""
        if not path or not os.path.isfile(path):
            return
        from PySide6.QtDBus import QDBusConnection, QDBusMessage
        msg = QDBusMessage.createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1",
                                            "org.freedesktop.FileManager1", "ShowItems")
        msg.setArguments([[QUrl.fromLocalFile(path).toString()], ""])
        reply = QDBusConnection.sessionBus().call(msg, timeout=3000)
        if reply.type() == QDBusMessage.ErrorMessage:
            QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path)))

    sidebarShelves = Property("QVariantList", lambda s: s._once_per_change("shelves", s._sidebar_shelves), notify=storesChanged)

    @Slot(str, bool, str, result="QVariantMap")
    def pickGame(self, length, installed_only, avoid):
        """One game to play (the first of pickGames), for callers that want just one."""
        picks = self.pickGames(length, installed_only, avoid, "")
        return picks[0] if picks else {}

    @Slot(str, bool, str, str, result="QVariantList")
    def pickGames(self, length, installed_only, avoid, company):
        return self._pick(length, installed_only, avoid, company)

    # Mood, from a game's genres (details.py); a game with no genres known yet is in both.
    MOODS = {"relaxing": {"Casual", "Simulation", "Puzzle", "Adventure", "Farming Sim", "Strategy", "Indie", "Family",
                          "Point & Click", "Visual Novel", "Building", "Board Game", "Life Sim", "Exploration"},
             "intense": {"Action", "Shooter", "Fighting", "Racing", "Sports", "Survival", "Horror", "Hack and Slash",
                         "Roguelike", "Roguelite", "Battle Royale", "Platformer", "Bullet Hell", "Souls-like"}}

    @Slot(str, str, str, bool, result="QVariantMap")
    def roulette(self, length, mood, company, pad_only):
        """TV mode's "Can't decide?" wheel: up to 14 installed games for the reel and the one it
        lands on (weighted the same way as What should I play), with why."""
        import random
        picks = self._pick(length, True, "", company, mood, pad_only, count=14)
        if not picks:
            return {"games": [], "winner": -1}
        winner = 0  # _pick draws by weight: the first one drawn is the real pick
        random.shuffle(order := list(range(len(picks))))
        games = [picks[i] for i in order]
        return {"games": games, "winner": order.index(winner)}

    def _pick(self, length, installed_only, avoid, company, mood="", pad_only=False, count=3):
        """Games to play now, each with why: the backlog first, never Finished or Dropped.
        length: "" any, "quick" (half an hour), "short" (about an hour), "long" (an evening).
        company: "" alone or anyone, "together" (local / split-screen multiplayer).
        Weighs your lists, games started and left a while ago, what you usually play at this
        time of day, and leaves a little room for what you played a lot this week."""
        import random
        skip = set(filter(None, avoid.split(",")))
        now = time.time()
        hour = time.localtime(now).tm_hour
        per_game, at_hour, recent = {}, {}, {}
        for key, start, end in playtime.sessions():
            per_game.setdefault(key, []).append(end - start)
            h = time.localtime(start).tm_hour
            if abs(h - hour) <= 1 or abs(h - hour) >= 23:
                at_hour[key] = at_hour.get(key, 0) + 1
            if end > now - 3 * 86400:
                recent[key] = recent.get(key, 0) + (end - start)
        cap = {"quick": 40, "short": 75}.get(length)
        pool = []
        for grp in self.model.groups:
            if self.model.is_hidden(grp):
                continue
            g = self.model.rep(grp)
            if g.id == "battlenet-app" or g.key in skip or (installed_only and not any(x.installed for x in grp)):
                continue
            status = shelves.meta(grp, "status")
            if status in ("finished", "dropped"):
                continue
            if company == "together" and not any(couch.local(_appid(x)) for x in grp):
                continue
            if mood in self.MOODS or pad_only:
                info = details.cached(g.key) or {}
                genres = set(info.get("genres") or [])
                if mood in self.MOODS and genres and not genres & self.MOODS[mood]:
                    continue
                other = self.MOODS["intense" if mood == "relaxing" else "relaxing"] if mood in self.MOODS else set()
                if mood in self.MOODS and genres and len(genres & other) > len(genres & self.MOODS[mood]):
                    continue
                if pad_only and info.get("controller") == "" and g.store == "steam":
                    continue  # Steam says keyboard and mouse only
            runs = [t for x in grp for t in per_game.get(x.key, [])]
            avg = sum(runs) / len(runs) / 60 if runs else None
            if cap and avg is not None and avg > cap:
                continue
            if length == "long" and avg is not None and avg < 60:
                continue
            played = self.model.group_value(grp, "playtime")
            last = self.model.group_value(grp, "lastPlayed")
            reasons = []
            if status == "playing":
                weight = 4
                reasons.append(_t("You're in the middle of it"))
            elif status == "want":
                weight = 4
                reasons.append(_t("It's on your Want to play list"))
            elif not played:
                weight = 3
                reasons.append(_t("You haven't started it yet"))
            else:
                weight = 1
                reasons.append(f"{round(played / 3600, 1)} h " + _t("played so far"))
            # Started, then left for a month or more: worth picking back up.
            if played > 3600 and last and now - last > 30 * 86400 and status != "want":
                weight += 2
                months = int((now - last) // (30 * 86400))
                reasons.insert(0, _t("You left it ") + (f"{months} " + _t("months ago") if months > 1 else _t("a month ago"))
                               + " " + _t("at") + f" {round(played / 3600, 1)} h: " + _t("pick it back up?"))
            if any(at_hour.get(x.key, 0) >= 2 for x in grp):
                weight += 1
                reasons.append(_t("you often play it at this time"))
            if sum(recent.get(x.key, 0) for x in grp) > 3 * 3600:
                weight = max(1, weight - 2)  # plenty of it this week already: room for something else
            if company == "together":
                reasons.append(_t("plays on one screen together"))
            if avg is not None:
                reasons.append(_t("usually about ") + f"{round(avg)} min " + _t("a session"))
            if shelves.in_group(grp, shelves.FAV):
                weight += 1
            pool.append((weight, g.key, " · ".join(reasons)))
        picks = []
        while pool and len(picks) < count:
            choice = random.choices(pool, weights=[p[0] for p in pool])[0]
            pool.remove(choice)
            picks.append(dict(self.model.as_dict(choice[1]), why=choice[2], poolSize=len(pool) + len(picks)))
        return picks

    def _hidden_count(self):
        return sum(1 for grp in self.model.groups if self.model.is_hidden(grp))

    hiddenCount = Property(int, lambda s: s._once_per_change("hidden", s._hidden_count), notify=storesChanged)

    @Slot(str)
    def preferCopy(self, key):
        g = self.model.find(key)
        if g and len(self.model.group_of(key)) > 1:
            game_options.set(self.model.group_id(g), "prefer", key)
            self._touch(key)

    DLC_TTL = 30 * 60  # a game's DLC list is asked for again after half an hour (or after a DLC install)

    def _copies(self, g):
        """Your copies of the game on other stores (merged in the library or not)."""
        n = covers.norm(g.title)
        return [c for c in self.model.games if c.store != g.store and c.store in self.stores
                and c.id != "battlenet-app" and covers.norm(c.title) == n]

    def _dlc_rows(self, g, deals=True, first=None):
        """Blocking: (rows, error) for a game's DLC on its own store, your copies on other stores
        and every other store, grouped (the same DLC on several stores), with IsThereAnyDeal's best
        deals when there is a key. first(rows) gets what your own stores said, before the search."""
        store = self.stores[g.store]
        error = ""
        try:
            own = self._demo_dlcs(g) if self.demo else (store.dlcs(g) or [])
        except StoreError as e:
            own, error = [], str(e)
        for r in own:
            r.update(store=g.store, storeName=store.name, gameKey=g.key)
        mine = set()  # stores where you own it: their own list says what you own and have installed
        for c in [] if self.demo else self._copies(g):
            if c.store in mine:
                continue
            try:
                got = self.stores[c.store].dlcs(c)
            except Exception:  # noqa: BLE001 - the anonymous search below covers that store then
                continue
            if got is not None:
                mine.add(c.store)
                # gameKey: Install puts the DLC into that copy (installDlcs checks it again first)
                own += [dict(r, store=c.store, storeName=self.stores[c.store].name, gameKey=c.key) for r in got]
        if first is not None:
            first(dlcfinder.group([dict(r) for r in own], g.title))
        # then the same game's DLC on the other stores (Steam, GOG, Epic), each sold there
        rows = own + self._demo_other_dlcs(g) if self.demo else dlcfinder.rows(g, self.stores, own, _appid(g), mine)
        rows = dlcfinder.group(rows, g.title)
        # no store has a picture for it: the game's own wide art, so the row is never a blank tile
        art = next(iter(_heroes(g)), "") or _cover(g)
        for r in rows:
            if not r.get("image") and art:
                r["image"], r["artFromGame"] = art, True
        key = str(settings.get("itad_key") or "").strip()
        if key and deals and not self.demo:
            dlcfinder.deals(rows, key, wishlist.country())
        return rows, error

    @Slot(str)
    @Slot(str, bool)
    def loadDlcs(self, key, fresh=False):
        g = self.model.find(key)
        if not g:
            return
        store = self.stores[g.store]
        hit = self._dlc_cache.get(key)
        if hit and not fresh and time.time() - hit[0] < self.DLC_TTL:
            self.dlcsReady.emit(key, hit[1], store.dlc_note if any(r.get("store") == g.store for r in hit[1]) else "")
            return

        def early(rows):  # your own stores' lists show while the others are searched
            if rows:
                self._after.emit(lambda: (self.dlcsReady.emit(key, rows, ""), self.dlcsSearching.emit(key, True)))

        def work():
            try:
                rows, error = self._dlc_rows(g, first=early)
            except Exception as e:  # noqa: BLE001 - the window must not wait forever
                import traceback
                traceback.print_exc()
                return lambda msg=f"Could not look up DLC ({type(e).__name__})": (
                    self.dlcsReady.emit(key, [], msg), self.dlcsSearching.emit(key, False))
            note = store.dlc_note if any(r.get("store") == g.store for r in rows) else ""
            if (rows or not error) and not self.demo:  # the demo's made-up DLC never reach the real counts
                dlcfinder.remember(key, rows)

            def done():
                if rows or not error:
                    self._dlc_cache[key] = (time.time(), rows)
                    self.model.touch(key)
                self.dlcsReady.emit(key, rows, note if rows else error)
                self.dlcsSearching.emit(key, False)
            return done
        self._bg(work)

    @Slot(str)
    def dlcsSeen(self, key):
        """The DLC window was opened: the game's new DLC are not new any more, on every copy of it
        (the card shows the most of its copies, so one left over would keep the badge)."""
        if self.demo:
            return
        g = self.model.find(key)
        for k in [key] + ([c.key for c in self._copies(g)] if g else []):
            if dlcfinder.seen(k):
                self.model.touch(k)

    DLC_WATCH = 40          # games checked for new DLC in the background, the ones you care about most
    DLC_RECHECK = 86400     # each at most once a day

    def _dlc_tick(self):
        """Every 6 hours: look up the DLC of your favourites, installed and recently played games
        (slowly, one each few seconds), for the DLC counts on the cards and the "has DLC to get"
        filter, and announce DLC that came out since the last look."""
        QTimer.singleShot(6 * 3600 * 1000, self._dlc_tick)
        if self.demo or getattr(self, "_dlc_watching", False) or not settings.get("dlc_watch", True):
            return
        now = time.time()
        reps = [self.model.rep(grp) for grp in self.model.groups if not self.model.is_hidden(grp)]
        reps = [g for g in reps if g.store not in ("retro", "prism") and g.id != "battlenet-app"]

        def weight(g):
            grp = self.model.group_of(g.key) or [g]
            return (not shelves.in_group(grp, shelves.FAV), not any(c.installed for c in grp),
                    -self.model.group_value(grp, "lastPlayed"))
        reps.sort(key=weight)
        todo = [g for g in reps[:self.DLC_WATCH] if now - dlcfinder.summary(g.key).get("t", 0) > self.DLC_RECHECK]
        if not todo:
            return
        self._dlc_watching = True

        def work():
            news = []
            for g in todo:
                if getattr(self, "_quitting", False) or self._playing or self._steam_playing:
                    break  # never while a game runs: it may need the network
                try:
                    rows, error = self._dlc_rows(g, deals=False)  # counts only: no deal lookups
                except Exception:  # noqa: BLE001 - one game failing must not stop the rest
                    continue
                if rows or not error:
                    fresh = dlcfinder.remember(g.key, rows)
                    if fresh:
                        news.append((g.title, fresh))
                    self._after.emit(lambda k=g.key: self.model.touch(k))
                time.sleep(3)

            def finish():
                self._dlc_watching = False
                if "dlc" in self.proxy._tags:
                    self.proxy.refilter()
                if len(news) == 1:
                    title, items = news[0]
                    more = f" (+{len(items) - 1})" if len(items) > 1 else ""
                    self.toast.emit(f"New DLC for {title}: {items[0]}{more}")
                    self._notify(f"New DLC for {title}", items[0] + more)
                elif news:
                    self.toast.emit(f"New DLC for {len(news)} games")
                    self._notify(f"New DLC for {len(news)} games", ", ".join(t for t, _ in news[:4]))
            return finish
        self._bg(work)

    _dlc_pending = {}  # copy key -> DLC ids still to install after the running/queued one

    @Slot(str, str)
    def installDlc(self, key, dlc_id):
        """Install one owned DLC into the copy `key` (the game's own, or your copy of it on another
        store); it runs as a job on that copy, with progress like an install."""
        self.installDlcs([{"key": key, "id": dlc_id}])

    @Slot("QVariantList")
    def installDlcs(self, items):
        """Install owned DLC: [{"key": copy key, "id": DLC id}]. Each copy installs its DLC one
        after another (GOG fetches all owned DLC in one go); a DLC asked for while that copy is
        busy waits its turn. Everything is checked again here, as the window may be stale."""
        want = {}
        for it in items or []:
            k, i = str((it or {}).get("key") or ""), str((it or {}).get("id") or "")
            if k and i and i not in want.setdefault(k, []):
                want[k].append(i)
        for key, ids in want.items():
            g, store = self._guard(key)
            if not g:
                continue
            if not g.installed:
                self.toast.emit(f"Install {g.title} on {store.name} first, then its DLC")
                continue
            if store.id == "gog":
                ids = ids[:1]  # one update with --with-dlcs brings every owned DLC
            pending = self._dlc_pending.setdefault(key, [])
            if store.id == "gog" and pending:
                continue  # already coming: it brings this one too
            pending += [i for i in ids if i not in pending]
            if key in self.procs or key in self.model.jobs or key in self._paused:  # after what runs or waits now
                self.toast.emit(f"{g.title}: the DLC install starts when the current job finishes")
                self._touch(key)
                continue
            self._dlc_next(key)

    def _dlc_next(self, key):
        """Start the next waiting DLC install of a copy, if it can run now."""
        ids = self._dlc_pending.get(key) or []
        if not ids:
            self._dlc_pending.pop(key, None)
            return
        if key in self.procs or key in self.model.jobs or key in self._paused:
            return  # busy: _job_done calls again
        g, store = self.model.find(key), None
        if g:
            store = self.stores.get(g.store)
        if not g or not store or not g.installed:
            self._dlc_pending.pop(key, None)  # gone or uninstalled meanwhile: nothing to put DLC into
            return
        dlc_id = ids.pop(0)
        try:
            with runner.using(self._options_for(g)):
                cmd = store.install_dlc(g, dlc_id)
        except StoreError as e:
            self._dlc_pending.pop(key, None)
            self.toast.emit(str(e))
            self._touch(key)
            return
        self._forget_dlcs(key)
        self._start_job(g, "dlc", cmd)

    @Slot(str, result=bool)
    def dlcBusy(self, key):
        """A DLC install runs, waits in line or waits its turn on this copy."""
        job = (self.model.jobs.get(key) or {}).get("kind")
        return job == "dlc" or bool(self._dlc_pending.get(key)) or any(
            q[0].key == key and q[1] == "dlc" for q in self._queue)

    def _forget_dlcs(self, key):
        """Drop every DLC list that shows this copy (its own, and other copies' windows)."""
        for k, (_t, rows) in list(self._dlc_cache.items()):
            if k == key or any(r.get("gameKey") == key for r in rows):
                self._dlc_cache.pop(k, None)
        g = self.model.find(key)
        if g and g.store in self.stores:
            self.stores[g.store].changed()  # e.g. Epic's short-lived list of installed DLC

    @staticmethod
    def _demo_other_dlcs(g):
        others = [("gog", "GOG", "Digital Artbook", "€4.99"), ("epic", "Epic Games", "Expansion Pass", "€19.99 (-20%)"),
                  ("steam", "Steam", "Original Soundtrack", "€7.99"), ("gog", "GOG", "Original Soundtrack", "€6.49"),
                  ("steam", "Steam", "Expansion Pass", "€24.99")]
        rows = [{"id": f"x{i}", "title": f"{g.title}: {t}", "status": "available", "image": "", "price": p,
                 "url": "https://example.com", "canInstall": False, "store": sid, "storeName": name}
                for i, (sid, name, t, p) in enumerate(others) if sid != g.store]
        if g.store != "gog":  # a DLC of your GOG copy of the game: installs into that copy
            rows.append({"id": "g9", "title": f"{g.title}: Farewell Chapter", "status": "owned", "image": "", "price": "",
                         "url": "", "canInstall": True, "store": "gog", "storeName": "GOG", "gameKey": "gog:demo-copy"})
        return rows

    @staticmethod
    def _demo_dlcs(g):
        cdn = "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps"
        return [{"id": "1", "title": f"{g.title}: Expansion Pass", "status": "installed", "image": f"{cdn}/2778580/header.jpg",
                 "price": "", "url": "", "canInstall": False},
                {"id": "2", "title": f"{g.title}: Bonus Outfits", "status": "owned", "image": f"{cdn}/2778590/header.jpg",
                 "price": "", "url": "", "canInstall": True},
                {"id": "3", "title": f"{g.title}: Original Soundtrack", "status": "available", "image": f"{cdn}/3655690/header.jpg",
                 "price": "€9.99 (-30%)", "url": "https://store.steampowered.com", "canInstall": False}]

    def _options_for(self, g):
        # Battle.net games all run through the one launcher prefix, so they share its options.
        own = game_options.get(g.key)
        direct = g.store == "battlenet" and own.get("bnet_direct") and self.stores["battlenet"].direct_exe(g)
        # ...except one started without Battle.net (WoW): it runs on its own, with its own options
        opts = game_options.get("battlenet:battlenet-app") if g.store == "battlenet" and not direct else own
        from . import abtest
        proton = abtest.proton_now(g.key)
        if proton is not None:  # a Proton A/B test runs: this step's version, and record how it ran
            opts = dict(opts, proton=proton, perf_log=True)
        if getattr(self, "_log_once", "") == g.key:  # "Start with a Proton log": this start only
            extra = f"PROTON_LOG=1 PROTON_LOG_DIR={shlex.quote(self._proton_log_dir(g.key))}"
            opts = dict(opts, env=(str(opts.get("env") or "") + " " + extra).strip())
        return opts

    def _proton_log_dir(self, key):
        d = CACHE_DIR / "proton-logs" / re.sub(r"[^A-Za-z0-9_.-]", "_", key)
        d.mkdir(parents=True, exist_ok=True)
        return str(d)

    @Slot(str)
    def playWithLog(self, key):
        """Start the game once with Proton's log on (what ProtonDB and forums ask for)."""
        self._log_once = key
        self.toast.emit("Starting with a Proton log: open it from the game's menu when it closes")
        self.play(key)

    @Slot(str, result=str)
    def protonLog(self, key):
        """The newest Proton log of the game ("" if none)."""
        g = self.model.find(key)
        if not g:
            return ""
        d = CACHE_DIR / "proton-logs" / re.sub(r"[^A-Za-z0-9_.-]", "_", key)
        logs = sorted(d.glob("*.log"), key=lambda p: p.stat().st_mtime) if d.is_dir() else []
        if g.store == "steam":  # PROTON_LOG=1 %command% in Steam writes ~/steam-<appid>.log
            mine = Path.home() / f"steam-{_appid(g)}.log"
            if mine.is_file():
                logs = sorted(logs + [mine], key=lambda p: p.stat().st_mtime)
        return str(logs[-1]) if logs else ""

    # --- what changed on the system since a game last worked (syschanges.py) -----------------
    @Slot(str, result="QVariantMap")
    def whatChanged(self, key):
        from . import syschanges
        g = self.model.find(key)
        if not g:
            return {}
        last = float(self.model.group_value(self.model.group_of(key) or [g], "lastPlayed") or 0)
        since = last or time.time() - 30 * 86400
        gs = syschanges.groups(syschanges.changes_since(since))
        snap = syschanges.snapshot_before(min((x["when"] for x in gs), default=time.time())) if gs else {}
        for x in gs:
            x["whenText"] = time.strftime("%d %b", time.localtime(x["when"]))
        return {"since": time.strftime("%d %b", time.localtime(since)) if last else "",
                "groups": gs[:12], "more": max(0, len(gs) - 12),
                "snapshot": dict(snap, whenText=time.strftime("%d %b %H:%M", time.localtime(snap["when"]))) if snap else {},
                "bootMenu": syschanges.boot_menu_lists_snapshots(),
                "tool": "btrfs-assistant" if shutil.which("btrfs-assistant") else "timeshift" if shutil.which("timeshift") else "",
                "pacman": bool(shutil.which("pacman"))}

    @Slot("QVariantList")
    def undoSystemUpdate(self, pkgs):
        """Put these packages back to the version before their last update (pacman's cache)."""
        from . import syschanges
        changes = [c for c in syschanges.changes_since(0) if c["pkg"] in set(pkgs)]
        argv = syschanges.downgrade_argv(changes)
        if not argv or self.demo:
            self.toast.emit(_t("The earlier version is no longer in pacman's cache"))
            return
        self.toast.emit(_t("Putting back the earlier version (asks for your password)…"))

        def work():
            try:
                r = subprocess.run(host.argv(argv), capture_output=True, text=True, timeout=900)
            except (OSError, subprocess.TimeoutExpired) as e:
                return lambda m=str(e): self.toast.emit(f"Could not put it back: {m}")
            if r.returncode == 0:
                return lambda: self.toast.emit(f"Put back {len(changes)} packages: restart the PC if it was the kernel or graphics driver")
            err = ((r.stderr or r.stdout or "").strip().splitlines() or ["not allowed"])[-1][-160:]
            return lambda: self.toast.emit(f"Could not put it back: {err}")
        self._sys_pool.submit(lambda: self._after.emit(work()))

    @Slot(str)
    def openSnapshotTool(self, tool):
        launch = {"btrfs-assistant": ["btrfs-assistant-launcher"] if shutil.which("btrfs-assistant-launcher") else ["btrfs-assistant"],
                  "timeshift": ["timeshift-launcher"] if shutil.which("timeshift-launcher") else ["timeshift-gtk"]}.get(tool)
        if launch:
            self._detach(launch, {}, "", "snapshot-tool")

    @staticmethod
    def _log_tail(path):
        """The last 6 MB of a log as text (the end is where it went wrong); None without a readable log."""
        if not path:
            return None
        try:
            with open(path, "rb") as f:
                f.seek(max(0, os.path.getsize(path) - 6_000_000))
                return f.read().decode("utf-8", "replace")
        except OSError:
            return None

    @Slot(str)
    def copyReport(self, key):
        """A problem report for the game (report.py: this PC, how it started, what its Proton log
        says; paths shortened, no secrets) on the clipboard, to paste into a bug report or ProtonDB.
        Asking the PC (vulkaninfo, lspci) takes a moment, so it is made on a worker."""
        g = self.model.find(key)
        if not g:
            return
        path = self.protonLog(key)
        game = {"title": g.title, "key": g.key, "store": g.store}
        options = dict(self._options_for(g))

        def work():
            from . import logreader, report
            text = self._log_tail(path)
            log = logreader.read(text) if text is not None else {}
            body = report.build(game, log, options, report.system_info(), __version__)

            def done():
                QGuiApplication.clipboard().setText(body)
                self.toast.emit("Report copied: paste it where you ask for help")
            return done
        self._bg(work)

    @Slot(str, result="QVariantMap")
    def readProtonLog(self, key):
        """The newest Proton log, read (logreader.py): crash, missing libraries, first errors, fix."""
        from . import logreader, toastsi18n
        path = self.protonLog(key)
        text = self._log_tail(path)
        if text is None:
            return {}
        r = logreader.read(text)
        ex = r.pop("explain") or {}
        tr = toastsi18n.translate
        if ex:
            r["cause"] = tr(ex["cause"])
            r["detail"] = (tr("It needs %1. ").replace("%1", ex["needs"]) if ex.get("needs") else "") + tr(ex["base"])
            r["fix"] = ex.get("fix", "")
            label = ex.get("fixLabel") or {"vcrun": problems.WINETRICKS["vcrun2022"], "dotnet": problems.WINETRICKS["dotnet48"],
                                            "repair": "Repair files"}.get(r["fix"], "")
            r["fixLabel"] = tr(label) if label else ""
        r["path"] = path
        r["when"] = time.strftime("%d %b %H:%M", time.localtime(os.path.getmtime(path)))
        return r

    @Slot(str)
    def openProtonLog(self, key):
        path = self.protonLog(key)
        if path:
            QDesktopServices.openUrl(QUrl.fromLocalFile(path))

    @Slot(str, result="QVariantMap")
    def gameOptions(self, key):
        return game_options.get(key)

    def _after_steps(self, g):
        text = self._options_for(g).get("after")
        if text:
            from . import steps
            self._bg(lambda: (steps.after(g.key, text), None)[1])

    @Slot(str, str)
    def addStepPreset(self, key, preset):
        """Options > Before and after: add one of steps.PRESETS to the game's commands."""
        from . import steps
        p = steps.PRESETS.get(preset)
        if not p:
            return
        opts = game_options.get(key)
        for side in ("before", "after"):
            if p[side]:
                game_options.set(key, side, steps.add_preset(opts.get(side, ""), p[side]))
        self.gameChanged.emit(key)

    @Slot(str)
    def verifyGame(self, key):
        g, store = self._guard(key)
        if not g or key in self.procs:
            return
        try:
            cmd = store.verify(g)
        except StoreError as e:
            self.toast.emit(str(e))
            return
        self._start_job(g, "verify", cmd)

    @Slot(str)
    def resetPrefix(self, key):
        """Put the game's Proton prefix aside (renamed, not deleted); the next start makes a new one."""
        g = self.model.find(key)
        if not g:
            return
        path = runner.prefix_path(g.store, "launcher" if g.store == "battlenet" else g.id)
        if not os.path.isdir(path):
            self.toast.emit(f"{g.title} has no Proton prefix yet")
            return
        aside = f"{path}.old-{time.strftime('%Y%m%d-%H%M%S')}"
        os.rename(path, aside)
        self.toast.emit(f"Fresh Proton prefix for {g.title}; the old one is at {aside}")

    @Slot(str)
    def openLog(self, key):
        log = LOG_DIR / (re.sub(r"[^A-Za-z0-9_.-]", "_", key) + ".log")
        if not log.exists():
            logs = sorted(LOG_DIR.glob(re.sub(r"[^A-Za-z0-9_.-]", "_", key) + ".*log"), key=lambda p: -p.stat().st_mtime)
            log = logs[0] if logs else None
        if log:
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(log)))
        else:
            self.toast.emit("No log yet: it is written when the game runs")

    # --- btrfs compression (compress.py) ------------------------------------------------------
    _compressing = set()

    canCompress = Property(bool, lambda s: not s.demo and __import__("cornerplay.compress", fromlist=["available"]).available(
        str(settings.games_dir) if os.path.isdir(str(settings.games_dir)) else str(Path.home())), constant=True)

    @Slot(str, result="QVariantMap")
    def compressInfo(self, key):
        """For a game's More menu: {"can", "done", "busy", "auto"} (auto: the drive's own compress option)."""
        g = self.model.find(key)
        if not g or not g.installed or not g.install_path or self.demo:
            return {"can": False}
        from . import compress
        fs = compress.filesystem(g.install_path)
        return {"can": fs["btrfs"] and bool(shutil.which("btrfs")), "auto": fs["auto"],
                "done": bool(game_options.get(key).get("compressed")), "busy": key in self._compressing}

    @Slot(str)
    def compressGame(self, key):
        self._compress([key])

    @Slot()
    def compressIdle(self):
        """Storage: compress every installed game not played for a month (and not done before)."""
        month = time.time() - 30 * 86400
        keys = [g.key for g in self.model.games if g.installed and g.install_path
                and not game_options.get(g.key).get("compressed")
                and self.model.group_value(self.model.group_of(g.key) or [g], "lastPlayed") < month]
        if not keys:
            self.toast.emit("Nothing to compress: every game you have not played lately is done")
            return
        self._compress(keys)

    def _compress(self, keys):
        from . import compress
        todo = []
        for k in keys:
            g = self.model.find(k)
            if (g and g.installed and k not in self._compressing and k not in self.procs
                    and not any(p.get("key") == k for p in self._now_playing())):
                todo.append(g)
        if not todo:
            return
        self._compressing.update(g.key for g in todo)
        self.toast.emit(f"Compressing {todo[0].title}…" if len(todo) == 1 else f"Compressing {len(todo)} games, one at a time…")

        def work():
            total, failed = 0, []
            for g in todo:
                if getattr(self, "_quitting", False):
                    break
                if self._now_playing():  # a game started: never slow it down with disk work
                    failed.append(g.title)
                    continue
                try:
                    r = compress.compress(g.install_path)
                except Exception as e:  # its own thread: an escape would leave the game "Compressing…" for good
                    r = {"ok": False, "saved": 0, "error": str(e)}
                total += r["saved"]
                if r["ok"]:
                    self._after.emit(lambda k=g.key: game_options.set(k, "compressed", int(time.time())))
                else:
                    failed.append(g.title)

            def done():
                self._compressing.difference_update(g.key for g in todo)
                for g in todo:
                    self._touch(g.key)
                if total > 0:
                    self.toast.emit(f"Compressed: about {storage.nice(total)} freed")
                else:
                    self.toast.emit("Compressed (the drive was already compressing these files)")
                if failed:
                    self.toast.emit(f"Not compressed: {', '.join(failed[:3])}")
                self._notify(_t("Compression finished"), storage.nice(total) if total > 0 else "")
            return done
        # its own thread: it can take long, and the system pool must stay free for game starts
        import threading
        threading.Thread(target=lambda: self._after.emit(work()), daemon=True, name="compress").start()

    # --- TV mode on the TV (tvscreen.py) -------------------------------------------------------
    _tv_screen_undo = {}

    @Slot("QVariantList", str, result=str)
    def tvScreenFor(self, names, current):
        """The screen TV mode should open on ("" = stay), from Settings > TV mode > Screen."""
        from . import tvscreen
        return "" if self.demo else tvscreen.pick([str(n) for n in names or []], current, str(settings.get("tv_screen") or ""))

    @Slot(str)
    def tvScreenBest(self, name):
        """Hyprland: that screen at its best resolution and refresh rate while TV mode is on."""
        if self.demo or not name:
            return
        from . import tvscreen

        def work():
            undo = tvscreen.best(name)
            return lambda: setattr(self, "_tv_screen_undo", undo)
        self._bg(work)

    @Slot()
    def tvScreenRestore(self):
        undo, self._tv_screen_undo = self._tv_screen_undo, {}
        if undo:
            from . import tvscreen
            self._sys_pool.submit(lambda: tvscreen.restore(undo))

    # --- gaming CPU scheduler (scx.py) -----------------------------------------------------------
    schedulerAvailable = Property(bool, lambda s: __import__("cornerplay.scx", fromlist=["available"]).available(), constant=True)

    @Slot(result="QVariantList")
    def screenModes(self):
        """For a game's Options > Screen while playing: the modes of the screen in front."""
        from . import screenmode
        return [{"label": _t("As it is"), "value": ""}] + screenmode.choices()

    @Slot(bool)
    def setGamingScheduler(self, on):
        """Settings > Games: LAVD while playing. Turning it on the first time installs the polkit
        rule (one password), so later switches need none."""
        if not on:
            self.setSetting("focus_scheduler", False)
            return
        if settings.get("scx_rule"):
            self.setSetting("focus_scheduler", True)
            return
        from . import scx

        def work():
            err = scx.install_rule()

            def done():
                if err:
                    self.toast.emit(f"Gaming scheduler not turned on: {err}")
                    self.settingsChanged.emit()  # the switch flips back
                    return
                settings.set("scx_rule", True)
                self.setSetting("focus_scheduler", True)
                self.toast.emit("Gaming scheduler on: LAVD runs while you play")
            return done
        self._bg(work)

    @Slot(result="QVariantList")
    def gpuChoices(self):
        """Settings / Options > Graphics card, on PCs with two: [] on single-card PCs."""
        from . import gpu
        cards = gpu.gpus()
        if len(cards) < 2:
            return []
        out = [{"label": _t("Automatic (the fast one for games)"), "value": "auto"}]
        for kind in ("discrete", "integrated"):
            c = gpu.pick(kind, cards) or next((c for c in cards if c["integrated"] == (kind == "integrated")), None)
            if c:
                out.append({"label": gpu.label(c), "value": kind})
        return out

    ntsyncAvailable = Property(bool, lambda s: runner.ntsync_ok(), constant=True)
    # Fast cores (cores.py): "" on CPUs whose cores are all alike, else what they are
    fastCores = Property(str, lambda s: (__import__("cornerplay.cores", fromlist=["fast"]).fast().get("label", "")
                                         if __import__("shutil").which("taskset") else ""), constant=True)

    @Slot(result="QVariantList")
    def audioOutputs(self):
        """The sound outputs a game can use (Options > Sound output): [{label, value}]."""
        from . import audioout
        return [{"label": o["label"], "value": o["name"]} for o in audioout.outputs()]

    @Slot(str, str, "QVariant")
    def setGameOption(self, key, name, value):
        if isinstance(value, str):
            value = value.strip()
            if name == "cover" and value.startswith("file://"):
                value = QUrl(value).toLocalFile()
        game_options.set(key, name, value)
        self._touch(key)
        if name == "freeze_away":
            self._update_freezer()

    def _proton_versions(self):
        versions = runner.proton_versions()
        current = settings.get("proton")
        if current not in [v["value"] for v in versions]:
            versions.append({"label": f"Custom: {current}", "value": current})
        return versions

    protonsChanged = Signal()
    protonVersions = Property("QVariantList", _proton_versions, notify=protonsChanged)
    geStatusChanged = Signal()

    def _ge_status(self):
        return self._ge

    geStatus = Property("QVariantMap", _ge_status, notify=geStatusChanged)

    def _set_ge(self, **values):
        self._ge = dict(self._ge, **values)
        self.geStatusChanged.emit()

    # Proton-CachyOS: the same as GE, from CachyOS's GitHub releases (v3 build on newer CPUs).
    cachyStatusChanged = Signal()
    _cachy = {"latest": "", "installed": "", "busy": False, "progress": 0.0, "error": "", "upToDate": False}
    cachyStatus = Property("QVariantMap", lambda s: s._cachy, notify=cachyStatusChanged)

    def _set_cachy(self, **values):
        self._cachy = dict(self._cachy, **values)
        self.cachyStatusChanged.emit()

    @Slot()
    def checkCachy(self):
        def work():
            try:
                tag, url, _ = proton.latest_cachyos()
            except Exception as e:
                return lambda msg=f"Could not check: {type(e).__name__}": self._set_cachy(error=msg)
            stem = os.path.basename(url).removesuffix(".tar.xz")
            have = proton.installed_cachyos()
            return lambda: self._set_cachy(latest=tag.replace("cachyos-", ""), installed=have[0] if have else "",
                                           error="", upToDate=stem in have)
        self._bg(work)

    @Slot()
    def downloadCachy(self):
        if self._cachy.get("busy"):
            return
        self._set_cachy(busy=True, progress=0.0, error="")

        def report(pct):
            self._after.emit(lambda: self._set_cachy(progress=pct))

        def work():
            try:
                name, fresh = proton.download_cachyos(report)
            except Exception as e:
                return lambda msg=str(e)[:160]: (self._set_cachy(busy=False, error=msg), self.toast.emit("Proton-CachyOS download failed"))

            def done():
                self._set_cachy(busy=False, installed=name, upToDate=True, progress=100.0)
                self.protonsChanged.emit()
                self.toast.emit(f"{name} installed: pick it under Proton version" if fresh else f"{name} is already the newest")
            return done
        self._bg(work)

    @Slot()
    def checkGe(self):
        """Look up the newest GE-Proton (one small GitHub request)."""
        def work():
            try:
                tag, _, _ = proton.latest_ge()
            except Exception as e:
                return lambda msg=f"Could not check: {type(e).__name__}": self._set_ge(error=msg)
            have = proton.installed_ge()
            return lambda: self._set_ge(latest=tag, installed=have[0] if have else "", error="",
                                        upToDate=bool(have) and have[0].startswith(tag))
        self._bg(work)

    @Slot()
    def downloadGe(self):
        if self._ge.get("busy"):
            return
        self._set_ge(busy=True, progress=0.0, error="")

        def report(pct):
            self._after.emit(lambda: self._set_ge(progress=pct))

        def work():
            try:
                name, fresh = proton.download_ge(report)
            except Exception as e:
                return lambda msg=str(e)[:160]: (self._set_ge(busy=False, error=msg), self.toast.emit("GE-Proton download failed"))

            def done():
                self._set_ge(busy=False, installed=name, upToDate=True, progress=100.0)
                self.protonsChanged.emit()
                self.toast.emit(f"{name} installed" if fresh else f"{name} is already the newest")
            return done
        self._bg(work)

    @Slot()
    def getSteamProton(self):
        """Ask Steam to install Proton Experimental; it then shows up in the list."""
        steam = self.stores["steam"]
        client = steam.client()
        if not client:
            self.toast.emit("Steam is not installed")
            return
        self._detach([*client, f"steam://install/{proton.PROTON_EXPERIMENTAL_APPID}"], {}, "", "steam-proton")
        self.toast.emit("Steam is installing Proton Experimental; it appears in this list when done")

    steamShortcutChanged = Signal()

    def _shortcut_status(self):
        return self._shortcut

    steamShortcut = Property("QVariantMap", _shortcut_status, notify=steamShortcutChanged)

    def _steam_candidates(self):
        return [g for g in self.model.games if steamgames.eligible(g)
                and not game_options.get(g.key).get("hidden")]

    def _set_shortcut(self, **values):
        self._shortcut = dict(self._shortcut, **values)
        self.steamShortcutChanged.emit()

    @Slot()
    def checkSteamShortcut(self):
        wanted = {g.key for g in self._steam_candidates()}

        def work():
            st = steamshortcut.status()
            have = steamgames.in_steam_keys()
            return lambda: self._set_shortcut(**st, games=len(wanted), gamesInSteam=len(wanted & have),
                                              inSync=bool(st["accounts"]) and have == wanted)
        self._bg(work)

    def _steam_job(self, fn, start_msg):
        """Run fn (which edits Steam's files) with Steam closed; reopen Steam if it was open."""
        if self.demo:
            self.toast.emit("Demo mode: Steam is not changed")
            return
        if steamshortcut.in_game_mode():
            self.toast.emit("Switch to Desktop Mode to change Steam's library")
            return
        self._set_shortcut(busy=True, progress="")
        self.toast.emit(("Closing Steam… " if steamshortcut.steam_running() else "") + start_msg)

        def work():
            was_running = steamshortcut.steam_running()
            try:
                if was_running and not steamshortcut.close_steam():
                    raise RuntimeError("Steam did not close; quit it yourself and try again")
                msg = fn()
            except Exception as e:
                msg = str(e)
            finally:
                if was_running:
                    steamshortcut.start_steam()
            return lambda: (self._set_shortcut(busy=False, progress=""), self.toast.emit(msg), self.checkSteamShortcut())
        self._bg(work)

    @Slot(str, result="QVariantMap")
    def steamProton(self, key):
        """{"choices", "current"} for a Steam game's Proton picker (Steam's own per-game setting)."""
        g = self.model.find(key)
        root = self.stores["steam"].root()
        if not g or g.store != "steam" or not root:
            return {"choices": [], "current": ""}
        return {"choices": steamcompat.choices(str(root)), "current": steamcompat.current(str(root), g.id)}

    @Slot(str, str)
    def setSteamProton(self, key, name):
        """Set which Proton Steam runs this game with ("" = Steam decides). Closes Steam meanwhile."""
        g = self.model.find(key)
        root = self.stores["steam"].root()
        if not g or g.store != "steam" or not root:
            return
        label = next((c["label"] for c in steamcompat.choices(str(root)) if c["value"] == name), name)

        def fn():
            steamcompat.set_tool(str(root), g.id, name)
            return (f"{g.title} now runs with {label}. Steam downloads it the first time if needed."
                    if name else f"{g.title} uses Steam's choice of Proton again")
        self._steam_job(fn, f"Setting {g.title} to {label or 'Steam default'}…")

    @Slot()
    def addGamesToSteam(self):
        """Add every installed (not hidden) Epic, GOG, Amazon and Battle.net game to Steam with artwork."""
        games = self._steam_candidates()
        if steamshortcut.in_game_mode() and not self.demo:
            return self._game_mode_sync(len(games))

        def report(n, total):
            self._after.emit(lambda: self._set_shortcut(progress=f"{n} of {total}"))

        def fn():
            added, removed = steamgames.sync_games(games, progress=report)
            parts = [f"{added} games are in Steam with artwork"] + ([f"{removed} removed"] if removed else [])
            return ", ".join(parts) + ". Find them in Game Mode under Non-Steam."
        self._steam_job(fn, f"Adding {len(games)} games to Steam and fetching their artwork…")

    @Slot()
    def addToSteam(self):
        """Add Cornerplay itself (opens in TV mode)."""
        theme = dict(self._theme)
        self._steam_job(lambda: f"Cornerplay is in Steam ({steamshortcut.add(theme)} account(s))",
                        "Adding Cornerplay to Steam…")

    def _game_mode_sync(self, count):
        """Game Mode: Steam has to restart to show new non-Steam games, and Cornerplay is one of
        Steam's games, so a helper outside Steam does it (steamgames.run_helper)."""
        write_json(LIBRARY_CACHE, [g.to_dict() for g in self.model.games])  # what the helper reads
        try:
            steamgames.start_helper()
        except OSError as e:
            self.toast.emit(f"Could not update Steam: {e}")
            return
        self._game_mode_asked = True
        self.toast.emit(f"Steam restarts now to add {count} games to Game Mode (about 20 seconds). "
                        "Open Cornerplay again from your library afterwards.")

    def _auto_steam(self):
        """With the setting on: bring Steam's list in line with installed games while Steam is closed.
        In Game Mode Steam never closes: say once that a restart would add the new ones."""
        if self.demo or not settings.get("steam_games") or self._shortcut.get("busy"):
            return
        games = self._steam_candidates()
        game_mode = steamshortcut.in_game_mode()

        def work():
            if not steamshortcut.accounts():
                return None
            have, want = steamgames.in_steam_keys(), {g.key for g in games}
            if have == want:
                return None
            if game_mode:
                new = len(want - have)
                if not new or getattr(self, "_game_mode_told", None) == want:
                    return None

                def tell():
                    self._game_mode_told = want
                    self.toast.emit(f"{new} installed games are not in Game Mode yet. Settings > Games > "
                                    "Add games to Steam restarts Steam to add them.")
                return tell
            if steamshortcut.steam_running():
                return None
            try:
                added, removed = steamgames.sync_games(games)
            except Exception:
                return None
            return lambda: (self.toast.emit(f"Steam library updated ({added} games)"), self.checkSteamShortcut())
        self._bg(work)

    @Slot()
    def rescanProtons(self):
        self.protonsChanged.emit()

    @Slot(str)
    def play(self, key):
        if key == "battlenet:battlenet-app" and not self.demo and self._show_battlenet():
            return  # already running, out of sight: bring it forward instead of a second start
        self._play(key, "download")

    def _show_battlenet(self):
        from . import bnethide
        store = self.stores.get("battlenet")
        if not store or not bnethide.available() or not battlenet.launcher_running(store):
            return False
        return bnethide.show()

    def _battlenet_warm(self):
        """Settings > Battle.net ready in the background: started hidden once per run, so its
        games start in seconds (it takes half a minute to open under Proton)."""
        from . import bnethide
        store = self.stores.get("battlenet")
        if (self.demo or getattr(self, "_bnet_warmed", False) or not settings.get("battlenet_warm")
                or not store or not store.launcher_exe() or not bnethide.available()):
            return
        self._bnet_warmed = True

        def work():
            if battlenet.launcher_running(store):
                return None
            bnethide.rule(True)  # stays while this setting is on: its windows open hidden
            g = self.model.find("battlenet:battlenet-app")
            cmd = store.launch(g) if g else None
            return (lambda: self._detach(cmd.argv, cmd.env, cmd.cwd, "battlenet-warm")) if cmd else None
        self._bg(work)

    @Slot(str, str)
    def resolveConflict(self, key, choice):
        """After a save conflict: "cloud", "local", or "skip" (play without syncing)."""
        self._play(key, {"cloud": "force-download", "local": "force-upload"}.get(choice, "skip"))

    @Slot(str)
    def syncNow(self, key):
        g = self.model.find(key)
        if not g or self.demo:
            return

        def work():
            res = saves.sync(g, "both")
            if res["status"] == "conflict":
                return lambda: self.saveConflict.emit(key, res["local"], res["cloud"])
            return lambda: self.toast.emit(f"{g.title}: {res['message']}")
        self.toast.emit(f"Syncing saves for {g.title}…")
        self._bg(work)

    def _vulkan_warning(self, g):
        """Before a Proton game: say so when the GPU has no Vulkan driver (it would just crash)."""
        if g.store in ("epic", "gog", "amazon", "battlenet", "custom", "humble") and g.extra.get("platform") != "linux":
            msg = runner.vulkan_problem()
            if msg:
                self.toast.emit(msg)
                return True
        return False

    # --- saves shared between your PCs (savebackup.share / newer_elsewhere) -------------------
    savesNewer = Signal(str, "QVariantMap")   # key, {"name": the other PC, "when", "path"}
    _sync_ok = {}                              # key -> the save question was answered for this start

    def _shares_saves(self, g):
        """Saves go through the sync folder for games with no cloud saves of their own."""
        from .personal import sync_root
        if self.demo or not settings.get("sync_saves") or not settings.get("save_backups") or not sync_root():
            return False
        if g.store in ("steam", "battlenet"):
            return False  # Steam Cloud and Battle.net keep their games' saves themselves
        return not saves.enabled_for(g)

    @Slot(str, str)
    def useSharedSave(self, key, path):
        g = self.model.find(key)
        if not g:
            return

        def work():
            try:
                n = savebackup.take(g, path, _appid(g))
            except Exception as e:
                return lambda m=str(e): self.toast.emit(f"Could not use that save: {m}")

            def go():
                self.toast.emit(f"{g.title}: {n} save files from your other PC are in place")
                self._sync_ok[key] = True
                self.play(key)
            return go
        self._bg(work)

    @Slot(str)
    def keepLocalSave(self, key):
        self._sync_ok[key] = True
        self.play(key)

    # The launch card in the window: "start" (getting ready), then "ok" or "fail"; "cancel" when a
    # save conflict needs an answer first.
    launching = Signal(str, str)
    _starting = {}  # key -> when its launch began (or succeeded): a second press then starts nothing
    START_GRACE = 12  # seconds a game gets to show its window before Play starts another copy

    def _launch_state(self, key, state):
        if state == "start" or state == "ok":
            self._starting[key] = time.monotonic()
        else:
            self._starting.pop(key, None)
        self.launching.emit(key, state)

    def _play(self, key, mode):
        g, store = self._guard(key)
        if not g:
            return
        began = self._starting.get(key)
        if began is not None and time.monotonic() - began < self.START_GRACE:
            self.toast.emit(f"{g.title} is already starting")
            return
        why = self._family_block()
        only = family.rules(personal.current())["only"]
        if not why and only and not shelves.in_group(self.model.group_of(key) or [g], only):
            why = _t("This game is not in the games allowed for %1").replace("%1", personal.current())
        if why:
            self.toast.emit(why)
            return
        self._launch_state(key, "start")
        self._vulkan_warning(g)  # warn, but still try: the check should never stop a game that would run
        self._prelaunch(g)
        opts = self._options_for(g)
        sync = saves.enabled_for(g) and mode != "skip"
        if sync:
            self.toast.emit(f"Syncing saves for {g.title}…")

        share = self._shares_saves(g) and not self._sync_ok.pop(key, False)

        def work():
            if share:  # another PC played it since: ask which save to use (nothing is overwritten unasked)
                try:
                    newer = savebackup.newer_elsewhere(g, _appid(g))
                except Exception:
                    newer = None
                if newer:
                    info = {"name": newer["name"], "path": newer["path"],
                            "when": _short_date(newer["newest"]) + time.strftime(", %H:%M", time.localtime(newer["newest"]))}
                    return lambda: (self._launch_state(key, "cancel"), self.savesNewer.emit(key, info))
            if sync:
                res = saves.sync(g, mode)
                if res["status"] == "conflict":
                    return lambda: (self._launch_state(key, "cancel"), self.saveConflict.emit(key, res["local"], res["cloud"]))
                if res["status"] == "error":
                    self._worker_toast.emit(f"{g.title}: {res['message']} (launching anyway)")
            if settings.get("save_backups") and g.id != "battlenet-app":
                try:  # never let a backup stop the game from starting
                    if savebackup.backup(g, _appid(g)):
                        self._worker_toast.emit(f"Saves of {g.title} backed up")
                except Exception:
                    pass
            if opts.get("before"):  # the game's own "before it starts" commands (steps.py)
                from . import steps
                failed = steps.before(g.key, opts["before"])
                if failed:
                    self._worker_toast.emit(_t("A command before the game did not work:") + " " + failed[0])
            try:
                with runner.using(opts):
                    cmd = store.launch(g)
            except Exception as e:  # a store said no (sign-in expired, files missing): say so at once
                msg = str(e) or type(e).__name__
                return lambda: (self._launch_state(key, "fail"), self.toast.emit(f"Could not start {g.title}: {msg}"))
            if opts.get("args") and g.store in ("epic", "gog", "amazon", "custom", "humble"):
                cmd.argv += shlex.split(opts["args"])
            return lambda: self._start(g, cmd, saves.enabled_for(g))
        self._bg(work)

    def _hide_steam(self, g):
        """Hyprland / Windows: Steam's own windows ("Launching...", its main window) stay out of
        sight until its game is up (launcherhide.py). Steam games are not started through
        session.py (no saves to sync, no playtime to time), so this is where that happens."""
        import threading
        from . import launcherhide
        from .osinfo import WINDOWS
        if g.store != "steam" or not str(g.id).isdigit() or not settings.get("launchers_hide"):
            return
        spec = launcherhide.get("steam")
        if not spec or not launcherhide.available():
            return

        def need(title):  # a sign-in, Steam Guard or an error: its window is in front
            if title:
                what = f" ({title})" if title != spec.name else ""
                self._worker_toast.emit(f"{spec.name} needs you{what} before {g.title} can start")
        hider = launcherhide.Hider(
            spec, started=lambda: g.id in steamrun.running(), on_need=need,
            shown=None if WINDOWS else (lambda: launcherhide.has_window(f"steam_app_{g.id}"))).start()
        threading.Thread(target=hider.finish, daemon=True).start()  # puts Steam's windows away when the game is up

    def _start(self, g, cmd, sync):
        self._log_once = ""  # a Proton log was asked for this start only
        self._hide_steam(g)  # before Steam gets the order: the window rule is in place when it opens
        if settings.get("game_workspace") and not self._now_playing():
            from . import hypr  # Hyprland: the game opens on an empty workspace; back after
            if hypr.running():
                here = hypr.workspace()
                if here and hypr.focus_workspace("empty"):
                    self._ws_return = here
                    QTimer.singleShot(60000, self._ws_fallback)  # a game that never really started
        log = str(LOG_DIR / (re.sub(r"[^A-Za-z0-9_.-]", "_", g.key) + ".log"))
        if (g.store in saves.SUPPORTED or g.store in playtime.TIMED) and g.id != "battlenet-app":
            job = CACHE_DIR / f"sessions/job-{os.getpid()}-{int(time.time() * 1000)}.json"
            write_json(job, {"game": g.to_dict(), "argv": cmd.argv, "env": cmd.env, "cwd": cmd.cwd,
                             "log": log, "sync": sync})
            pkg_root = str(Path(__file__).resolve().parent.parent)
            env = dict(cmd.env)
            env["PYTHONPATH"] = pkg_root + (os.pathsep + os.environ["PYTHONPATH"] if os.environ.get("PYTHONPATH") else "")
            ok = self._detach(python_argv("cornerplay.session", str(job)), env, "", g.key + ".session")
        else:
            ok = self._detach(cmd.argv, cmd.env, cmd.cwd, g.key)
        self._launch_state(g.key, "ok" if ok else "fail")
        if not ok and getattr(self, "_ws_return", ""):
            from . import hypr
            hypr.focus_workspace(self._ws_return)
            self._ws_return = ""
        if not ok:
            self.toast.emit(f"Could not start {g.title} (log: {LOG_DIR})")

    # --- now playing ------------------------------------------------------------
    nowPlayingChanged = Signal()
    _playing = {}  # key -> {"title", "since", "pid"}

    _steam_playing = {}  # "steam:<appid>" -> {"title", "since", "steam": True}
    _steam_checking = False

    def _now_playing(self):
        return [dict(v, key=k) for k, v in self._playing.items()] + \
               [dict(v, key=k) for k, v in self._steam_playing.items() if k not in self._playing]

    def _check_steam_running(self):
        if self._steam_checking or "steam" not in self.stores:
            return
        self._steam_checking = True

        def work():
            try:
                ids = steamrun.running()
            except Exception:
                ids = None

            def apply():
                self._steam_checking = False
                if ids is None:
                    return
                now = time.time()
                keys = {f"steam:{i}" for i in ids}
                changed = False
                for key in keys - set(self._steam_playing):
                    g = self.model.find(key)
                    self._steam_playing[key] = {"title": g.title if g else "A Steam game", "since": now, "steam": True}
                    changed = True
                for key in set(self._steam_playing) - keys:
                    info = self._steam_playing.pop(key)
                    changed = True
                    if self.model.find(key):
                        self._after_steps(self.model.find(key))
                    try:
                        playtime.record(key, info["since"], now, log_only=True)
                    except OSError:
                        pass
                    self._recap(key, now - info["since"])
                if changed:
                    self.nowPlayingChanged.emit()
            return apply
        self._bg(work)

    nowPlaying = Property("QVariantList", _now_playing, notify=nowPlayingChanged)

    # --- controller as keyboard and mouse (padkeys.py) --------------------------------------
    _keys_for = ""  # the game whose layout is running

    def _keys_check(self):
        """A game with a keyboard layout is running: map the controller onto keys while it is
        in front; stop when it closes."""
        pad = getattr(self, "gamepad", None)
        if pad is None or self.demo:
            return
        from . import padkeys
        want, layout = "", None
        for p in self._now_playing():
            g = self.model.find(p["key"])
            name = game_options.get(p["key"]).get("pad_keys") or ""
            if g and name:
                layout = padkeys.template(name, settings.get("pad_keys_custom"))
                if layout:
                    want = p["key"]
                    break
        if want == self._keys_for:
            return
        self._keys_for = want
        if not want:
            pad.set_mapper(None)
            return
        try:
            pad.set_mapper(padkeys.Mapper(layout))
            self.toast.emit("Controller as keyboard and mouse is on for this game (Guide still opens Cornerplay)")
        except OSError as e:
            self._keys_for = ""
            self.toast.emit("Could not make a virtual keyboard (" + (e.strerror or str(e)) + "): /dev/uinput needs to be "
                            "writable (Steam's steam-devices udev rules allow it)")

    @Slot(result="QVariantMap")
    def padKeysInfo(self):
        """For the layout editor: the templates, the custom layout, what can be chosen."""
        from . import padkeys, kbdmouse
        return {"templates": [{"id": k, "name": v["name"]} for k, v in padkeys.TEMPLATES.items()],
                "custom": settings.get("pad_keys_custom") or {}, "order": padkeys.ORDER,
                "actions": padkeys.ACTIONS, "sticks": padkeys.STICKS, "available": kbdmouse.available(),
                "layouts": {k: v for k, v in padkeys.TEMPLATES.items()}}

    # --- focus while playing (focus.py) ---------------------------------------------------
    def _focus_check(self):
        playing = bool(self._now_playing())
        if playing and self._focus is None and not self.demo:
            want = {k: bool(settings.get("focus_" + k)) for k in ("dnd", "awake", "power")}
            first = self._now_playing()[0]
            own = game_options.get(first["key"])
            want["tdp"] = int((own["tdp"] if "tdp" in own else settings.get("tdp")) or 0)
            sink = own.get("audio_out") or ""
            if sink and sink != "default":
                want["audio"] = sink
            # the rule that lets it switch without a password is installed with the setting
            want["scheduler"] = bool(settings.get("focus_scheduler") and settings.get("scx_rule"))
            want["lowlat"] = bool(settings.get("focus_lowlat"))
            want["quantum"] = own.get("audio_lowlat") is True
            want["hdr"] = own.get("hdr_desktop") is True and own.get("gamescope") is not True
            if own.get("gamescope") is not True:  # gamescope sets its own size and refresh
                want["screen"] = own.get("screen_mode") or ""
                want["vrr"] = own.get("screen_vrr") is True
            if settings.get("clips"):
                want["clips"] = first.get("title") or "Game"
            self.lightsFor(self.gameColour(first["key"]))
            self._focus = {}
            if settings.get("focus_downloads"):
                self._focus_paused = [k for k, j in list(self.model.jobs.items()) if j.get("kind") in self.PAUSABLE]
                self._focus_paused += [g.key for g, kind, _c in list(self._queue) if kind in self.PAUSABLE and g.key not in self._focus_paused]
                for k in self._focus_paused:
                    self.pauseDownload(k)
                if self._focus_paused:
                    self.toast.emit(f"Downloads paused while you play ({len(self._focus_paused)})")
            from . import focus

            def start():
                undo = focus.begin(want)
                self._after.emit(lambda: self._focus_started(undo))
            self._sys_pool.submit(start)
        elif not playing and self._focus is not None:
            self._focus_stop()

    def _update_freezer(self):
        """Games with Options > Pause when you switch away (freeze.py, Hyprland)."""
        want = {}
        for key, info in self._playing.items():
            if game_options.get(key).get("freeze_away") is not True:
                continue
            if info.get("pids"):  # Battle.net's games: found by their folder
                want[key] = {"pids": info["pids"]}
            elif info.get("pid") and not key.startswith("battlenet:"):
                want[key] = {"root": int(info["pid"])}
        fr = getattr(self, "_freezer", None)
        if not want and fr is None:
            return
        if fr is None:
            from . import freeze
            fr = self._freezer = freeze.Freezer(
                on_frozen=lambda k: self._worker_toast.emit(
                    _t("Paused while you are away:") + " " + ((self._playing.get(k) or {}).get("title") or k)))
        fr.set_games(want)

    def _focus_started(self, undo):
        if self._focus is None or not self._now_playing():  # the game closed meanwhile
            from . import focus
            self._sys_pool.submit(lambda: focus.end(undo))
            return
        self._focus = undo
        if undo.get("tdp_error"):
            self.toast.emit(_t("Power limit not set: ") + undo["tdp_error"])
        if settings.get("clips") and undo.get("clips") is None:
            self.toast.emit(_t("Clips need gpu-screen-recorder"))

    hudLevelChanged = Signal()
    hudLevel = Property(str, lambda s: __import__("cornerplay.hudlevels", fromlist=["level"]).level(), notify=hudLevelChanged)

    @Slot(str)
    def setHudLevel(self, name):
        from . import hudlevels
        if hudlevels.set_level(name):
            self.hudLevelChanged.emit()

    @Slot()
    def takeScreenshot(self):
        """Guide + X: the screen now, into ~/Pictures/Screenshots named after the game being played,
        so the game's page and the Screenshots page show it (screenshots.py matches it by time)."""
        if self.demo:
            return
        from . import screenshots
        playing = self._now_playing()
        title = re.sub(r'[\\/:*?"<>|]+', "", (playing[0].get("title") if playing else "") or "Cornerplay").strip() or "Cornerplay"
        folder = screenshots.pictures_dir() / "Screenshots"
        path = folder / f"{title} {time.strftime('%Y-%m-%d %H-%M-%S')}.png"
        if os.environ.get("WAYLAND_DISPLAY") and shutil.which("grim") and os.environ.get("XDG_CURRENT_DESKTOP", "") != "gamescope":
            argv = ["grim", str(path)]
        elif shutil.which("spectacle"):
            argv = ["spectacle", "-b", "-n", "-f", "-o", str(path)]
        elif shutil.which("gnome-screenshot"):
            argv = ["gnome-screenshot", "-f", str(path)]
        else:
            self.toast.emit("Screenshots need grim, Spectacle or GNOME Screenshot")
            return

        def work():
            folder.mkdir(parents=True, exist_ok=True)
            try:
                ok = subprocess.run(argv, capture_output=True, timeout=20).returncode == 0 and path.exists()
            except (OSError, subprocess.TimeoutExpired):
                ok = False

            def done():
                if ok:
                    self.toast.emit(f"Screenshot saved: {path.name}")
                    self._notify(_t("Screenshot saved"), str(path))
                else:
                    self.toast.emit("The screenshot did not work")
            return done
        self._bg(work)

    @Slot()
    def saveClip(self):
        """The last 30 seconds of the game being played, to ~/Videos/Cornerplay/<game>/ (clips.py)."""
        from . import clips
        proc = (self._focus or {}).get("clips")
        if clips.save(proc):
            self.toast.emit(_t("Clip saved: the last %1 seconds").replace("%1", str(clips.CLIP_SECONDS)))
            self._notify(_t("Clip saved"), str(clips.folder((self._now_playing() or [{}])[0].get("title", ""))))
        elif not settings.get("clips"):
            self.toast.emit(_t("Clips are off: Settings > Games > Clips"))
        else:
            self.toast.emit(_t("No game is recording right now"))

    clipsAvailable = Property(bool, lambda s: bool(shutil.which("gpu-screen-recorder")), constant=True)
    tdpAvailable = Property(bool, lambda s: __import__("cornerplay.tdp", fromlist=["available"]).available(), constant=True)

    def _ws_fallback(self):
        """A minute after a start: no game running (it closed at once, or never opened its window)
        means the empty workspace is of no use: back to where you were."""
        if getattr(self, "_ws_return", "") and not self._now_playing():
            from . import hypr
            back, self._ws_return = self._ws_return, ""
            self._sys_pool.submit(lambda: hypr.focus_workspace(back))

    def _focus_stop(self):
        QTimer.singleShot(5000, self._check_goals)  # the session is in the log by then
        back, self._ws_return = getattr(self, "_ws_return", ""), ""
        if back:  # the workspace you were on before the game (game_workspace)
            from . import hypr
            self._sys_pool.submit(lambda: hypr.focus_workspace(back))
        undo, self._focus = self._focus or {}, None
        from . import focus
        self._sys_pool.submit(lambda: focus.end(undo))
        paused, self._focus_paused = self._focus_paused, []
        for k in paused:  # a few seconds later: the game's own last writes go first
            QTimer.singleShot(3000, lambda k=k: self.resumeDownload(k))

    # A game you played for a while just closed: the window shows a small recap card with
    # how long it was, the total, and quick ways to rate it, mark it finished or leave a note.
    sessionRecap = Signal(str, "QVariantMap")
    RECAP_MIN_SECONDS = 180

    # --- the in-game panel (Guide + Y on a controller, or `cornerplay --overlay`) ------------
    overlayRequested = Signal()
    quickAccessRequested = Signal()  # Guide + A (or Share) while a game is in front, or `cornerplay --quick`
    launcherRequested = Signal()     # `cornerplay --launcher`: the small search-and-play window (QuickLauncher.qml)

    @Slot(QObject)
    def markOverlay(self, window):
        """In gamescope only one app is shown at a time; a window marked as its external overlay
        is drawn over the game instead (how MangoHud's mangoapp and Steam's overlay do it)."""
        if not syscontrol.in_gamescope() or not window or self.demo:
            return
        try:
            wid = int(window.winId())
        except (AttributeError, TypeError, ValueError):
            return
        if getattr(window, "_cp_overlay", None) == wid:
            return
        cmd = host.argv(["xprop", "-id", str(wid), "-f", "GAMESCOPE_EXTERNAL_OVERLAY", "32c",
                         "-set", "GAMESCOPE_EXTERNAL_OVERLAY", "1"])
        # Before the window is shown: gamescope decides what a window is when it is mapped.
        try:
            r = subprocess.run(cmd, capture_output=True, timeout=3)
            ok = r.returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            ok = False
        window._cp_overlay = wid
        if os.environ.get("CORNERPLAY_DEBUG"):
            print(f"markOverlay window={wid:#x} platform={QGuiApplication.platformName()} ok={ok}", file=sys.stderr)

    @Slot(result="QVariantMap")
    def overlayInfo(self):
        """What the in-game panel shows: the game being played, how long, its note, the
        screenshots taken this session and the PC's battery. Empty game when nothing runs."""
        playing = self._now_playing()
        if self.demo and not playing:
            playing = [{"key": "steam:1245620", "title": "Elden Ring", "since": time.time() - 47 * 60}]
        out = {"battery": _battery()}
        if not playing:
            return out
        p = max(playing, key=lambda v: v.get("since") or 0)
        g = self.game(p["key"]) or {}
        since = float(p.get("since") or time.time())
        shots = 0
        if not self.demo:
            from . import screenshots
            for folder in screenshots.folders():
                shots += sum(1 for _path, t in screenshots._images(folder) if t >= since)
        else:
            shots = 3
        out.update(key=p["key"], title=g.get("title") or p.get("title") or "", since=since,
                   minutes=int((time.time() - since) // 60), total=float(g.get("playtime") or 0) / 3600,
                   note=g.get("note") or "", covers=g.get("covers") or [], heroes=g.get("heroes") or [],
                   shots=shots, steam=bool(p.get("steam")))
        return out

    def _recap(self, key, seconds):
        if not key or seconds < self.RECAP_MIN_SECONDS:
            return
        g = self.game(key)
        if not g:
            return
        self.sessionRecap.emit(key, {"title": g.get("title") or "", "minutes": int(seconds // 60),
                                     "total": float(g.get("playtime") or 0), "covers": g.get("covers") or [],
                                     "rating": int(g.get("rating") or 0), "status": g.get("status") or ""})

    @staticmethod
    def _alive(pid):
        from .osinfo import pid_alive
        return pid_alive(pid)

    def _taskkill_work(self, info, force):
        """The worker for _bg that asks Windows to end a game's processes (and their children);
        it answers with the toast to show."""
        title = info.get("title", "the game")

        def work():
            for pid in info.get("pids") or [info["pid"]]:
                try:
                    subprocess.run(["taskkill", "/PID", str(int(pid)), "/T", *(["/F"] if force else [])],
                                   capture_output=True, timeout=20, creationflags=subprocess.CREATE_NO_WINDOW)
                except subprocess.TimeoutExpired:
                    pass  # a stuck taskkill is not worth holding the others up
            return lambda: self.toast.emit(f"{'Closed' if force else 'Asked to close'} {title}")
        return work

    @Slot(str, bool)
    def quitGame(self, key, force):
        """Ask the game to close (SIGTERM to its process group), or end it now (SIGKILL)."""
        import signal
        if key in self._steam_playing and key not in self._playing:
            title = self._steam_playing[key].get("title", "the game")
            appid = key.split(":", 1)[1]

            def work():
                ok = steamrun.quit(appid, force)
                return lambda: (self.toast.emit(f"{'Closed' if force else 'Asked to close'} {title}" if ok
                                                else f"Could not close {title}: close it from the game or Steam"),
                                QTimer.singleShot(2000, self._check_steam_running))
            self._bg(work)
            return
        info = self._playing.get(key)
        if not info or not info.get("pid"):
            self.toast.emit("Cornerplay cannot reach this game: close it from the game itself")
            return
        if getattr(self, "_freezer", None):
            self._freezer.thaw(key)  # a stopped process would not see the request to close
        if os.name == "nt":  # no signals on Windows: taskkill asks politely (or /F forces), /T takes the children too
            self._bg(self._taskkill_work(info, force))  # off the UI thread: taskkill can take seconds
            return
        try:
            sig = signal.SIGKILL if force else signal.SIGTERM
            if info.get("pids"):  # Battle.net games: the game's own processes (session.py)
                for pid in info["pids"]:
                    try:
                        os.kill(int(pid), sig)
                    except ProcessLookupError:
                        pass
            else:
                os.killpg(int(info["pid"]), sig)
            self.toast.emit(f"{'Closed' if force else 'Asked to close'} {info.get('title', 'the game')}")
        except (OSError, ValueError) as e:
            self.toast.emit(f"Could not close it: {e}")

    def _check_sessions(self):
        changed = False
        for f in session.SESSIONS.glob("*.json"):
            if f.name.startswith("job-"):
                continue
            data = read_json(f) or {}
            key = data.get("key")
            if key and data.get("state") == "playing" and (not data.get("pid") or self._alive(data["pid"])):
                if (self._playing.get(key, {}).get("pid"), self._playing.get(key, {}).get("pids")) != (data.get("pid"), data.get("pids") or []):
                    self._playing[key] = {"title": data.get("title", ""), "since": data.get("since", 0),
                                          "pid": data.get("pid", 0), "pids": data.get("pids") or []}
                    changed = True
            elif key in self._playing:
                self._playing.pop(key)
                self._starting.pop(key, None)  # it closed: Play may start it again
                changed = True
            need = (data.get("needs") or "") if data.get("state") == "playing" else ""
            told = getattr(self, "_bnet_told", None)
            if told is None:
                told = self._bnet_told = {}
            if key and need != told.get(key, ""):
                told[key] = need
                if need:  # a store app was hidden and now wants you: its window is in front
                    who = data.get("needs_app") or "Battle.net"
                    what = f" ({need})" if need != who else ""
                    self.toast.emit(f"{who} needs you{what} before {data.get('title') or 'the game'} can start")
            stamp = (data.get("state"), data.get("since"))
            if self._sessions_seen.get(f.name) == stamp:
                continue
            self._sessions_seen[f.name] = stamp
            if data.get("state") == "uploading":
                self.toast.emit(f"Uploading saves for {data.get('title') or 'your game'}…")
            elif data.get("state") == "done":
                self._reload_playtime()
                self._after_session(data)
                done_game = self.model.find(data.get("key", ""))
                if done_game and (self._options_for(done_game).get("perf_log", settings.get("perf_log"))):
                    started, ended = data.get("started") or 0, data.get("since") or time.time()
                    proton_used = self._options_for(done_game).get("proton") or settings.get("proton") or ""
                    from . import abtest as _ab
                    testing = _ab.proton_now(done_game.key) is not None

                    def rec(gg=done_game, s0=started, s1=ended, pr=proton_used, testing=testing):
                        entry = perf.record(gg.key, gg.store, gg.id, s0, s1, os.path.basename(pr.rstrip("/")) or "UMU-Proton")
                        if not testing:
                            return None
                        from . import abtest
                        t = abtest.record(gg.key, entry)
                        return lambda: self._ab_next(gg, t)
                    self._bg(rec)
                if done_game and self._shares_saves(done_game):
                    self._bg(lambda gg=done_game: (savebackup.share(gg, _appid(gg)), None)[1])
                if done_game:
                    self._after_steps(done_game)
                if done_game and done_game.store != "steam" and settings.get("shader_warmup"):
                    from . import shaders  # it just built its shaders with this driver
                    if shaders.folder(done_game.store, done_game.id).is_dir():
                        self._bg(lambda gg=done_game: (shaders.mark_warm(gg.store, gg.id), None)[1])
                self._recap(data.get("key", ""), (data.get("since") or 0) - (data.get("started") or data.get("since") or 0))
                res = data.get("sync") or {}
                title = data.get("title", "")
                if res.get("status") == "ok":
                    self.toast.emit(f"{title}: {res.get('message')}")
                elif res.get("status") in ("error", "conflict"):
                    self.toast.emit(f"{title}: saves not uploaded ({res.get('message')})")
                try:
                    f.unlink()
                except OSError:
                    pass
        for key, info in list(self._playing.items()):  # ended without Cornerplay seeing "done"
            if info.get("pid") and not self._alive(info["pid"]):
                self._playing.pop(key)
                self._starting.pop(key, None)  # it closed: Play may start it again
                changed = True
        if changed:
            self.nowPlayingChanged.emit()
            self._update_freezer()
        if self._playing:  # a game's end is also caught when the file watch misses it
            if not hasattr(self, "_play_timer"):
                self._play_timer = QTimer(self, singleShot=True, interval=5000)
                self._play_timer.timeout.connect(self._check_sessions)
            self._play_timer.start()  # restarts: one pending check at most

    diskWarning = Signal(str, "QVariantMap")   # key, {"title", "need", "free", "after", "suggest": [...]}

    @Slot(str)
    def install(self, key):
        """Install, after checking the drive will not run nearly full (diskWarning asks first)."""
        g, store = self._guard(key)
        if g and game_options.get(key).get("put_away"):
            game_options.set(key, "put_away", None)  # coming back: off the Put away shelf
        if not g or key in self.procs or store.external_installs or g.extra.get("owned_only"):
            return self.installAnyway(key)
        target = str(settings.games_dir)

        def work():
            need = 0
            if g.store == "epic":
                try:
                    r = store_run([store.tool(), "info", g.id, "--json"], timeout=60)
                    info = json.loads(r.stdout or "{}")
                    need = int(((info.get("manifest") or {}).get("disk_size")) or 0)
                except (ValueError, StoreError, OSError):
                    need = 0
            probe = target if os.path.isdir(target) else str(Path.home())
            d = storage.drive(probe)
            if not d:
                return lambda: self.installAnyway(key)
            after = d["free"] - need
            if after >= 0.10 * d["total"] and after > 0:
                return lambda: self.installAnyway(key)
            suggest = self._space_suggestions(d["mount"])
            info = {"title": g.title, "need": storage.nice(need) if need else "", "free": storage.nice(d["free"]),
                    "after": storage.nice(max(0, after)), "drive": d["label"], "full": after <= 0,
                    "suggest": suggest}
            return lambda: self.diskWarning.emit(key, info)
        self._bg(work)

    def _space_suggestions(self, mount):
        """Big installed games on that drive not played for three months, biggest first."""
        now = time.time()
        rows = []
        for g in self.model.games:
            if not g.installed or not g.install_path or storage.mount_of(g.install_path) != mount:
                continue
            last = playtime.of(g, self.model.played)[1]
            if last and last > now - 90 * 86400:
                continue
            size = storage.size_of(g.install_path, g.extra.get("size", 0))
            if size > 2 * 1024 ** 3:
                rows.append((size, g.title))
        return [f"{t} ({storage.nice(b)})" for b, t in sorted(rows, reverse=True)[:4]]

    # --- the Install window (where, which language, DLCs, how big) --------------------
    installInfoReady = Signal(str, "QVariantMap")
    _install_opts = {}  # key -> what the Install window picked, until installAnyway uses it

    @Slot(str, result=bool)
    def installAsks(self, key):
        """Does Install open the Install window for this game first?"""
        g = self.model.find(key)
        if not g or g.installed or key in self.procs or key in self._paused or not settings.get("install_window"):
            return False
        store = self.stores.get(g.store)
        return (g.store in installinfo.STORES and (self.demo or (store is not None and not store.external_installs))
                and not g.extra.get("owned_only"))

    @Slot(str)
    def installInfo(self, key):
        g = self.model.find(key)
        if not g:
            return
        store = self.stores.get(g.store)
        base = str(store.base_dir()) if g.store == "gog" and store else str(settings.games_dir / g.store)
        linux = g.store == "gog" and bool(g.extra.get("linux"))
        platform = store.platform_for(g) if g.store == "gog" and store else "windows"
        from PySide6.QtCore import QLocale
        ui = settings.get("language") or QLocale.system().name()

        def work():
            if self.demo:  # --demo: a believable answer, nothing asked of the stores
                d = {"download": 7.4e9, "disk": 11.2e9, "dlcs": ["Soundtrack", "Artbook"] if g.store != "amazon" else [],
                     "languages": ["en-US", "de-DE", "fr-FR", "ro-RO"] if g.store == "gog" else [], "language": "en-US"}
                if g.store == "gog":
                    d["sizes"] = {"*": (5.1e9, 8.0e9), "en-US": (2.3e9, 3.2e9), "de-DE": (2.4e9, 3.3e9),
                                  "fr-FR": (2.4e9, 3.3e9), "ro-RO": (2.2e9, 3.1e9)}
            else:
                d = installinfo.info(g.store, store, g, platform, ui)
            out = {"download": float(d.get("download") or 0), "disk": float(d.get("disk") or 0),
                   "dlcs": d.get("dlcs") or [], "languages": d.get("languages") or [],
                   "language": d.get("language") or "",
                   "sizes": {k: [float(a), float(b)] for k, (a, b) in (d.get("sizes") or {}).items()},
                   "folder": base, "linux": linux, "platform": platform, "store": g.store, "ready": True}
            return lambda: self.installInfoReady.emit(key, out)
        self._bg(work)

    @Slot(str, result="QVariantMap")
    def folderSpace(self, folder):
        """Free space where a folder is (or would be): {"free", "total", "label", "ok"}."""
        probe = folder
        while probe and not os.path.isdir(probe):
            probe = os.path.dirname(probe)
        d = storage.drive(probe or str(Path.home())) or {}
        return {"free": float(d.get("free") or 0), "total": float(d.get("total") or 0),
                "label": d.get("label", ""), "ok": bool(d)}

    @Slot(float, result=str)
    def niceSize(self, n):
        return storage.nice(int(n)) if n > 0 else ""

    @Slot(str, "QVariantMap")
    def installWith(self, key, opts):
        """Install with what the Install window picked: folder, dlcs, language, platform, tonight."""
        g = self.model.find(key)
        if not g:
            return
        folder = os.path.expanduser(str(opts.get("folder") or "").strip())
        if folder.startswith("file:"):
            folder = QUrl(folder).toLocalFile()
        if g.store == "gog":
            if opts.get("platform") in ("linux", "windows"):
                game_options.set(key, "platform", opts["platform"])
            if opts.get("language"):
                game_options.set(key, "gog_lang", opts["language"])
            # A folder of its own: GOG games are found (and may be uninstalled) there from now on.
            store = self.stores.get("gog")
            if folder and store and os.path.realpath(folder) != os.path.realpath(store.base_dir()):
                dirs = [d for d in settings.get("library_dirs") or [] if isinstance(d, str)]
                if folder not in dirs:
                    settings.set("library_dirs", dirs + [folder])
        if not opts.get("ask_again", True):
            self.setSetting("install_window", False)
        self._install_opts[key] = {"base": folder or None, "dlcs": opts.get("dlcs"), "lang": opts.get("language") or None}
        if opts.get("tonight"):
            self.installTonight(key, True)
            return
        self.installAnyway(key)

    def _install_kwargs(self, g, store):
        """What installWith picked for this game, as the store's install() takes it."""
        o = self._install_opts.pop(g.key, None)
        if not o:
            return {}
        import inspect
        try:
            params = inspect.signature(store.install).parameters
        except (TypeError, ValueError):
            return {}
        return {k: v for k, v in o.items() if k in params and v is not None}

    @Slot(str)
    def installAnyway(self, key):
        if key in self._paused:
            return self.resumeDownload(key)  # Install on a paused game carries on with it
        g, store = self._guard(key)
        if not g or key in self.procs:
            return
        try:
            with runner.using(self._options_for(g)):
                cmd = store.install(g, **self._install_kwargs(g, store))
        except StoreError as e:
            self.toast.emit(str(e))
            return
        if store.external_installs or g.extra.get("owned_only"):
            self._detach(cmd.argv, cmd.env, cmd.cwd, key)
            if g.store == "xbox" and not g.installed and not self.onWindows:
                # Nexus cannot be told which game to show (Windows opens its Store page instead)
                QGuiApplication.clipboard().setText(g.title)
                self.toast.emit(f"Nexus Launcher is opening: search for {g.title} there (copied, paste it) and press Install")
            else:
                self.toast.emit(f"{store.name} is taking over the install of {g.title}")
        else:
            self._start_job(g, "install", cmd)

    @Slot(str)
    def update(self, key):
        g, store = self._guard(key)
        if not g or key in self.procs or not g.extra.get("update"):
            return
        try:
            with runner.using(self._options_for(g)):
                cmd = store.update(g)
        except StoreError as e:
            self.toast.emit(str(e))
            return
        if g.store in ("epic", "gog", "amazon"):  # btrfs: a free safety copy first (safety.py)
            from . import safety
            cmd = safety.wrap(key, g.install_path, cmd)
        self._start_job(g, "update", cmd)

    @Slot(str, result=float)
    def updateCopyTime(self, key):
        """When the safety copy from before the last update was made (0: none)."""
        g = self.model.find(key)
        if not g or self.demo:
            return 0.0
        from . import safety
        return float(safety.has_copy(key, g.install_path))

    @Slot(str)
    def undoUpdate(self, key):
        """Put the game back as it was before its last update (the btrfs safety copy)."""
        g, _store = self._guard(key)
        if not g or key in self.procs or any(p.get("key") == key for p in self._now_playing()):
            return
        from . import safety

        def work():
            err = safety.roll_back(key, g.install_path)
            return lambda: (self.toast.emit(f"Could not undo the update: {err}") if err
                            else self.toast.emit(f"{g.title} is back as it was before the update"), self._touch(key))
        self._bg(work)

    @Slot()
    def sharePrefixFiles(self):
        """Storage: identical Windows files in the Proton prefixes share their data (btrfs)."""
        if self.demo or self._now_playing():
            self.toast.emit("Close the game first: its prefix is in use")
            return
        from . import safety
        import threading
        self.toast.emit("Sharing identical files between your Proton prefixes…")

        def work():
            try:
                r = safety.share_prefix_files(str(settings.games_dir / "prefixes"))
            except Exception as e:  # its own thread: say so rather than go quiet
                r = {"files": 0, "saved": 0, "error": f"{type(e).__name__}: {e}"}

            def done():
                if r["error"]:
                    self.toast.emit(f"Not shared: {r['error']}")
                else:
                    self.toast.emit(f"Shared {r['files']} files between prefixes: about {storage.nice(r['saved'])} freed")
            return done
        threading.Thread(target=lambda: self._after.emit(work()), daemon=True, name="share-prefixes").start()

    @Slot(str)
    def uninstall(self, key):
        g, store = self._guard(key)
        if not g or key in self.procs:
            return
        try:
            cmd = store.uninstall(g)
        except (StoreError, OSError) as e:
            self.toast.emit(str(e))
            return
        if cmd is None:
            self.toast.emit(f"Removed {g.title}")
            self.refresh(g.store)
        elif store.external_installs:
            self._detach(cmd.argv, cmd.env, cmd.cwd, key)
        else:
            self._start_job(g, "uninstall", cmd)

    @Slot(str)
    def cancel(self, key):
        if self._external_job(key):
            return
        self._dlc_pending.pop(key, None)  # cancelling stops the DLC waiting on this copy too
        if key in (settings.get("night_queue") or []) and key not in self.procs:
            self.installTonight(key, False)
            return
        if any(q[0].key == key for q in self._queue) or key in self._paused:  # not running: just leave the line
            self._queue = [q for q in self._queue if q[0].key != key]
            self._paused.pop(key, None)
            self.model.jobs.pop(key, None)
            self._touch(key)
            return
        p = self.procs.get(key)
        if p:
            p.setProperty("cancelled", True)
            th = self._throttles.pop(key, None)
            if th:
                th.stop()  # a frozen process would not see the request to end
            p.terminate()
            QTimer.singleShot(4000, lambda: p.state() != QProcess.NotRunning and p.kill())

    DOWNLOADS = ("install", "update", "dlc", "verify", "move", "fix")
    PAUSABLE = ("install", "update")  # the store tools carry on from where they stopped
    _queue = []  # [(game, kind, cmd)] waiting for the running download to finish
    _paused = {}  # key -> (game, kind, progress)
    _throttles = {}  # key -> throttle.Throttle (Settings > Library: download speed limit)
    downloadsChanged = Signal()

    def _downloads(self):
        rows = []
        # (--demo has a job with no process behind it: list it too, so the demo shows downloads.)
        # Downloads the store apps run themselves (Steam, Battle.net) are listed too.
        for key in list(self.procs) + [k for k in self.model.jobs if k not in self.procs
                                       and (self.demo or (self.model.jobs.get(k) or {}).get("external"))]:
            job = self.model.jobs.get(key) or {}
            if job.get("kind") in self.DOWNLOADS:
                rows.append(self._download_row(key, job, "running"))
        for g, kind, _cmd in list(self._queue):
            rows.append(self._download_row(g.key, {"kind": kind, "progress": -1.0}, "queued", g))
        for key, (g, kind, progress) in list(self._paused.items()):
            rows.append(self._download_row(key, {"kind": kind, "progress": progress}, "paused", g))
        for key in settings.get("night_queue") or []:
            if key not in self.procs and not self.model.jobs.get(key) and self.model.find(key):
                rows.append(self._download_row(key, {"kind": "install", "progress": -1.0}, "tonight"))
        return rows

    def _download_row(self, key, job, state, g=None):
        g = g or self.model.find(key)
        eta = job.get("eta")
        if eta is not None and job.get("etaAt"):
            eta = max(0, eta - (time.monotonic() - job["etaAt"]))
        return {"key": key, "title": g.title if g else (job.get("title") or key), "kind": job.get("kind", ""), "state": state,
                "progress": float(job.get("progress", -1.0)), "speed": float(job.get("speed", 0.0)),
                "eta": int(eta) if eta is not None else -1, "cover": _cover(g) if g else "",
                "covers": _covers(g) if g else [], "pausable": job.get("kind") in self.PAUSABLE and not job.get("external"),
                "external": bool(job.get("external")),
                "store": g.store if g else ""}

    downloads = Property("QVariantList", _downloads, notify=downloadsChanged)

    @Slot(str)
    def pauseDownload(self, key):
        """Stop a download and keep its place; Resume carries on from where it stopped."""
        if self._external_job(key):
            return
        for i, (g, kind, _cmd) in enumerate(self._queue):
            if g.key == key and kind in self.PAUSABLE:
                self._queue.pop(i)
                self._paused[key] = (g, kind, -1.0)
                self.model.jobs[key] = {"kind": "paused", "progress": -1.0}
                self._touch(key)
                return
        p = self.procs.get(key)
        job = self.model.jobs.get(key) or {}
        if p and job.get("kind") in self.PAUSABLE:
            p.setProperty("paused", True)
            th = self._throttles.pop(key, None)
            if th:
                th.stop()
            p.terminate()
            QTimer.singleShot(8000, lambda: p.state() != QProcess.NotRunning and p.kill())

    @Slot(str)
    def resumeDownload(self, key):
        item = self._paused.pop(key, None)
        if not item:
            return
        g, kind, _progress = item
        self.model.jobs.pop(key, None)
        store = self.stores.get(g.store)
        try:
            with runner.using(self._options_for(g)):
                cmd = store.update(g) if kind == "update" else store.install(g)
        except StoreError as e:
            self._paused[key] = item
            self.model.jobs[key] = {"kind": "paused", "progress": item[2]}
            self.toast.emit(str(e))
            self._touch(key)
            return
        self._start_job(g, kind, cmd)
        self._touch(key)

    @Slot(str, int)
    def moveDownload(self, key, step):
        """Move a waiting download up (-1) or down (+1) the line; -99 puts it first."""
        i = next((n for n, q in enumerate(self._queue) if q[0].key == key), -1)
        if i < 0:
            return
        j = 0 if step <= -99 else max(0, min(len(self._queue) - 1, i + step))
        self._queue.insert(j, self._queue.pop(i))
        self.downloadsChanged.emit()

    def _start_job(self, g, kind, cmd):
        """Downloads go one at a time (all at once only made each slower); the rest wait in line."""
        if kind in self.DOWNLOADS and any(j.get("kind") in self.DOWNLOADS for k, j in self.model.jobs.items()
                                          if k in self.procs):
            if not any(q[0].key == g.key for q in self._queue):
                self._queue.append((g, kind, cmd))
                self.model.jobs[g.key] = {"kind": "queued", "progress": -1.0}
                self._touch(g.key)
                self.toast.emit(f"{g.title} is queued: it starts when the current download finishes")
            return
        self._run_job(g, kind, cmd)

    def _next_in_queue(self):
        if self._queue and not any(j.get("kind") in self.DOWNLOADS for k, j in self.model.jobs.items()
                                   if k in self.procs):
            g, kind, cmd = self._queue.pop(0)
            self.model.jobs.pop(g.key, None)
            self._run_job(g, kind, cmd)

    def _run_job(self, g, kind, cmd):
        key = g.key
        p = QProcess(self)
        p.setProcessChannelMode(QProcess.MergedChannels)
        p.setProcessEnvironment(self._env(cmd.env))
        self.procs[key] = p
        self.logs[key] = []
        self.model.jobs[key] = {"kind": kind, "progress": -1.0}
        p.readyReadStandardOutput.connect(lambda: self._job_output(key))
        p.finished.connect(lambda code, status: self._job_done(g, kind, code))
        p.errorOccurred.connect(lambda err: err == QProcess.FailedToStart and self._job_done(g, kind, -1))
        self._touch(key)
        if kind in ("install", "update", "dlc"):
            p.started.connect(lambda: self._throttle(key, p))
        from .compress import low_priority  # never a stutter in the game you play meanwhile
        argv = low_priority(cmd.argv) if kind in self.DOWNLOADS or kind == "uninstall" else list(cmd.argv)
        p.start(argv[0], argv[1:])

    def _throttle(self, key, p):
        from . import throttle
        if p.processId() > 0:
            self._throttles[key] = throttle.Throttle(
                p.processId(), self._download_limit, self)

    def _download_limit(self):
        """Bytes a second for downloads now: the limit, or none in the overnight hours when the
        limit is for the daytime only (Settings > Library)."""
        if settings.get("download_limit_day_only") and self._in_night():
            return 0.0
        return max(0.0, float(settings.get("download_limit") or 0)) * 1_000_000

    def _job_output(self, key):
        p = self.procs.get(key)
        if not p:
            return
        text = bytes(p.readAllStandardOutput()).decode("utf-8", "replace")
        lines = [l for l in re.split(r"[\r\n]+", text) if l.strip()]
        self.logs[key] = (self.logs[key] + lines)[-40:]
        job = self.model.jobs.get(key)
        if job is None:
            return
        now = time.monotonic()
        told_eta = False
        for line in lines:
            sp = SPEED.search(line)
            if sp and "/s" in line and "Disk" not in line:  # legendary also prints the disk's write speed
                job["speed"] = float(sp.group(1)) * _UNITS.get(sp.group(2).lower(), 1)
                th = self._throttles.get(key)
                if th:
                    th.reported(job["speed"])
            et = ETA.search(line)
            if et:
                h, mi, se = (int(x) for x in et.groups())
                job["eta"], job["etaAt"] = h * 3600 + mi * 60 + se, now
                told_eta = True
        for line in reversed(lines):
            m = PROGRESS.search(line)
            if m:
                pct = min(100.0, float(m.group(1)))
                job["progress"] = pct
                # No ETA from the tool: estimate it from the last minute or so of progress.
                if not told_eta and not job.get("etaFromTool"):
                    hist = [h for h in job.setdefault("hist", []) if now - h[0] < 90] + [(now, pct)]
                    job["hist"] = hist
                    t0, p0 = hist[0]
                    if now - t0 > 8 and pct > p0:
                        job["eta"], job["etaAt"] = (100 - pct) * (now - t0) / (pct - p0), now
                break
        if told_eta:
            job["etaFromTool"] = True
        self._touch(key)

    def _job_done(self, g, kind, code):
        key = g.key
        p = self.procs.pop(key, None)
        if p is None:
            return
        th = self._throttles.pop(key, None)
        if th:
            th.stop()
        last = (self.model.jobs.get(key) or {}).get("progress", -1.0)
        self.model.jobs.pop(key, None)
        lines = self.logs.pop(key, [])
        (LOG_DIR / (re.sub(r"[^A-Za-z0-9_.-]", "_", key) + f".{kind}.log")).write_text("\n".join(lines))
        if p.property("paused"):
            self._paused[key] = (g, kind, last)
            self.model.jobs[key] = {"kind": "paused", "progress": last}
            self.toast.emit(f"Paused: {g.title}")
        elif p.property("cancelled"):
            self._moves.pop(key, None)
            self.toast.emit(f"Cancelled: {g.title}")
        elif code == 0 and kind == "move":
            self.toast.emit(f"Moved {g.title}")
            self._after_move(g)
        elif code == 0:
            lan_dest = self._lan_copies.pop(key, "")
            if lan_dest and g.store == "gog":  # GOG games are found by folder: scan where it went
                importer.add_library_dir(os.path.dirname(lan_dest))
            if kind == "update":
                g.extra.pop("update", None)  # the refresh below confirms it
            done = (f"Installed DLC for {g.title}" if kind == "dlc" else
                    f"{ {'install': 'Installed', 'update': 'Updated', 'verify': 'Repaired the files of'}.get(kind, 'Removed')} {g.title}")
            left = _left_behind(lines) if kind == "uninstall" else ""
            self.toast.emit(f"Removed {g.title}; the game's own files stayed in {left} (Storage > Leftover game "
                            "folders keeps the saves and deletes the rest)" if left else done)
            if kind in ("install", "update", "dlc"):
                self._notify(done, "Ready to play" if kind != "dlc" else "")
            if kind in ("dlc", "update", "install"):
                self._forget_dlcs(key)
        else:
            detail = next((l for l in reversed(lines) if "error" in l.lower()), lines[-1] if lines else "")
            self.toast.emit(f"{kind.capitalize()} failed for {g.title}: {detail[-160:]}".rstrip(": "))
        p.deleteLater()
        if kind == "uninstall" and self._dlc_pending.pop(key, None):
            self.toast.emit(f"Not installing DLC for {g.title}: it was removed")
        if kind == "dlc" and code != 0 and self._dlc_pending.pop(key, None):
            self.toast.emit(f"Stopped installing DLC for {g.title}: the last one did not finish")
        if kind == "dlc":
            self._forget_dlcs(key)
        self._touch(key)
        self.refresh(g.store)
        QTimer.singleShot(0, self._next_in_queue)
        QTimer.singleShot(0, lambda: self._dlc_next(key))  # the next DLC, or one that waited for this job

    def _touch(self, key):
        self.model.touch(key)
        self.gameChanged.emit(key)
        self.downloadsChanged.emit()

    # --- "Because you played", price watch, space planner, pre-launch checks, pad batteries,
    # --- sleep timer --------------------------------------------------------------------------
    # --- room lights in the game's colour (lights.py) ------------------------------------------
    @Slot(str)
    def lightsFor(self, colour):
        """TV mode's focused game (or the game started) gives the lights its colour, after the
        focus rests a moment."""
        if not settings.get("lights") or self.demo or not colour:
            return
        self._lights_want = colour
        if not hasattr(self, "_lights_timer"):
            self._lights_timer = QTimer(self, singleShot=True, interval=700)
            self._lights_timer.timeout.connect(self._lights_go)
        self._lights_timer.start()

    def _lights_go(self):
        from . import lights
        colour = getattr(self, "_lights_want", "")
        if not colour or colour == getattr(self, "_lights_now", ""):
            return
        self._lights_now = colour

        def work():
            err = lights.apply(colour, settings.get)
            return (lambda: self._lights_error(err)) if err else None
        self._bg(work)

    def _lights_error(self, err):
        if not getattr(self, "_lights_told", False):  # once a session is enough
            self._lights_told = True
            self.toast.emit(_t("Lights did not answer: ") + err[:120])

    @Slot(str)
    def pairHue(self, bridge):
        from . import lights
        bridge = bridge.strip()

        def work():
            try:
                user = lights.hue_pair(bridge)
            except Exception as e:
                return lambda m=str(e): self.toast.emit(_t("No Hue bridge there: ") + m[:100])

            def done():
                if not user:
                    self.toast.emit(_t("Press the round button on the Hue bridge, then Pair again"))
                    return
                settings.set("hue_bridge", bridge)
                settings.set("hue_user", user)
                self.settingsChanged.emit()
                self.toast.emit(_t("Paired with the Hue bridge"))
            return done
        self._bg(work)

    # --- plugins (plugins.py) ---------------------------------------------------------------
    pluginsChanged = Signal()

    def _plugin_game(self, group):
        m = self.model
        g = m.rep(group)
        return {"key": g.key, "title": g.title, "store": g.store, "installed": any(x.installed for x in group),
                "playtime": m.group_value(group, "playtime"), "lastPlayed": m.group_value(group, "lastPlayed"),
                "genres": list((details.cached(g.key) or {}).get("genres") or [])}

    def _plugins_load(self):
        from . import plugins
        if self.demo:
            return
        _PLUGINS["host"] = plugins.load(lambda text: self._after.emit(lambda: self.toast.emit(text)))
        _PLUGINS["game"] = self._plugin_game
        self._plugins_playing_now = {p["key"] for p in self._now_playing()}
        self.pluginsChanged.emit()
        self.collectionsChanged.emit()  # rows may have come or gone

    def _plugins_playing(self):
        from . import plugins
        host = _PLUGINS["host"]
        if not host:
            return
        now = {p["key"] for p in self._now_playing()}
        before = getattr(self, "_plugins_playing_now", set())
        for key, kind in [(k, "start") for k in now - before] + [(k, "stop") for k in before - now]:
            grp = self.model.group_of(key)
            if grp:
                plugins.call(host, kind, self._plugin_game(grp))
        self._plugins_playing_now = now

    def _plugin_list(self):
        from . import plugins
        errors = _PLUGINS["host"].get("errors") or {}
        return [dict(p, error=errors.get(p["name"], "")) for p in plugins.available()]

    pluginList = Property("QVariantList", _plugin_list, notify=pluginsChanged)
    pluginActions = Property("QVariantList", lambda s: [{"id": a["id"], "label": a["label"]} for a in _PLUGINS["host"].get("actions") or []],
                             notify=pluginsChanged)

    @Slot(str, bool)
    def setPluginOn(self, name, on):
        from . import plugins
        plugins.set_on(name, on)
        self._plugins_load()

    @Slot(str)
    def runPluginAction(self, aid):
        for a in _PLUGINS["host"].get("actions") or []:
            if a["id"] == aid:
                try:
                    a["fn"]()
                except Exception as e:
                    self.toast.emit(f"{a['plugin']}: {e}")

    @Slot()
    def openPluginsFolder(self):
        from . import plugins
        QDesktopServices.openUrl(QUrl.fromLocalFile(plugins.make_example()))
        self.pluginsChanged.emit()

    def _extras_start(self):
        self.nowPlayingChanged.connect(self._plugins_playing)
        QTimer.singleShot(1000, self._plugins_load)
        QTimer.singleShot(1500, self._remote_apply)
        QTimer.singleShot(2500, self._lan_apply)
        QTimer.singleShot(8000, self._lan_refresh)
        _FAMILY["only"] = family.rules(personal.current())["only"]
        self._pad_low = set()      # controllers already warned about (until they charge again)
        self._sleep_at = 0.0       # sleep timer: when the PC sleeps (0: off)
        self._sleep_warned = False
        t = QTimer(self)
        t.setInterval(30000)
        t.timeout.connect(self._extras_tick)
        t.start()
        self._extras_timer = t

    def _extras_tick(self):
        self._check_pad_batteries()
        self._check_sleep_timer()
        self._check_family()

    def _because(self):
        """The game the "Because you played" row is about: the most played of the last three
        played, with its genres; None without one (or without genres yet)."""
        m = self.model
        gen = (m.generation, len(self._playing))
        cached = getattr(self, "_because_cache", None)
        if cached and cached[0] == gen:
            return cached[1]
        played = [g for g in m.groups if not m.is_hidden(g) and m.group_value(g, "lastPlayed") > 0]
        played.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
        best = None
        for grp in sorted(played[:3], key=lambda g: -m.group_value(g, "playtime")):
            genres = {x for g in grp for x in ((details.cached(g.key) or {}).get("genres") or [])}
            genres.discard("Free to Play")
            genres.discard("Early Access")
            if genres:
                best = {"key": m.rep(grp).key, "title": m.rep(grp).title, "genres": genres,
                        "group": {g.key for g in grp}}
                break
        self._because_cache = (gen, best)
        _BECAUSE["test"] = (lambda group, b=best: self._because_has(group, b)) if best else (lambda group: False)
        return best

    def _because_has(self, group, b):
        """Owned, barely played (under an hour), not the game itself, and sharing two genres
        with it (one when the game has only one)."""
        if not b or any(g.key in b["group"] for g in group):
            return False
        if self.model.group_value(group, "playtime") >= 60:
            return False
        genres = {x for g in group for x in ((details.cached(g.key) or {}).get("genres") or [])}
        return len(genres & b["genres"]) >= min(2, len(b["genres"]))

    # Price watch: per wishlist game, the discount to wait for (1: any sale; 25, 50, 75 % off).
    def _wishlist_all(self):
        owned = {covers.norm(g.title) for g in self.model.games}
        watch = settings.get("price_watch") or {}
        out = []
        for w in self._wishlist:
            if covers.norm(w["title"]) in owned or w.get("soon"):
                continue
            cut = max(int(w.get("discount") or 0), int((w.get("best") or {}).get("cut") or 0))
            out.append(dict(w, watch=int(watch.get(f"{w['store']}:{w['id']}") or 0), cut=cut))
        out.sort(key=lambda w: (-w["watch"], w["title"].lower()))
        return out

    wishlistAll = Property("QVariantList", _wishlist_all, notify=wishlistChanged)

    @Slot(str, str, int)
    def setPriceWatch(self, store, gid, pct):
        watch = dict(settings.get("price_watch") or {})
        if pct in (1, 25, 50, 75, 90):
            watch[f"{store}:{gid}"] = pct
        else:
            watch.pop(f"{store}:{gid}", None)
        settings.set("price_watch", watch)
        self.wishlistChanged.emit()
        self._check_price_watch()

    def _check_price_watch(self):
        """A watched wishlist game reached its discount: say so once per discount."""
        watch = settings.get("price_watch") or {}
        if not watch:
            return
        seen = set(settings.get("price_watch_told") or [])
        hits = []
        for w in self._wishlist_all():
            want = w["watch"]
            if want and w["cut"] and w["cut"] >= want and f"{w['store']}:{w['id']}:{w['cut']}" not in seen:
                hits.append(w)
        if not hits:
            return
        settings.set("price_watch_told", sorted(seen | {f"{w['store']}:{w['id']}:{w['cut']}" for w in hits})[-500:])
        for w in hits[:3]:
            price = (w.get("best") or {}).get("price") if (w.get("best") or {}).get("cut", 0) >= int(w.get("discount") or 0) else w.get("price")
            msg = _t("%1 is %2% off (%3): the price you were waiting for").replace("%1", w["title"]) \
                .replace("%2", str(w["cut"])).replace("%3", price or "")
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", _t("Price watch"), msg])

    @Slot(str, float, result="QVariantList")
    def spaceToFree(self, folder, need):
        """Room for an install that does not fit: installed games on the same drive, not played
        for two months (then the least played), biggest first, until enough is freed."""
        probe = folder
        while probe and not os.path.isdir(probe):
            probe = os.path.dirname(probe)
        d = storage.drive(probe or str(Path.home())) or {}
        if not d:
            return []
        short = need - float(d.get("free") or 0) + 2e9  # and 2 GB to spare
        if short <= 0:
            return []
        now, m = time.time(), self.model
        cands = []
        for g in m.games:
            if not g.installed or not g.install_path or g.key in self.procs or g.key in self._playing:
                continue
            size = float(g.extra.get("size", 0) or 0)
            if size < 1e9 or storage.mount_of(g.install_path) != d.get("mount"):
                continue
            last = m.group_value(m.group_of(g.key) or [g], "lastPlayed")
            idle = now - last if last else 1e10
            cands.append((idle < 60 * 86400, -size, g, last))
        cands.sort(key=lambda c: (c[0], c[1]))
        out, freed = [], 0.0
        for _recent, neg, g, last in cands:
            out.append({"key": g.key, "title": g.title, "size": -neg, "sizeText": storage.nice(-neg),
                        "last": _short_date(last) if last else _t("never played")})
            freed += -neg
            if freed >= short:
                break
        return out

    def _prelaunch(self, g):
        """Before a game: what is worth knowing (Settings > Games: pre-launch checks). Never stops it."""
        if self.demo or not settings.get("prelaunch_checks"):
            return
        notes = []
        b = _battery()
        if b and not b.get("charging") and b.get("level", 100) < 30:
            notes.append(_t("Battery at %1%: plug in for a long session").replace("%1", str(b["level"])))
        if any((self.model.jobs.get(k) or {}).get("kind") in self.DOWNLOADS for k in self.procs):
            notes.append(_t("Downloads pause while you play") if settings.get("focus_downloads")
                         else _t("A download is running: the game may stutter"))
        pads = getattr(self, "gamepad", None)
        if pads is not None and not getattr(pads, "_pads", None) and (details.cached(g.key) or {}).get("controller") == "full" \
                and getattr(self, "_tv_active", False):
            notes.append(_t("No controller connected: this game is made for one"))
        try:
            home = shutil.disk_usage(str(Path.home()))
            if home.free < 2e9:
                notes.append(_t("Your home drive is almost full: the game may not save"))
        except OSError:
            pass
        for p in self._pad_list():
            if not p.get("wired") and 0 <= p.get("battery", -1) <= 20:
                notes.append(_t("%1 battery is low").replace("%1", p.get("name") or _t("Controller")))
        if notes:
            self.toast.emit("  ·  ".join(notes))

    @Slot(bool)
    def setTvActive(self, on):
        """TV mode is on screen (Main.qml): a missing controller matters there."""
        self._tv_active = bool(on)

    def _pad_list(self):
        pads = getattr(self, "gamepad", None)
        try:
            return pads._pads_info() if pads is not None else []
        except Exception:
            return []

    def _check_pad_batteries(self):
        """A wireless controller at 20 % or less: say so once (a toast, and a notification over a game)."""
        if not settings.get("pad_battery_alerts"):
            return
        for p in self._pad_list():
            pid, level = p.get("id"), p.get("battery", -1)
            if p.get("wired") or level < 0:
                continue
            if level > 20:
                self._pad_low.discard(pid)
                continue
            if pid in self._pad_low:
                continue
            self._pad_low.add(pid)
            msg = _t("%1 battery is low (%2%)").replace("%1", p.get("name") or _t("Controller")).replace("%2", str(level))
            self.toast.emit(msg)
            if self._playing and _can_notify():  # over a full-screen game the toast is not seen
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Controller battery"), msg])

    # Sleep timer (TV mode's quick access): at the end, games close and the PC sleeps.
    sleepTimerChanged = Signal()

    @Slot(int)
    def setSleepTimer(self, minutes):
        self._sleep_at = time.time() + minutes * 60 if minutes > 0 else 0.0
        self._sleep_warned = False
        self.sleepTimerChanged.emit()
        if minutes > 0:
            self.toast.emit(_t("The PC sleeps in %1 min").replace("%1", str(minutes)))
            self._extras_timer.setInterval(15000)
        else:
            self._extras_timer.setInterval(30000)

    sleepTimerLeft = Property(int, lambda s: max(0, round((s._sleep_at - time.time()) / 60)) if s._sleep_at else 0,
                              notify=sleepTimerChanged)

    def _check_sleep_timer(self):
        if not self._sleep_at:
            return
        left = self._sleep_at - time.time()
        self.sleepTimerChanged.emit()
        if left <= 0:
            self._sleep_at = 0.0
            self.sleepTimerChanged.emit()
            self._extras_timer.setInterval(30000)
            for p in list(self._now_playing()):
                self.quitGame(p["key"], False)
            # Give the games a moment to save and close, then sleep.
            QTimer.singleShot(20000, lambda: self.power("suspend"))
            self.toast.emit(_t("Sleep timer: closing games, then the PC sleeps"))
        elif left <= 75 and not self._sleep_warned:
            self._sleep_warned = True
            msg = _t("Sleep timer: the PC sleeps in a minute. Save your game.")
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Sleep timer"), msg])

    # --- phone remote and game night (remote.py) ---------------------------------------------
    remoteChanged = Signal()
    gameNightChanged = Signal()
    # --- copy games from your other PCs (lancopy.py) ---------------------------------------
    lanChanged = Signal()
    _lan = None
    _lan_have = {}      # game key -> [{"peer", "size"}] from the linked PCs
    _lan_found = []     # PCs that answered the last search
    _lan_copies = {}    # game key -> folder, for copies under way

    def _lan_games(self):
        return [{"key": g.key, "store": g.store, "id": g.id, "title": g.title, "path": g.install_path,
                 "size": int(g.extra.get("size", 0) or 0)}
                for g in list(self.model.games)
                if g.installed and g.install_path and g.store in ("epic", "gog", "amazon") and os.path.isdir(g.install_path)]

    def _lan_apply(self):
        from . import lancopy
        want = bool(settings.get("lan_share")) and not self.demo
        if want and not self._lan:
            if not settings.get("lan_code"):
                settings.set("lan_code", lancopy.new_code())
            srv = lancopy.Server(socket.gethostname(), settings.get("lan_code"), self._lan_games)
            try:
                srv.start()
                self._lan = srv
            except OSError as e:
                self.toast.emit(_t("Could not share games with your other PCs:") + " " + (e.strerror or str(e)))
        elif not want and self._lan:
            self._lan.stop()
            self._lan = None
        self.lanChanged.emit()

    def _lan_refresh(self):
        """What the linked PCs have, for "Copy from <PC>" on games not installed here."""
        peers = dict(settings.get("lan_peers") or {})
        if not peers or self.demo:
            return
        from . import lancopy

        def work():
            have = {}
            for name, p in peers.items():
                try:
                    for g in lancopy.games_on(p):
                        have.setdefault(g.get("key"), []).append({"peer": name, "size": g.get("size") or 0,
                                                                  "folder": g.get("folder") or ""})
                except PermissionError:
                    pass
            def done():
                self._lan_have = self.model.lan_have = have
                self.model.touch()
                self.lanChanged.emit()
            return done
        self._bg(work)

    def _lan_info(self):
        return {"sharing": bool(self._lan), "code": settings.get("lan_code") if self._lan else "",
                "name": socket.gethostname(), "found": list(self._lan_found),
                "peers": sorted((settings.get("lan_peers") or {}).keys())}
    lanInfo = Property("QVariantMap", _lan_info, notify=lanChanged)

    @Slot()
    def lanFind(self):
        from . import lancopy

        def work():
            mine = socket.gethostname()
            found = [p for p in lancopy.discover() if p["name"] != mine]

            def done():
                self._lan_found = found
                self.lanChanged.emit()
                if not found:
                    self.toast.emit("No PCs found: turn on sharing in Cornerplay on the other PC, on the same network")
            return done
        self._bg(work)

    @Slot(str, str, int, str)
    def lanLink(self, name, host, port, code):
        from . import lancopy
        peer = {"host": host, "port": int(port or lancopy.PORT), "code": lancopy.tidy_code(code)}

        def work():
            try:
                games = lancopy.games_on(peer)
            except PermissionError:
                return lambda: self.toast.emit(f"Wrong code for {name}: it is under Settings > People & sync on that PC")
            def done():
                peers = dict(settings.get("lan_peers") or {})
                peers[name] = peer
                settings.set("lan_peers", peers)
                self.lanChanged.emit()
                self.toast.emit(f"Linked {name}: {len(games)} games to copy from")
                self._lan_refresh()
            return done
        self._bg(work)

    @Slot(str)
    def lanUnlink(self, name):
        peers = dict(settings.get("lan_peers") or {})
        peers.pop(name, None)
        settings.set("lan_peers", peers)
        self._lan_have = self.model.lan_have = {k: [x for x in v if x["peer"] != name] for k, v in self._lan_have.items()}
        self.model.touch()
        self.lanChanged.emit()

    @Slot(str, str)
    def copyFromPc(self, key, peer_name):
        from . import lancopy
        g, store = self._guard(key)
        p = (settings.get("lan_peers") or {}).get(peer_name)
        src = next((x for x in self._lan_have.get(key, []) if x["peer"] == peer_name), None)
        if not g or not p or not src or key in self.procs or self.demo:
            return
        dest = os.path.join(str(settings.games_dir), src["folder"] or re.sub(r"[^A-Za-z0-9_.-]", "_", g.title))
        try:
            free = shutil.disk_usage(os.path.dirname(dest) if os.path.isdir(os.path.dirname(dest)) else str(Path.home())).free
        except OSError:
            free = 0
        if src["size"] and free and free < src["size"] * 1.02:
            self.toast.emit(f"Not enough space for {g.title}: it needs {storage.nice(src['size'])}")
            return
        imp = []
        try:
            if g.store == "epic":
                imp = [store.tool(), "import", g.id, dest, "--disable-check"]
            elif g.store == "amazon":
                imp = [store.tool(), "import", g.id, "--path", dest]
        except StoreError as e:
            self.toast.emit(str(e))
            return
        pkg_root = str(Path(__file__).resolve().parent.parent)
        env = {"PYTHONPATH": pkg_root, "CORNERPLAY_LAN_CODE": p.get("code", "")}
        from .stores.base import Command
        cmd = Command([*python_argv("cornerplay.lancopy"), "fetch", p["host"], str(p.get("port") or lancopy.PORT),
                       key, dest, *imp], env)
        self._lan_copies[key] = dest
        self.toast.emit(f"Copying {g.title} from {peer_name}")
        self._start_job(g, "install", cmd)

    _remote = None
    _remote_error = ""
    _gamenight = {"open": False, "keys": [], "votes": {}}

    PAD_KEYS = {"up": Qt.Key_Up, "down": Qt.Key_Down, "left": Qt.Key_Left, "right": Qt.Key_Right,
                "a": Qt.Key_Return, "b": Qt.Key_Escape, "x": Qt.Key_F2, "y": Qt.Key_F3, "view": Qt.Key_F4,
                "guide": Qt.Key_F10, "qa": Qt.Key_F9, "lb": Qt.Key_PageUp, "rb": Qt.Key_PageDown}

    def _remote_apply(self):
        """Start or stop the phone remote's server to match the setting."""
        from . import remote
        want = bool(settings.get("phone_remote")) and not self.demo
        if want and not self._remote:
            srv = remote.Server({
                "key": lambda k: self._after.emit(lambda: self._inject_key(k)),
                "text": lambda t: self._after.emit(lambda: self._inject_text(t)),
                "state": self._remote_state,
                "night": self._gamenight_for,
                "vote": lambda phone, key: self._vote(phone, key),
                "routes": self._web_routes(),
            })
            self._remote_error = srv.start()
            self._remote = None if self._remote_error else srv
        elif not want and self._remote:
            self._remote.stop()
            self._remote = None
            self._remote_error = ""
        self.remoteChanged.emit()

    def _remote_info(self):
        from . import remote
        if not self._remote:
            return {"on": False, "error": self._remote_error}
        url = self._remote.url
        link = f"{url}?c={self._remote.code}"
        svg = remote.qr_svg(link)
        return {"on": True, "url": url, "code": self._remote.code, "link": link, "error": "",
                "qr": ("data:image/svg+xml;utf8," + QUrl.toPercentEncoding(svg).data().decode()) if svg else ""}

    remoteInfo = Property("QVariantMap", _remote_info, notify=remoteChanged)

    def _inject_key(self, name):
        if name in ("lt", "rt"):
            self._post_key(Qt.Key_Left if name == "lt" else Qt.Key_Right, Qt.ShiftModifier)
        elif name in self.PAD_KEYS:
            self._post_key(self.PAD_KEYS[name])

    def _inject_text(self, text):
        for ch in text:
            if ch == "\b":
                self._post_key(Qt.Key_Backspace)
            elif ch.isprintable():
                key = Qt.Key_Space if ch == " " else (ord(ch.upper()) if ch.isascii() and ch.isalnum() else 0)
                self._post_key(key, Qt.NoModifier, ch.lower())

    def _post_key(self, key, mods=Qt.NoModifier, text=""):
        from PySide6.QtGui import QKeyEvent
        from PySide6.QtCore import QEvent
        win = QGuiApplication.focusWindow() or next(iter(QGuiApplication.topLevelWindows()), None)
        if win is None:
            return
        for kind in (QEvent.KeyPress, QEvent.KeyRelease):
            QGuiApplication.postEvent(win, QKeyEvent(kind, key, mods, text))
        pads = getattr(self, "gamepad", None)
        if pads is not None and hasattr(pads, "activity"):
            pads.activity.emit()  # counts as someone using the TV (screensaver)

    # The web library (webui.py): its handlers run on the server's thread, so each one asks the
    # UI thread for the answer and waits for it (a second at most).
    def _on_ui(self, fn, default):
        import threading
        box, done = {}, threading.Event()

        def run():
            try:
                box["v"] = fn()
            finally:
                done.set()
        self._after.emit(run)
        return box.get("v", default) if done.wait(2) else default

    def _web_routes(self):
        from . import webui
        return webui.routes(lambda: self._on_ui(self._web_snapshot, {"games": [], "downloads": []}),
                            lambda what, key: self._on_ui(lambda: self._web_act(what, key), "busy"))

    def _web_snapshot(self):
        m, night = self.model, set(settings.get("night_queue") or [])
        games = []
        for grp in m.groups:
            if m.is_hidden(grp):
                continue
            g = m.rep(grp)
            job = m.jobs.get(g.key) or {}
            store = self.stores.get(g.store)
            games.append({"key": g.key, "title": g.title, "store": store.name if store else g.store,
                          "cover": (_covers(g) or [""])[0], "installed": any(x.installed for x in grp),
                          "update": bool(g.extra.get("update")), "job": job.get("kind", ""),
                          "progress": float(job.get("progress", 0) or 0), "tonight": g.key in night,
                          "canInstall": store is not None and not g.installed and not store.external_installs})
        games.sort(key=lambda x: x["title"].lower())
        return {"games": games, "downloads": self.jobList()}

    def _web_act(self, what, key):
        g = self.model.find(key)
        if not g:
            return _t("No such game")
        if what == "install":
            self.install(key)
        elif what == "update":
            self.update(key)
        elif what == "tonight":
            self.installTonight(key, key not in (settings.get("night_queue") or []))
        elif what == "cancel":
            self.cancel(key)
        return ""

    def _remote_state(self):
        playing = self._now_playing()
        return {"playing": playing[0]["title"] if playing else "", "focus": ""}

    @Slot()
    def startGameNight(self):
        """Up to six games to vote on: ones to play together on this screen first (installed,
        most played first), then installed multiplayer games, then the ones played last."""
        m = self.model
        groups = [g for g in m.groups if not m.is_hidden(g)]
        inst = [g for g in groups if any(x.installed for x in g)]

        def by_play(gs):
            return sorted(gs, key=lambda g: -m.group_value(g, "lastPlayed"))
        picks = []
        for pool in (by_play([g for g in inst if any(couch.local(_appid(x)) for x in g)]),
                     by_play([g for g in inst if any(couch.online(_appid(x)) for x in g)]),
                     by_play(inst)):
            for g in pool:
                k = m.rep(g).key
                if k not in picks:
                    picks.append(k)
                if len(picks) >= 6:
                    break
            if len(picks) >= 6:
                break
        self._gamenight = {"open": True, "keys": picks, "votes": {}}
        self.gameNightChanged.emit()

    @Slot()
    def closeGameNight(self):
        self._gamenight = {"open": False, "keys": [], "votes": {}}
        self.gameNightChanged.emit()

    def _gamenight_for(self, phone=""):
        n = self._gamenight
        tally = {}
        for v in n["votes"].values():
            tally[v] = tally.get(v, 0) + 1
        games = []
        for k in n["keys"]:
            g = self.model.find(k)
            if not g:
                continue
            games.append({"key": k, "title": g.title, "cover": (_covers(g) or [""])[0], "votes": tally.get(k, 0)})
        return {"open": n["open"], "games": games, "mine": n["votes"].get(phone, "")}

    gameNightInfo = Property("QVariantMap", lambda s: s._gamenight_for(), notify=gameNightChanged)

    def _vote(self, phone, key):
        if not self._gamenight["open"] or key not in self._gamenight["keys"]:
            return False
        self._gamenight["votes"][phone] = key
        self._after.emit(self.gameNightChanged.emit)
        return True

    @Slot(str)
    def voteOnTv(self, key):
        """A vote from the TV's own controller: each press is one more person in the room."""
        n = len([p for p in self._gamenight["votes"] if p.startswith("tv:")])
        self._vote(f"tv:{n}", key)

    def _notify(self, title, body=""):
        """A desktop notification, only while Cornerplay is not in front (a game, another app)."""
        if QGuiApplication.applicationState() == Qt.ApplicationActive:
            return
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", title, body])

    # --- settings and helpers --------------------------------------------
    settingsMap = Property("QVariantMap", lambda s: s._per_settings.setdefault("map", {k: settings.get(k) for k in DEFAULTS})
                           if "map" not in s._per_settings else s._per_settings["map"], notify=settingsChanged)

    @Slot(str, str)
    def setShelfBackground(self, shelf, path):
        """A collection's own background picture ("" clears it)."""
        path = QUrl(path).toLocalFile() if path.startswith("file:") else path
        bgs = dict(settings.get("shelf_backgrounds") or {})
        if path and os.path.isfile(path):
            bgs[shelf] = path
        else:
            bgs.pop(shelf, None)
        settings.set("shelf_backgrounds", bgs)
        self.settingsChanged.emit()

    @Slot(str)
    def setBackgroundPicture(self, path):
        path = QUrl(path).toLocalFile() if path.startswith("file:") else path
        if path and os.path.isfile(path):
            settings.set("bg_picture", path)
            settings.set("bg_mode", "picture")
            self.settingsChanged.emit()

    themePacks = Property("QVariantList", lambda s: [
        {"name": n, "settings": p, "colours": s._pack_colours(p.get("theme_mode")),
         "font": s.TITLE_FONTS.get(p.get("title_font") or "", "Nunito"),
         "ink": "#1b1b1f" if themes.luminance(themes.PRESETS[p["theme_mode"]][0]) > 0.5 else "#f4efe8"}
        for n, p in themes.PACKS.items()], constant=True)

    @staticmethod
    def _pack_colours(mode):
        """A pack tile's [background, accent], as a list (QML reads a tuple as undefined); a preset that
        takes the wallpaper's accent previews that accent."""
        bg, accent = themes.PRESETS.get(mode, ("", ""))
        if mode in themes.WALL_ACCENT:
            accent = themes.wallpaper_accent()[0] or accent
        return [bg, accent]

    @Slot(str)
    def applyPack(self, name):
        """A theme pack (theme.PACKS): its colours, font, corners, spacing and touches at once."""
        pack = themes.PACKS.get(name)
        if not pack:
            return
        if not settings.get("pack_undo"):
            # remember how it looked before the first pick, so Undo pack can go all the way back
            snapshot = {k: settings.get(k) for k in [*pack, "theme_pack", "theme_dark", "theme_light"]}
            for p in themes.PACKS.values():
                snapshot.update({k: settings.get(k) for k in p})
            settings.set("pack_undo", snapshot)
        changes = dict(pack)
        changes.update(self._auto_pair(pack.get("theme_mode")))
        for key, value in changes.items():
            self.setSetting(key, value)
        self.setSetting("theme_pack", name)
        self.settingsChanged.emit()

    @staticmethod
    def _auto_pair(mode):
        """With light and dark following the desktop or the clock, theme_mode is not what shows: a
        picked preset becomes the dark (or light) choice too, or the pick would look like nothing."""
        if settings.get("theme_auto") not in ("system", "sunset") or mode not in themes.PRESETS:
            return {}
        out = {"theme_light" if themes.luminance(themes.PRESETS[mode][0]) > 0.5 else "theme_dark": mode}
        if mode in themes.LIGHT_TWIN:  # its own daytime version, not some other light theme
            out["theme_light"] = themes.LIGHT_TWIN[mode]
        return out

    @Slot(str)
    def pickTheme(self, mode):
        """A look's theme (Settings > Appearance > Desktop skin): shown at once, whatever light and dark do."""
        for key, value in {"theme_mode": mode, **self._auto_pair(mode)}.items():
            self.setSetting(key, value)

    @Slot()
    def undoPack(self):
        """Put back everything the theme pack picks changed (the snapshot applyPack took)."""
        snapshot = settings.get("pack_undo") or {}
        for key, value in snapshot.items():
            self.setSetting(key, value)  # through setSetting: a theme key reloads the colours at once
        settings.set("pack_undo", {})
        self.settingsChanged.emit()

    # A look file (Settings > Appearance > Theme pack > Save look / Load look): what makes up the look,
    # and nothing tied to this PC (a background picture's path, the interface size).
    LOOK_PREFIXES = ("look_", "theme_", "card_")
    LOOK_KEYS = ("title_font", "density", "home_layout", "desk_skin", "tv_skin", "seasonal", "bg_mode",
                 "sidebar_order", "sidebar_hidden", "slate_game_accent")

    @classmethod
    def _look_keys(cls):
        return sorted(k for k in DEFAULTS if k.startswith(cls.LOOK_PREFIXES) or k in cls.LOOK_KEYS)

    @Slot(str)
    def exportLook(self, file):
        file = QUrl(file).toLocalFile() if file.startswith("file:") else file
        look = {k: settings.get(k) for k in self._look_keys()}
        if look.get("bg_mode") == "picture":
            look["bg_mode"] = ""  # the picture is a file on this PC
        try:
            with open(file, "w", encoding="utf-8") as f:
                json.dump({"cornerplay_look": 1, "settings": look}, f, indent=2, sort_keys=True)
        except OSError as e:
            self.toast.emit(_t("Could not save the look: %1").replace("%1", str(e)))
            return
        self.toast.emit(_t("Look saved to %1").replace("%1", os.path.basename(file)))

    @Slot(str)
    def importLook(self, file):
        file = QUrl(file).toLocalFile() if file.startswith("file:") else file
        try:
            with open(file, encoding="utf-8") as f:
                data = json.load(f)
            look = data["settings"] if data.get("cornerplay_look") == 1 else None
            if not isinstance(look, dict):
                raise ValueError("not a Cornerplay look file")
        except (OSError, ValueError, KeyError, AttributeError, TypeError) as e:
            self.toast.emit(_t("Could not load the look: %1").replace("%1", str(e)))
            return
        keys = set(self._look_keys())
        look = {k: v for k, v in look.items() if k in keys and isinstance(v, type(DEFAULTS[k]))}
        snapshot = dict(settings.get("pack_undo") or {})  # Undo goes back to before the load
        for k in look:
            snapshot.setdefault(k, settings.get(k))
        settings.set("pack_undo", snapshot)
        for k, v in look.items():
            self.setSetting(k, v)
        self.settingsChanged.emit()
        self.toast.emit(_t("Look loaded"))

    @Slot(str, "QVariant")
    def setSetting(self, key, value):
        if key not in DEFAULTS:
            return
        kind = type(DEFAULTS[key])
        if isinstance(value, QJSValue):  # a JS array or object from QML: list() of it fails, and the pick was lost
            value = value.toVariant()
        try:
            value = kind(round(value)) if kind is int else kind(value)
        except (TypeError, ValueError):
            return
        if settings.get(key) != value:
            settings.set(key, value)
            self.settingsChanged.emit()
            if key.startswith("theme_"):
                self._scheme_dark = None
                self._load_theme()
            if key in ("evening_warmth", "a11y_contrast", "a11y_colours", "seasonal"):
                self._load_theme()
            if key == "wallpaper_backdrop":
                self._find_wallpaper()
            if key == "steam_games" and value:
                self._auto_steam()
            if key == "merge_duplicates":
                self.model.set_games(self.model.games)
                self.storesChanged.emit()
            if key == "phone_remote":
                self._remote_apply()
            if key == "lan_share":
                self._lan_apply()
            if key == "wishlist_sales":
                if value:
                    self._load_wishlist(True)
                self.wishlistChanged.emit()

    SAFE_SCHEMES = ("https", "http", "steam")

    @Slot(str)
    def openUrl(self, url):
        """Open a link in the browser (or the Steam client). Links come from store data and web
        pages, so only web and steam:// links are opened: never file://, never other apps' schemes."""
        u = QUrl(url)
        if u.isValid() and u.scheme().lower() in self.SAFE_SCHEMES:
            QDesktopServices.openUrl(u)

    @Slot(str)
    def openFolder(self, path):
        if path and os.path.isdir(path):
            QDesktopServices.openUrl(QUrl.fromLocalFile(path))

    @Slot(str)
    def copy(self, text):
        QGuiApplication.clipboard().setText(text)

    def shutdown(self):
        self._quitting = True  # stops the background details fetch
        from .net import QUITTING
        QUITTING.set()  # lookup loops (covers, ProtonDB) skip the rest: the process ends sooner
        if self._lan:
            self._lan.stop()
        if getattr(self, "_freezer", None):
            self._freezer.stop()  # never leave a game stopped behind
        for th in list(self._throttles.values()):
            th.stop()  # a download frozen by the speed limit would not see the request to end
        for p in list(self.procs.values()):
            p.terminate()
            p.waitForFinished(3000)
        self.pool.shutdown(wait=False, cancel_futures=True)
        self.anim_pool.shutdown(wait=False, cancel_futures=True)  # queued cover lookups would hold up the exit
        if self._focus is not None:  # closing Cornerplay mid-game: put the PC back as it was
            from . import focus
            try:
                focus.end(self._focus)
            except Exception:
                pass
        self._sys_pool.shutdown(wait=False, cancel_futures=True)

    # --- demo ------------------------------------------------------------
    def _load_demo(self):
        cdn = "https://cdn.cloudflare.steamstatic.com/steam/apps"
        rows = [("steam", "1245620", "Elden Ring", True), ("steam", "1091500", "Cyberpunk 2077", True),
                ("steam", "413150", "Stardew Valley", False), ("steam", "367520", "Hollow Knight", True),
                ("epic", "1145360", "Hades", True), ("epic", "292030", "The Witcher 3: Wild Hunt", False),
                ("epic", "504230", "Celeste", False), ("gog", "1174180", "Red Dead Redemption 2", False),
                ("gog", "588650", "Dead Cells", True), ("gog", "646570", "Slay the Spire", False),
                ("amazon", "268910", "Cuphead", True), ("amazon", "105600", "Terraria", False),
                ("battlenet", "battlenet-app", "Battle.net", True), ("battlenet", "pro", "Overwatch 2", True),
                ("battlenet", "fenris", "Diablo IV", True)]
        rows += [("gog", "1091500", "Cyberpunk 2077", True), ("epic", "1091500", "Cyberpunk 2077", False),
                 ("gog", "292030", "The Witcher 3: Wild Hunt", True)]
        games = []
        for store, appid, title, inst in rows:
            art = (LAUNCHER_COVER if appid == "battlenet-app" else
                   "" if store == "battlenet" else f"{cdn}/{appid}/library_600x900.jpg")
            games.append(Game(store=store, id=appid, title=title, cover=art,
                              cover_fallback=art and appid.isdigit() and f"{cdn}/{appid}/header.jpg" or "", installed=inst))
        hints = {"pro": 2357570, "fenris": 2344520}
        for g in games:
            if g.id in hints:
                g.extra["steam_appid"] = hints[g.id]
        for g in games:
            if g.key in ("epic:1145360", "gog:588650"):
                g.extra["update"] = True
        now = int(time.time())
        self.model.played = {"epic:1145360": {"seconds": 41 * 3600, "last": now - 3 * 3600},
                             "steam:1245620": {"seconds": 120 * 3600, "last": now - 2 * 86400},
                             "gog:588650": {"seconds": 9 * 3600, "last": now - 26 * 3600},
                             "battlenet:pro": {"seconds": 1800, "last": now - 20 * 86400}}
        self.model.set_games(games)
        self.pool.submit(lambda: (covers.fill_all(games), protondb.refresh(_appid(g) for g in games),
                                  self._after.emit(lambda: (self.model.touch(), self.storesChanged.emit()))))
        self.model.jobs["gog:646570"] = {"kind": "install", "progress": 42.0, "speed": 18.4e6, "eta": 260, "etaAt": time.monotonic()}

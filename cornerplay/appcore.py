"""What app.py and its parts (appparts/) share: helpers, the library model and its filter.
Split out of app.py; app.py re-exports the names other modules import from it."""
import os
import re
import shutil
import time
from pathlib import Path

from PySide6.QtCore import (QAbstractListModel, QByteArray, QModelIndex, QCoreApplication, QProcess, QSortFilterProxyModel, Qt, Property, Signal, Slot)



from . import dlcfinder
from . import patchnotes, achievements, search, couch, statsdata, storage, covers, details, shelves, playtime, protondb, theme as themes
from .config import CACHE_DIR, game_options, settings
from .stores.base import Game
from .stores import battlenet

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
            QCoreApplication.translate("app", "The update did not install: %1"),
            QCoreApplication.translate("app", "your own edits to %1 are in the way"),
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
            QCoreApplication.translate("app", "Achievement unlocked: %1"),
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
                             else achievements.progress("epic:" + g.id) if g.store == "epic"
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
        d["streamFrom"] = "" if g.installed else getattr(self, "lan_stream", {}).get(key, "")  # Play anywhere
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
        self._ranks, self._ranks_gen = [], None
        self._source = model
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
        # Asked thousands of times for one keystroke in the search box: every row's place is
        # worked out once, and here two numbers are compared.
        stamp = (self._source.generation, self._sort, self._shelf)
        if self._ranks_gen != stamp:
            keys = [self._key(row) for row in range(len(self._source.groups))]
            place = {k: i for i, k in enumerate(sorted(set(keys)))}  # equal keys share one: the sort stays stable
            self._ranks, self._ranks_gen = [place[k] for k in keys], stamp
        return self._ranks[left.row()] < self._ranks[right.row()]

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

    @staticmethod
    def _initial(title):
        c = title.strip().upper()[:1]
        return c if "A" <= c <= "Z" else "#"

    @Slot(int, result=str)
    def initialAt(self, row):
        """The letter a row stands under in the A to Z strip ("#" for anything else)."""
        idx = self.mapToSource(self.index(row, 0))
        model = self.sourceModel()
        return self._initial(model.rep(model.groups[idx.row()]).title) if idx.isValid() else "#"

    @Slot(str, result=int)
    def firstWith(self, start):
        """The first row whose title starts with this (in small letters); -1 when none does."""
        model = self.sourceModel()
        for row in range(self.rowCount()):
            idx = self.mapToSource(self.index(row, 0))
            if model.rep(model.groups[idx.row()]).title.lower().startswith(start):
                return row
        return -1

    @Slot(result="QVariantList")
    def initials(self):
        """initialAt() of every row, in order."""
        return [self.initialAt(row) for row in range(self.rowCount())]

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



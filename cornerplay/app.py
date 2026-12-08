"""Qt side of Cornerplay: the library model, background jobs and the object QML talks to.

The object QML talks to (AioLaunch): the library, stores, games and launching here; every
other area is a part of it in appparts/ (a mixin each), and the shared helpers are in appcore.py."""
import json
import os
import re
import shutil
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PySide6.QtCore import (QDate, QLocale, QFileSystemWatcher, QCoreApplication, QObject,
                            QProcess, QProcessEnvironment, Qt, QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication
from PySide6.QtQml import QJSValue

import shlex


from . import family, osinfo
from . import patchnotes, syscontrol, achievements, perf, search, couch, statsdata, steamrun, health, savebackup, importer, personal, storage, covers, details, epicfree, shelves, gamecolour, playtime, protondb, steamcompat, steaminput, proton, runner, saves, session, steamgames, steamshortcut, theme as themes
from .config import CACHE_DIR, DEFAULTS, LANGUAGES, LOG_DIR, game_options, read_json, settings, write_json
from .net import redact
from .runner import StoreError
from .osinfo import python_argv
from .stores.base import Game, PartialResult, drop_side_builds
from .stores import battlenet
from .stores.battlenet import LAUNCHER_COVER
from .stores import custom as custom_games
from .stores import all_stores
from .appcore import (LIBRARY_CACHE, PALETTE, job_detail, RECENT_ROW, _t, _short_date, ui_language, _covers, _PLUGINS, _FAMILY, _DEMO, _BECAUSE, _appid, _heroes, _logos, _cover, _can_notify, _desktop_notify, LibraryModel, LibraryProxy, _battery)
from .appparts.signals import SharedSignals
from .appparts.system import SystemMixin
from .appparts.installs import InstallsMixin
from .appparts.shop import ShopMixin
from .appparts.modding import ModsMixin
from .appparts.accounts import AccountsMixin
from .appparts.people import PeopleMixin
from .appparts.tv import TvMixin
from .appparts.shots import ScreenshotsMixin
from .appparts.running import RunningMixin
from .appparts.remote import RemoteMixin
from .appparts.dlc import DlcMixin
from .appparts.heal import HealMixin


class AioLaunch(QObject, SharedSignals, SystemMixin, InstallsMixin, ShopMixin, ModsMixin, AccountsMixin, PeopleMixin, TvMixin, ScreenshotsMixin, RunningMixin, RemoteMixin, DlcMixin, HealMixin):
    # The interface's locale for dates and times in QML (Qt.locale(app.uiLocale)), so they follow
    # the interface language and not the system's.
    uiLocale = Property(str, lambda self: {"ro": "ro_RO"}.get(statsdata.LANG, "en_GB"), constant=True)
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
    storageReady = Signal("QVariantMap")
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

    storesInfo = Property("QVariantList", _stores_info, notify=SharedSignals.storesChanged)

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

    recentGames = Property("QVariantList", lambda s: s._once_per_change("recent", s._recent_games), notify=SharedSignals.storesChanged)
    updateCount = Property(int, lambda s: s._once_per_change(
        "updates", lambda: sum(1 for g in s.model.games if g.installed and g.extra.get("update"))), notify=SharedSignals.storesChanged)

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
                          notify=SharedSignals.storesChanged)
    # The sidebar's "Installed" tab: games with a copy on this PC (hidden ones are not counted, as in totalCount).
    installedCount = Property(int, lambda s: s._once_per_change(
        "installed", lambda: sum(1 for grp in s.model.groups if any(g.installed for g in grp) and not s.model.is_hidden(grp))),
        notify=SharedSignals.storesChanged)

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
            # the other PCs' latest saves (the sync folder): restore points too
            if self._shares_saves(g):
                others = [{"machine": o["machine"], "from": o["name"], "path": o["path"],
                           "when": _short_date(o["newest"], True) + time.strftime(", %H:%M", time.localtime(o["newest"]))}
                          for o in savebackup.elsewhere(g)]
            else:
                others = []
            info = [{"_meta": True, "known": known, "found": found, "indexed": bool(savebackup.index().get("games")),
                     "others": others}]
            return lambda: self.savesReady.emit(key, info + rows)
        self._bg(work)

    @Slot(str, str, bool)
    def pinSaves(self, key, name, on):
        """Keep this backup for good (history pruning leaves it)."""
        g = self.model.find(key)
        if g:
            savebackup.pin(g, name, on)
            self.loadSaveBackups(key)

    @Slot(str, str)
    def takeSavesFrom(self, key, machine):
        """Restore another PC's latest save of this game (what is here is backed up first)."""
        g = self.model.find(key)
        if not g or self._playing.get(key):
            self.toast.emit("Close the game first, then restore")
            return

        def work():
            o = next((o for o in savebackup.elsewhere(g) if o["machine"] == machine), None)
            if not o:
                return lambda: self.toast.emit("That PC's save is not in the sync folder any more")
            n = savebackup.take(g, o["path"], _appid(g))
            return lambda: (self.toast.emit(f"Put back {n} save file{'s' if n != 1 else ''} of {g.title} from {o['name']}"),
                            self.loadSaveBackups(key))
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

    @Slot(str)
    def copyText(self, text):
        QGuiApplication.clipboard().setText(text)
        self.toast.emit("Copied: paste it into a terminal")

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

    @Slot(str, result=str)
    def trToast(self, message):
        """A toast in the interface language (toastsi18n.py)."""
        from . import toastsi18n
        return toastsi18n.translate(message)

    @Slot(str, bool, str, result="QVariantMap")
    def pickGame(self, length, installed_only, avoid):
        """One game to play (the first of pickGames), for callers that want just one."""
        picks = self.pickGames(length, installed_only, avoid, "")
        return picks[0] if picks else {}

    @Slot(str, bool, str, str, result="QVariantList")
    def pickGames(self, length, installed_only, avoid, company):
        return self._pick(length, installed_only, avoid, company)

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

    @Slot(str)
    def preferCopy(self, key):
        g = self.model.find(key)
        if g and len(self.model.group_of(key)) > 1:
            game_options.set(self.model.group_id(g), "prefer", key)
            self._touch(key)

    def _copies(self, g):
        """Your copies of the game on other stores (merged in the library or not)."""
        n = covers.norm(g.title)
        return [c for c in self.model.games if c.store != g.store and c.store in self.stores
                and c.id != "battlenet-app" and covers.norm(c.title) == n]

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

    def _steam_localconfig(self, key):
        g = self.model.find(key)
        if not g or g.store != "steam":
            return None, None
        path = self.stores["steam"].localconfig()
        return g, (str(path) if path else None)

    @Slot(str, result="QVariantMap")
    def steamInput(self, key):
        """{"choices", "current"} for a Steam game's Steam Input picker (Steam's own per-game setting)."""
        g, path = self._steam_localconfig(key)
        if not path or not os.path.isfile(path):
            return {"choices": [], "current": ""}
        return {"choices": steaminput.choices(), "current": steaminput.current(path, g.id)}

    @Slot(str, str)
    def setSteamInput(self, key, mode):
        """Turn Steam Input on or off for this game ("" = Steam decides). Closes Steam meanwhile."""
        g, path = self._steam_localconfig(key)
        if not path:
            return
        words = {"on": "on", "off": "off"}

        def fn():
            steaminput.set_mode(path, g.id, mode)
            return (f"Steam Input is {words[mode]} for {g.title}" if mode
                    else f"{g.title} uses Steam's Steam Input setting again")
        self._steam_job(fn, f"Setting Steam Input for {g.title}…")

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
        if self._pad_wait_key == key:  # Play again while waiting: start now
            return self._pad_wait_done(started=False)
        self._pad_driver_warning()
        if not self._standin_for(key) and self._wait_for_pad(key):
            return
        self._play(key, "download")

    # --- the stand-in controller (standin.py): a virtual pad the game sees from the start ---
    # A game that started but never shows up as playing (a launcher Cornerplay cannot follow)
    # keeps its stand-in this long; a launch that failed or was cancelled lets go at once.
    STANDIN_GRACE = 1800
    _standin_keys = {}   # key -> {"since": when Play was pressed, "seen": it showed up as playing}

    def _standin_for(self, key):
        """Plug the stand-in in for a game Cornerplay starts itself, so Play never waits for a
        sleeping pad. Steam's games keep Steam Input's own pads (and the wait)."""
        pads = getattr(self, "gamepad", None)
        g = self.model.find(key)
        if (pads is None or g is None or g.store == "steam" or self.demo or osinfo.WINDOWS
                or not settings.get("pad_standin")):
            return False
        if not pads.standin_start():
            return False
        self._standin_keys = {**self._standin_keys, key: {"since": time.monotonic(), "seen": False}}
        if not hasattr(self, "_standin_timer"):
            self._standin_timer = QTimer(self, interval=5000, timeout=self._standin_check)
            self.nowPlayingChanged.connect(self._standin_check)
        self._standin_timer.start()
        return True

    def _standin_check(self):
        """Unplug the stand-in once no game it was plugged in for is running."""
        if not self._standin_keys:
            return
        now, keep = time.monotonic(), {}
        for key, st in self._standin_keys.items():
            if key in self._playing:
                keep[key] = {**st, "seen": True}
            elif not st["seen"] and now - st["since"] < self.STANDIN_GRACE and key in self._starting:
                keep[key] = st  # still starting (a launcher, a save sync)
        self._standin_keys = keep
        if not keep:
            self._standin_timer.stop()
            self.gamepad.standin_stop()

    PAD_WAIT_S = 15
    _pad_wait_key = None

    def _wait_for_pad(self, key):
        """Settings > Games > Controllers: a pad that is asleep when the game starts stays
        invisible to it, so hold the start until the pad wakes (or PAD_WAIT_S passes)."""
        pads = getattr(self, "gamepad", None)
        if self.demo or osinfo.WINDOWS or not settings.get("wait_for_pad") or pads is None or pads.connected:
            return False
        names = health.sleeping_receivers()
        if not names:
            return False
        g = self.model.find(key)
        if self._pad_wait_key:
            self._pad_wait_done(started=False, start=False)
        self._pad_wait_key, self._pad_wait_left = key, self.PAD_WAIT_S * 4
        self._pad_wait_timer = QTimer(self, interval=250, timeout=self._pad_wait_tick)
        self._pad_wait_timer.start()
        self.toast.emit(_t("Your controller is asleep: press a button on it. %1 starts as soon as it wakes (press Play again to start now)")
                        .replace("%1", g.title if g else _t("The game")))
        return True

    def _pad_wait_tick(self):
        self._pad_wait_left -= 1
        if self.gamepad.connected:  # a second more, so Steam Input has its virtual pad ready too
            self._pad_wait_timer.stop()
            QTimer.singleShot(1000, self, lambda: self._pad_wait_key and self._pad_wait_done(started=True))
        elif self._pad_wait_left <= 0:
            self._pad_wait_done(started=False)

    def _pad_wait_done(self, started, start=True):
        key, self._pad_wait_key = self._pad_wait_key, None
        self._pad_wait_timer.stop()
        self._pad_wait_timer.deleteLater()
        if start and key:
            if started:
                self.toast.emit(_t("Controller connected, starting"))
            self._play(key, "download")

    def _pad_driver_warning(self):
        """Once a run, starting a game: a plugged-in controller no driver took (after a kernel
        update without a restart, most often) is invisible to the game, so say it and why."""
        if self.demo or getattr(self, "_pad_driver_warned", False):
            return
        names = health.pad_driver_problem()  # a few small sysfs reads
        if not names:
            return
        self._pad_driver_warned = True
        if health.running_kernel_modules_missing():
            self.toast.emit(f"{names} will not work in this game: Linux was updated, restart the PC to fix it")
        else:
            self.toast.emit(f"{names} has no driver, so this game may not see it (Settings > Health check)")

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

    # The plugin store (pluginstore.py): other people's plugins, from an index on GitHub
    pluginStoreChanged = Signal()
    _plugin_index = None    # the index as fetched, or None
    _plugin_store_error = ""

    pluginStore = Property("QVariantMap", lambda s: {
        "loaded": s._plugin_index is not None, "error": s._plugin_store_error,
        "plugins": __import__("cornerplay.pluginstore", fromlist=["entries"]).entries(s._plugin_index or {})},
        notify=pluginStoreChanged)

    @Slot()
    def loadPluginStore(self):
        from . import pluginstore

        def work():
            try:
                index, err = pluginstore.fetch_index(), ""
            except Exception as e:  # noqa: BLE001 - offline, GitHub down: say so in Settings
                index, err = None, f"Could not load the plugin list ({type(e).__name__})"

            def done():
                self._plugin_index, self._plugin_store_error = index, err
                self.pluginStoreChanged.emit()
            return done
        self._bg(work)

    @Slot(str)
    def installPlugin(self, name):
        from . import pluginstore
        entry = next((e for e in pluginstore.entries(self._plugin_index or {}) if e["name"] == name), None)
        if not entry or self.demo:
            return
        self.toast.emit(f"Installing {entry['title']}…")

        def work():
            try:
                title, err = pluginstore.install(entry), ""
            except Exception as e:  # noqa: BLE001 - a bad download or zip: nothing was installed
                title, err = entry["title"], str(e) if isinstance(e, pluginstore.StoreError) else f"{type(e).__name__}: {e}"

            def done():
                self.pluginsChanged.emit()
                self.pluginStoreChanged.emit()
                if err:
                    self.toast.emit(f"{title}: {err}")
                elif name in {p["name"] for p in self._plugin_list() if p["on"]}:
                    self._plugins_load()  # an update of one in use: the new version from now on
                    self.toast.emit(f"Updated {title}")
                else:
                    self.toast.emit(f"Installed {title}. It is off: switch it on above when you trust it")
            return done
        self._bg(work)

    @Slot(str)
    def removePlugin(self, name):
        from . import pluginstore
        pluginstore.remove(name)
        self._plugins_load()
        self.pluginStoreChanged.emit()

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

    wishlistAll = Property("QVariantList", _wishlist_all, notify=SharedSignals.wishlistChanged)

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

    lookStyles = Property("QVariantList", lambda s: [{"name": n, "settings": st} for n, st in themes.STYLES.items()],
                          constant=True)

    @Slot(str)
    def applyStyle(self, name):
        """A Style (theme.STYLES): every look_* touch at once. The ones it replaced are kept for Undo style."""
        style = themes.STYLES.get(name)
        if not style:
            return
        before = {k: bool(settings.get(k)) for k in style}
        if before == style:
            return
        settings.set("style_undo", before)
        for key, value in style.items():
            self.setSetting(key, value)
        self.settingsChanged.emit()

    @Slot()
    def undoStyle(self):
        """The look_* touches as they were before the last Style pick."""
        for key, value in (settings.get("style_undo") or {}).items():
            self.setSetting(key, value)
        settings.set("style_undo", {})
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

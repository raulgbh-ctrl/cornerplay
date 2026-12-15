"""Qt side of Cornerplay: the library model, background jobs and the object QML talks to.

The object QML talks to (AioLaunch): the library, stores, games and launching here; every
other area is a part of it in appparts/ (a mixin each), and the shared helpers are in appcore.py."""
import os
import re
import shutil
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PySide6.QtCore import (QFileSystemWatcher, QCoreApplication, QObject,
                            QProcess, QProcessEnvironment, QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication
from PySide6.QtQml import QJSValue



from . import patchnotes, syscontrol, search, couch, statsdata, personal, covers, details, shelves, gamecolour, playtime, protondb, proton, saves, session, theme as themes
from .config import CACHE_DIR, DEFAULTS, LANGUAGES, LOG_DIR, game_options, read_json, settings, write_json
from .net import redact
from .runner import StoreError
from .stores.base import Game, PartialResult, drop_side_builds
from .stores import battlenet
from .stores.battlenet import LAUNCHER_COVER
from .stores import all_stores
from .appcore import (LIBRARY_CACHE, PALETTE, job_detail, RECENT_ROW, _t, _short_date, ui_language, _covers, _DEMO, _appid, _heroes, _logos, _cover, LibraryModel, LibraryProxy)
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
from .appparts.look import LookMixin
from .appparts.library import LibraryMixin
from .appparts.achieve import AchievementsMixin
from .appparts.protonmix import ProtonMixin
from .appparts.launch import LaunchMixin
from .appparts.extras import ExtrasMixin


class AioLaunch(QObject, SharedSignals, SystemMixin, InstallsMixin, ShopMixin, ModsMixin, AccountsMixin, PeopleMixin, TvMixin, ScreenshotsMixin, RunningMixin, RemoteMixin, DlcMixin, HealMixin, LookMixin, LibraryMixin, AchievementsMixin, ProtonMixin, LaunchMixin, ExtrasMixin):
    # The interface's locale for dates and times in QML (Qt.locale(app.uiLocale)), so they follow
    # the interface language and not the system's.
    uiLocale = Property(str, lambda self: {"ro": "ro_RO"}.get(statsdata.LANG, "en_GB"), constant=True)
    nxmState = Signal(bool)  # is Cornerplay the handler for nxm:// links (answer to checkNxm / handleNxmLinks)
    refreshingChanged = Signal()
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
    dlcsStale = Signal(str)  # key: a library refresh changed which DLC you own; an open DLC window looks again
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
        self._tiles = {s.id: getattr(s, "tile", s.color) for s in self.stores.values()}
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
        self.nowPlayingChanged.connect(self._ach_playing)  # new achievements while you play (appparts/achieve.py)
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
        self._make_settings_map()
        self._updates_seen = set()
        self._colour_pending = set()
        self._details_pending = set()
        self._sounds = None  # TV-mode sound effects, created on first use
        self._dlc_cache = {}  # key -> (time, rows)
        self._last_local = 0.0
        self._last_owned = time.time()  # the start-up refresh just asked every store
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
        QTimer.singleShot(90 * 1000, self._comet_prepare)  # GOG's achievements need it (comet.py)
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
    # Each store's tile colour, fixed: every game card and store tile reads one, and asking
    # storesInfo for it rebuilt that whole list (and re-ran every card) on each storesChanged.
    storeTiles = Property("QVariantMap", lambda s: s._tiles, constant=True)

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
    # When the last full refresh finished (ms since the epoch, 0 = not yet): the refresh button's tooltip says how long ago.
    refreshedAt = Property(float, lambda s: getattr(s, "_refreshed_at", 0.0) * 1000, notify=refreshingChanged)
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
        if force:
            from . import dlcfinder
            dlcfinder.forget_owned()  # a purchase made a moment ago shows in the DLC lists too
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
            # Back from a store's web page: what you just bought there (a game, a DLC) shows
            # without a restart. Epic and GOG ask their servers, so at most every 10 minutes.
            if time.time() - self._last_owned > 600:
                self._last_owned = time.time()
                for sid in ("epic", "gog"):
                    if sid in self.stores:
                        self.refresh(sid)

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
        before = {g.key: g.extra.get("dlcs") for g in self.model.games if g.store == store_id}
        if games is not None and self.model.replace_store(store_id, games):
            write_json(LIBRARY_CACHE, [g.to_dict() for g in self.model.games])
            self._dlcs_owned_changed({g.key for g in games if g.extra.get("dlcs") != before.get(g.key)})
        if store_id == "battlenet" and games is not None:
            self._bnet_progress(games)
            self._battlenet_warm()
        if error:
            self.toast.emit(error)
        if not self._pending:
            self._refreshed_at = time.time()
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
                if b.get("speed"):  # from the Battle.net Agent's log, while it downloads
                    new["speed"] = float(b["speed"])
                if b.get("eta") is not None:
                    new["eta"], new["etaAt"] = int(b["eta"]), time.monotonic()
                if {k: v for k, v in (cur or {}).items() if k != "etaAt"} != {k: v for k, v in new.items() if k != "etaAt"}:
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
            if b.get("speed"):  # from the files Steam is writing (stores/steam.py busy())
                new["speed"] = float(b["speed"])
            if b.get("eta") is not None:
                new["eta"], new["etaAt"] = int(b["eta"]), time.monotonic()
            cur = self.model.jobs.get(key) or {}
            if {k: v for k, v in cur.items() if k != "etaAt"} != {k: v for k, v in new.items() if k != "etaAt"}:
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
    retroProblem = Property(str, lambda s: s.stores["retro"].problem(), notify=SharedSignals.settingsChanged)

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
    still = Property(bool, lambda s: bool(settings.get("a11y_motion")) or s.light, notify=SharedSignals.settingsChanged)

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
                     else s._per_settings.setdefault("light", s._light()), notify=SharedSignals.settingsChanged)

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

    # --- settings and helpers --------------------------------------------
    # Every setting, by key, for QML (app.settingsMap.<key>). A property map: a binding on one key
    # runs again only when that key changes. As one QVariantMap it was rebuilt into a new JS
    # object on each of its ~850 reads, and every binding on any setting ran on each change
    # (~45 ms, frames dropped, at every toggle).
    settingsMap = Property(QObject, lambda s: s._settings_map, constant=True)

    def _make_settings_map(self):
        import copy
        import warnings
        from PySide6.QtQml import QQmlPropertyMap
        with warnings.catch_warnings():  # PySide marks its plain constructor deprecated; it is fine
            warnings.simplefilter("ignore", DeprecationWarning)
            self._settings_map = QQmlPropertyMap(self)
        self._settings_seen = {}

        def sync():
            for k in DEFAULTS:  # every key there from the start: a binding never meets a missing one
                v = settings.get(k)
                if k not in self._settings_seen or self._settings_seen[k] != v:
                    self._settings_seen[k] = copy.deepcopy(v)  # a list changed in place still counts
                    self._settings_map.insert(k, v)
        sync()
        self._sync_settings_map = sync
        import threading

        def changed():  # settings.set from a worker thread: the map is the interface's, update it there
            if threading.current_thread() is threading.main_thread():
                sync()
            else:
                self._after.emit(sync)
        settings.listeners.append(changed)
        self.settingsChanged.connect(sync)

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

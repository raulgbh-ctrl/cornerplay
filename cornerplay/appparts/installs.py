"""Installing and keeping games up to date: overnight installs and updates, storage and putting
games away, the Install window, downloads and their queue.

A part of app.AioLaunch (see appparts/__init__.py)."""
import json
import os
import re
import time
from pathlib import Path

from PySide6.QtCore import (QProcess, Qt, QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QGuiApplication



from ..net import why
from .. import installinfo, savebackup, importer, storage, shelves, playtime, runner
from ..config import LOG_DIR, game_options, read_json, settings, write_json
from ..runner import StoreError
from ..osinfo import python_argv
from ..stores.base import Command, run as store_run
from ..appcore import (PROGRESS, SPEED, ETA, _UNITS, _left_behind, _short_date, _covers, _appid, _cover, _can_notify, _desktop_notify)


class InstallsMixin:

    def _downloads_busy(self):
        """An install running, queued or paused: its half-made folder must not look left behind."""
        return bool(self.procs or self._queue or self._paused)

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
        root = str(Path(__file__).resolve().parent.parent.parent)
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
            from ..stores.amazon import NILE_DIR
            path = NILE_DIR / "installed.json"
            data = read_json(path) or []
            for entry in data:
                if entry.get("id") == g.id:
                    entry["path"] = dst
            write_json(path, data)
        shelves.forget_install_times()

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
            if g.store == "battlenet":
                self._show_battlenet()  # its Install button is what you need to see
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
        if store.external_installs:
            self._detach(cmd.argv, cmd.env, cmd.cwd, key)
            self.toast.emit(f"{store.name} is taking over the update of {g.title}")
            return
        if g.store in ("epic", "gog", "amazon"):  # btrfs: a free safety copy first (safety.py)
            from .. import safety
            cmd = safety.wrap(key, g.install_path, cmd)
        self._start_job(g, "update", cmd)

    @Slot(str, result=float)
    def updateCopyTime(self, key):
        """When the safety copy from before the last update was made (0: none)."""
        g = self.model.find(key)
        if not g or self.demo:
            return 0.0
        from .. import safety
        return float(safety.has_copy(key, g.install_path))

    @Slot(str)
    def undoUpdate(self, key):
        """Put the game back as it was before its last update (the btrfs safety copy)."""
        g, _store = self._guard(key)
        if not g or key in self.procs or any(p.get("key") == key for p in self._now_playing()):
            return
        from .. import safety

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
        from .. import safety
        import threading
        self.toast.emit("Sharing identical files between your Proton prefixes…")

        def work():
            try:
                r = safety.share_prefix_files(str(settings.games_dir / "prefixes"))
            except Exception as e:  # its own thread: say so rather than go quiet
                r = {"files": 0, "saved": 0, "error": why(e)}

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
        from ..compress import low_priority  # never a stutter in the game you play meanwhile
        argv = low_priority(cmd.argv) if kind in self.DOWNLOADS or kind == "uninstall" else list(cmd.argv)
        p.start(argv[0], argv[1:])

    def _throttle(self, key, p):
        from .. import throttle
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
        if not p.property("cancelled") and not p.property("paused"):
            QTimer.singleShot(0, lambda: self._heal_job(g, kind, code))  # Fix it for me: start the game again

    def _touch(self, key):
        self.model.touch(key)
        self.gameChanged.emit(key)
        self.downloadsChanged.emit()
    _remote = None
    _remote_error = ""
    _gamenight = {"open": False, "keys": [], "votes": {}}

    PAD_KEYS = {"up": Qt.Key_Up, "down": Qt.Key_Down, "left": Qt.Key_Left, "right": Qt.Key_Right,
                "a": Qt.Key_Return, "b": Qt.Key_Escape, "x": Qt.Key_F2, "y": Qt.Key_F3, "view": Qt.Key_F4,
                "guide": Qt.Key_F10, "qa": Qt.Key_F9, "lb": Qt.Key_PageUp, "rb": Qt.Key_PageDown}

    def _notify(self, title, body=""):
        """A desktop notification, only while Cornerplay is not in front (a game, another app)."""
        if QGuiApplication.applicationState() == Qt.ApplicationActive:
            return
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", title, body])

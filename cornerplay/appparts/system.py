"""This PC: the health check, launch problems explained, the TV login session, known fixes, tools
in a game's prefix, backups, clean-ups, shaders and what players with a PC like yours did.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import re
import shutil
from pathlib import Path

from PySide6.QtCore import (QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QGuiApplication

import shlex


from .. import pkgs, cleanup, backup, health, problems, storage, runner
from .. import __version__
from ..config import game_options, settings
from ..runner import StoreError
from ..osinfo import python_argv
from ..stores.base import Command
from ..appcore import (_t, _appid)


class SystemMixin:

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
            from .. import toastsi18n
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
        from .. import report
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
        from .. import userns

        def work():
            ok = userns.allow()
            return lambda: self.toast.emit(_t("Windows games can start now") if ok else
                                           _t("Not allowed. In a terminal: ") + userns.manual_command())
        self._bg(work)

    @Slot()
    def fetchBackends(self):
        self.toast.emit("Downloading the store tools…")
        self._detach(python_argv("cornerplay", "--fetch-backends"),
                     {"PYTHONPATH": str(Path(__file__).resolve().parent.parent.parent)}, "", "fetch-backends")
        QTimer.singleShot(20000, self.checkHealth)

    _tools_checked = False

    def _update_tools(self):
        """Once after each Cornerplay update: the store tools Cornerplay downloaded go to their
        newest release too. An old legendary cannot read the games Epic packs in newer ways."""
        from ..config import BACKEND_REPOS, BIN_DIR
        from ..osinfo import exe
        if (self.demo or self._tools_checked or self.procs or settings.get("tools_for") == __version__
                or not any((BIN_DIR / exe(name)).exists() for name in BACKEND_REPOS)):
            return
        self._tools_checked = True

        def work():
            from ..__main__ import fetch_backends
            if self._network_ok() and fetch_backends() == 0:  # else: at the next start
                return lambda: settings.set("tools_for", __version__)
        self._bg(work)

    @Slot(str, result=str)
    def installHint(self, thing):
        """How to install a program on this distribution ("sudo apt-get install gamescope", ...)."""
        return pkgs.hint(thing)

    # --- launch problems explained --------------------------------------------------
    launchProblem = Signal(str, "QVariantMap")  # key, {"title", "cause", "detail", "fix"}

    def _after_session(self, data):
        """A game started from Cornerplay ended: if it closed within seconds, say why when the log shows it."""
        key = data.get("key", "")
        ran = (data.get("since") or 0) - (data.get("started") or data.get("since") or 0)
        if key and self._heal_after(key, ran):
            return  # Fix it for me is trying fixes: it moves on to the next, or keeps this one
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
        self._found[key] = found  # what Fix it for me starts from
        if not hasattr(self, "_last_problem"):
            self._last_problem = {}
        self._last_problem[key] = found.get("fix", "") or "crash"  # the game's page then suggests tweaks
        # In the interface language (problems.py's words are templates too, see toastsi18n).
        from .. import toastsi18n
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
    sessionOutdated = Property(bool, lambda s: __import__("cornerplay.loginsession", fromlist=["outdated"]).outdated(), notify=sessionChanged)
    sessionPackaged = Property(bool, lambda s: __import__("cornerplay.loginsession", fromlist=["packaged"]).packaged(), constant=True)

    def _autologin(self):
        from .. import loginsession
        return {"on": loginsession.autologin_on(), "why": loginsession.autologin_supported(),
                "dm": loginsession.display_manager()}

    sessionAutologin = Property("QVariantMap", _autologin, notify=sessionChanged)

    @Slot(bool)
    def setSessionAutologin(self, on):
        """Settings: start straight into Cornerplay (TV) when the PC boots (one password)."""
        from .. import loginsession

        def work():
            err = loginsession.set_autologin(on)

            def done():
                self.sessionChanged.emit()
                if err:
                    self.toast.emit(f"Not changed: {err}")
                elif on:
                    self.toast.emit("The PC now starts straight into Cornerplay (TV). Switch to desktop goes to the login screen")
                else:
                    self.toast.emit("The PC starts at the login screen again")
            return done
        self._bg(work)

    @Slot(bool)
    def setLoginSession(self, on):
        """Settings: add or remove "Cornerplay (TV)" at the login screen (one password)."""
        from .. import loginsession

        was_installed = loginsession.installed()

        def work():
            err = loginsession.install() if on else loginsession.remove()

            def done():
                self.sessionChanged.emit()
                if err:
                    self.toast.emit(f"Login session not changed: {err}")
                elif on and was_installed:
                    self.toast.emit("Cornerplay (TV) session updated")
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
        from .. import pcgw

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
            from ..savebackup import prefix_for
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
        from ..savebackup import BACKUPS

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
        from .. import shaders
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
            from .. import pdbreports
            try:
                pdbreports.refresh(appids)
            except Exception:
                pass
            return lambda: setattr(self, "_reports_busy", False)
        self._bg(work)

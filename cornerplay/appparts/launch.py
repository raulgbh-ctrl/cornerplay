"""Starting and stopping games: Play, the stand-in controller and the wait for a sleeping pad,
saves before a game, now playing, the controller as keyboard and mouse, focus while playing,
screenshots and clips, quitting, and the sessions that end.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

from PySide6.QtCore import (QTimer, Property, Signal, Slot)


from .. import net
from .. import family, osinfo
from .. import perf, steamrun, health, savebackup, personal, shelves, playtime, runner, saves, session
from ..config import CACHE_DIR, LOG_DIR, game_options, read_json, settings, write_json
from ..osinfo import python_argv
from ..stores import battlenet
from ..appcore import (_t, _short_date, _appid)


class LaunchMixin:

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
        from .. import bnethide
        store = self.stores.get("battlenet")
        if not store or not bnethide.available():
            return False
        bnethide.rule(False)  # kept ready in the background, its windows open hidden; the next game hides them again
        return battlenet.launcher_running(store) and bnethide.show()

    def _battlenet_warm(self):
        """Settings > Battle.net ready in the background: started hidden once per run, so its
        games start in seconds (it takes half a minute to open under Proton)."""
        from .. import bnethide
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
        from ..personal import sync_root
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
                from .. import steps
                failed = steps.before(g.key, opts["before"])
                if failed:
                    self._worker_toast.emit(_t("A command before the game did not work:") + " " + failed[0])
            try:
                with runner.using(opts):
                    cmd = store.launch(g)
                if opts.get("args") and g.store in ("epic", "gog", "amazon", "custom", "humble"):
                    cmd.argv += runner.split_args(opts["args"])
            except Exception as e:  # a store said no (sign-in expired, files missing): say so at once
                msg = net.why(e)
                return lambda: (self._launch_state(key, "fail"), self.toast.emit(f"Could not start {g.title}: {msg}"))
            return lambda: self._start(g, cmd, saves.enabled_for(g))
        self._bg(work)

    def _hide_steam(self, g):
        """Hyprland / Windows: Steam's own windows ("Launching...", its main window) stay out of
        sight until its game is up (launcherhide.py). Steam games are not started through
        session.py (no saves to sync, no playtime to time), so this is where that happens."""
        import threading
        from .. import launcherhide
        from ..osinfo import WINDOWS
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
            from .. import hypr  # Hyprland: the game opens on an empty workspace; back after
            if hypr.running():
                here = hypr.workspace()
                if here and hypr.focus_workspace("empty"):
                    self._ws_return = here
                    QTimer.singleShot(60000, self._ws_fallback)  # a game that never really started
        log = str(LOG_DIR / (re.sub(r"[^A-Za-z0-9_.-]", "_", g.key) + ".log"))
        # Through session.py: saves synced, playtime timed, or (Prism, which times Minecraft
        # itself) the game followed, so Cornerplay knows it is playing and steps aside.
        if (g.store in saves.SUPPORTED or g.store in playtime.TIMED or g.store == "prism") and g.id != "battlenet-app":
            job = CACHE_DIR / f"sessions/job-{os.getpid()}-{int(time.time() * 1000)}.json"
            write_json(job, {"game": g.to_dict(), "argv": cmd.argv, "env": cmd.env, "cwd": cmd.cwd,
                             "log": log, "sync": sync})
            pkg_root = str(Path(__file__).resolve().parent.parent.parent)
            env = dict(cmd.env)
            env["PYTHONPATH"] = pkg_root + (os.pathsep + os.environ["PYTHONPATH"] if os.environ.get("PYTHONPATH") else "")
            ok = self._detach(python_argv("cornerplay.session", str(job)), env, "", g.key + ".session")
        else:
            ok = self._detach(cmd.argv, cmd.env, cmd.cwd, g.key)
        self._launch_state(g.key, "ok" if ok else "fail")
        if not ok and getattr(self, "_ws_return", ""):
            from .. import hypr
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
                    if settings.get("launchers_hide"):
                        from .. import launcherhide
                        self._bg(lambda: launcherhide.clear_stream(launcherhide.LAUNCHERS["steam"]))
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
        from .. import padkeys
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
        from .. import padkeys, kbdmouse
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
            from .. import focus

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
            from .. import freeze
            fr = self._freezer = freeze.Freezer(
                on_frozen=lambda k: self._worker_toast.emit(
                    _t("Paused while you are away:") + " " + ((self._playing.get(k) or {}).get("title") or k)))
        fr.set_games(want)

    def _focus_started(self, undo):
        if self._focus is None or not self._now_playing():  # the game closed meanwhile
            from .. import focus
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
        from .. import hudlevels
        if hudlevels.set_level(name):
            self.hudLevelChanged.emit()

    @Slot()
    def takeScreenshot(self):
        """Guide + X: the screen now, into ~/Pictures/Screenshots named after the game being played,
        so the game's page and the Screenshots page show it (screenshots.py matches it by time)."""
        if self.demo:
            return
        from .. import screenshots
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
        from .. import clips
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

    def _steam_proton_name(self, g):
        from .. import steamcompat
        root = self.stores["steam"].root() if "steam" in self.stores else None
        try:
            return steamcompat.current(str(root), g.id) if root else ""
        except Exception:  # noqa: BLE001 - only a label for the coach
            return ""

    @Slot("QVariant", result="QVariantList")
    def frameCaps(self, current=None):
        """The frame caps to offer for the screen in front (framecaps.py), lowest first, keeping
        the one already chosen."""
        from .. import framecaps
        return framecaps.caps(current)

    def _ws_fallback(self):
        """A minute after a start: no game running (it closed at once, or never opened its window)
        means the empty workspace is of no use: back to where you were."""
        if getattr(self, "_ws_return", "") and not self._now_playing():
            from .. import hypr
            back, self._ws_return = self._ws_return, ""
            self._sys_pool.submit(lambda: hypr.focus_workspace(back))

    def _focus_stop(self):
        QTimer.singleShot(5000, self._check_goals)  # the session is in the log by then
        back, self._ws_return = getattr(self, "_ws_return", ""), ""
        if back:  # the workspace you were on before the game (game_workspace)
            from .. import hypr
            self._sys_pool.submit(lambda: hypr.focus_workspace(back))
        undo, self._focus = self._focus or {}, None
        from .. import focus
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
        from ..osinfo import pid_alive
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
                    if done_game.store == "steam":  # Steam's own choice for it (steamcompat.py)
                        proton_used = self._steam_proton_name(done_game) or "Steam's default"
                    from .. import abtest as _ab
                    testing = _ab.proton_now(done_game.key) is not None

                    from .. import slowdown as _slow
                    setup = _slow.setup_of(self._options_for(done_game))

                    def rec(gg=done_game, s0=started, s1=ended, pr=proton_used, testing=testing, setup=setup):
                        entry = perf.record(gg.key, gg.store, gg.id, s0, s1, os.path.basename(pr.rstrip("/")) or "UMU-Proton", setup)
                        if not testing:
                            return self._slowdown_notice(gg) if entry else None
                        from .. import abtest
                        t = abtest.record(gg.key, entry)
                        return lambda: self._ab_next(gg, t)
                    self._bg(rec)
                if done_game and self._shares_saves(done_game):
                    self._bg(lambda gg=done_game: (savebackup.share(gg, _appid(gg)), None)[1])
                if done_game:
                    self._after_steps(done_game)
                if done_game and done_game.store != "steam" and settings.get("shader_warmup"):
                    from .. import shaders  # it just built its shaders with this driver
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

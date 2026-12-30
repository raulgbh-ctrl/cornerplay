"""Proton and Steam: Proton versions (GE, CachyOS), a game's options, the CPU scheduler, the GPU
and audio output, Steam's Proton and Steam Input per game, and games added to Steam.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time

from PySide6.QtCore import (QUrl,
                            Property, Signal, Slot)



from ..net import why
from .. import steamcompat, steaminput, proton, runner, steamgames, steamshortcut
from ..config import game_options, settings, write_json
from ..appcore import (LIBRARY_CACHE, _t)


class ProtonMixin:

    # --- gaming CPU scheduler (scx.py) -----------------------------------------------------------
    schedulerAvailable = Property(bool, lambda s: __import__("cornerplay.scx", fromlist=["available"]).available(), constant=True)

    @Slot(result="QVariantList")
    def screenModes(self):
        """For a game's Options > Screen while playing: the modes of the screen in front."""
        from .. import screenmode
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
        from .. import scx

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
        from .. import gpu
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
        from .. import audioout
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
        if name == "hdr_desktop" and key.startswith("steam:"):
            self._steam_hdr(key, value is True)
        if name == "steam_wrap" and key.startswith("steam:"):
            self._steam_wrap(key, value is True)

    def _steam_wrap(self, key, on):
        """Cornerplay's options for a Steam game: Cornerplay goes into its launch options in Steam
        as a wrapper (steamwrap.py), or comes out again. Closes Steam meanwhile."""
        from .. import steamwrap
        g, path = self._steam_localconfig(key)
        if not path:
            return
        try:
            exe = steamwrap.command() if on else ""
        except RuntimeError as e:
            game_options.set(key, "steam_wrap", None)
            self._touch(key)
            self.toast.emit(str(e))
            return

        def fn():
            steamwrap.set_wrap(path, g.id, on, exe)
            return (_t("%1 now starts through Cornerplay: its options here apply in Steam too").replace("%1", g.title) if on
                    else _t("%1 starts straight from Steam again").replace("%1", g.title))
        self._steam_job(fn, _t("Setting up %1 in Steam…").replace("%1", g.title))

    def _steam_hdr(self, key, on):
        """HDR while playing for a Steam game: Steam starts it, so the switches that let it draw in
        HDR go in its launch options in Steam (steamhdr.py). Closes Steam meanwhile."""
        from .. import steamhdr
        from ..config import DATA_DIR, read_json
        g, path = self._steam_localconfig(key)
        if not path:
            return
        record = DATA_DIR / "steam_hdr.json"

        def fn():
            mine = dict(read_json(record, {}) or {})
            ours = steamhdr.set_hdr(path, g.id, on, mine.get(g.id))
            if ours:
                mine[g.id] = ours
            else:
                mine.pop(g.id, None)
            write_json(record, mine)
            return (f"{g.title} can now draw in HDR (its launch options in Steam)" if on
                    else f"{g.title}'s launch options in Steam are back as they were")
        self._steam_job(fn, f"Setting HDR for {g.title} in Steam…")

    _proton_found = (-1e9, [])   # when the disk was last searched, and what it had

    def _protons(self):
        """runner.proton_versions(), looked up again after a minute, in the background: it reads a few
        dozen folders, a game's page asks each time it opens, and a disk that was asleep held it up for
        3 seconds. Only the very first look can be waited for (_look_for_protons at start), and the
        one after installing a Proton."""
        when, found = self._proton_found
        if not found:
            found = runner.proton_versions()
            self._proton_found = (time.monotonic(), found)
        elif time.monotonic() - when > 60:
            self._look_for_protons()
        return list(found)

    def _look_for_protons(self):
        self._proton_found = (time.monotonic(), self._proton_found[1])  # one look at a time

        def work():
            found = runner.proton_versions()

            def done():
                changed = found != self._proton_found[1]
                self._proton_found = (time.monotonic(), found)
                if changed:
                    self.protonsChanged.emit()
            return done
        self._bg(work)

    def _protons_moved(self):
        self._proton_found = (-1e9, [])
        self.protonsChanged.emit()

    def _proton_versions(self):
        versions = self._protons()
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
                return lambda msg=f"Could not check: {why(e)}": self._set_cachy(error=msg)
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
                self._protons_moved()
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
                return lambda msg=f"Could not check: {why(e)}": self._set_ge(error=msg)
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
                self._protons_moved()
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
        if steamshortcut.steam_running() and steamshortcut.game_running():
            self.toast.emit(steamshortcut.GAME_RUNNING)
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

    @Slot(result=bool)
    def steamGuideClash(self):
        """True when Steam also reacts to the Guide button (Steam > Settings > Controller > "Guide
        button focuses Steam", on by default): in TV mode one press then opens Cornerplay's menu and
        Big Picture. Steam writes Controller_CheckGuideButton "0" to the account's localconfig.vdf
        only once it is turned off, so a missing key means on. False when Steam is not set up."""
        path = self.stores["steam"].localconfig()
        if not path or not os.path.isfile(path):
            return False
        from .. import vdf
        try:
            data = vdf.load(path)
        except Exception:
            return False

        def find(d):
            for k, v in d.items():
                if k.lower() == "controller_checkguidebutton":
                    return v
                if isinstance(v, dict):
                    hit = find(v)
                    if hit is not None:
                        return hit
            return None
        return str(find(data) or "1") != "0"

    @Slot()
    def openSteamControllerSettings(self):
        """Steam's Settings > Controller page, where its Guide button switch is."""
        self.openUrl("steam://open/settings/controller")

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
        self._look_for_protons()

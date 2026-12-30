"""How games run: the Proton A/B test, will it run on this PC, what changed on the system, btrfs
compression.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

from PySide6.QtCore import (QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication

import shlex


from .. import pkgs, perf, host, problems, storage, protondb, runner
from .. import __version__
from ..config import CACHE_DIR, LOG_DIR, game_options, settings
from ..runner import StoreError
from ..appcore import (_t, _short_date, _appid, _can_notify, _desktop_notify)


class RunningMixin:

    # --- Proton A/B test (abtest.py) --------------------------------------------------
    abChanged = Signal(str)

    @Slot(str, result="QVariantMap")
    def abTest(self, key):
        from .. import abtest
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
        from .. import abtest
        mine = game_options.get(key).get("proton") or settings.get("proton") or ""
        if other == mine:
            self.toast.emit("Pick a different Proton version to compare with")
            return
        abtest.start(key, mine, other, minutes)
        self.abChanged.emit(key)
        self.toast.emit(f"Proton test: play {g.title} for {minutes} minutes, then quit. Then once more, on the other version.")

    @Slot(str)
    def abStop(self, key):
        from .. import abtest
        abtest.stop(key)
        self.abChanged.emit(key)

    @Slot(str, str)
    def abKeep(self, key, proton):
        from .. import abtest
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
        from .. import abtest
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

    @Slot(str, result="QVariantList")
    def perfTips(self, key):
        """A game's page: the performance coach's suggestions from its recorded sessions (coach.py)."""
        from .. import coach
        g = self.model.find(key)
        # Steam's games: Steam runs them, so Cornerplay records nothing, unless Steam starts the
        # game through Cornerplay (steamwrap.py)
        if not g or (g.store == "steam" and game_options.get(g.key).get("steam_wrap") is not True):
            return []
        runs = (perf.read_json(perf.STORE, {}) or {}).get(key) or []
        if not runs:
            return []   # nothing recorded: nothing to go by
        from .. import framecaps
        tips = coach.advise(runs, self._options_for(g), self._protons(), settings.get("proton") or "",
                            framecaps.caps())
        slow = self._slowdown_tip(g, runs)
        if slow:  # it runs worse than it did: that comes first
            tips = [slow] + [t for t in tips if t["id"] != "proton" or slow["action"] is None]
        return [dict(t, title=_t(t["title"]), detail=_t(t["detail"])) for t in tips]

    # --- a game that got slower (slowdown.py) ---------------------------------------------
    def _slowdown(self, runs):
        from .. import slowdown, syschanges

        def between(t0, t1):
            return syschanges.groups([c for c in syschanges.changes_since(t0) if c["when"] <= t1])
        return slowdown.find(runs, between)

    def _slowdown_tip(self, g, runs=None):
        """The coach's first tip when a game runs worse than it did, or None."""
        from .. import coach
        if runs is None:
            runs = (perf.read_json(perf.STORE, {}) or {}).get(g.key) or []
        f = self._slowdown(runs)
        if not f:
            return None
        when = time.strftime("%-d %b", time.localtime(f["since"]))
        title = (f"{f['pct']}% slower since {when}" if f["pct"] >= 10
                 else f"Choppier since {when} (1% low {f['lowPct']}% lower)")
        numbers = f"It averaged {f['before']} fps before and {f['after']} fps in the {f['sessions']} sessions since"
        action = None
        if f["cause"] == "proton":
            # back to the Proton it ran well on: the default again, or that version for this game
            default = coach._name(settings.get("proton") or "")
            value = "default" if f["fromProton"] == default else coach._value_of(f["fromProton"], self._protons())
            detail = f"{numbers}, when it moved from {f['fromProton']} to {f['toProton']}."
            if value:
                action = {"kind": "option", "name": "proton", "value": value, "label": f"Go back to {f['fromProton']}"}
        elif f["cause"] == "system":
            names = ", ".join(f"{c['name']} {c['old']} \u2192 {c['new']}" if c["old"] and c["new"] else c["name"]
                              for c in f["changes"][:3])
            detail = f"{numbers}. These were updated in between: {names}."
            action = {"kind": "changes", "label": "What changed", "since": f["lastGood"]}
        else:
            detail = f"{numbers}. Nothing on the system or its Proton changed in between, so an update of the game itself is the likely reason."
        return {"id": "slower", "title": title, "detail": detail, "action": action}

    def _slowdown_notice(self, g):
        """After a recorded session: a toast the first time a slowdown is found (once per slowdown)."""
        from ..config import DATA_DIR, read_json, write_json
        runs = (perf.read_json(perf.STORE, {}) or {}).get(g.key) or []
        f = self._slowdown(runs)
        if not f:
            return None
        path = DATA_DIR / "slowdowns.json"
        seen = read_json(path, {}) or {}
        if seen.get(g.key) == f["since"]:
            return None
        seen[g.key] = f["since"]
        write_json(path, seen)
        what = f"{f['pct']}% slower" if f["pct"] >= 10 else "choppier"
        return lambda: self.toast.emit(f"{g.title} runs {what} than it did: its page says why")

    @Slot(str, "QVariantMap")
    def applyTip(self, key, action):
        """A coach suggestion's button: a game option, or a Proton comparison."""
        kind = (action or {}).get("kind")
        if kind == "option" and action.get("name") in ("fps_cap", "proton"):
            self.setGameOption(key, action["name"], action["value"])
            g = self.model.find(key)
            self.toast.emit(f"{action.get('label', 'Done')} for {g.title if g else 'this game'}: it applies the next time it starts")
        elif kind == "abtest":
            self.abStart(key, action.get("value", ""), 10)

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
            from .. import compat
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
                from .. import pdbreports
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
        from .. import gamesync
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

    @Slot(str, result=bool)
    def usesDenuvo(self, key):
        """Asked before a Proton change: Denuvo may count it as a new PC (compat cache only)."""
        from .. import compat
        g = self.model.find(key)
        appid = _appid(g) if g else ""
        return bool(appid) and compat.denuvo(appid)

    @Slot(str, str, bool)
    def setTweak(self, key, tweak_id, on):
        """Turn one of compat.TWEAKS on or off for a game (its Proton version or environment)."""
        from .. import compat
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

    def _options_for(self, g):
        # Battle.net games all run through the one launcher prefix, so they share its options.
        own = game_options.get(g.key)
        direct = g.store == "battlenet" and own.get("bnet_direct") and self.stores["battlenet"].direct_exe(g)
        # ...except one started without Battle.net (WoW): it runs on its own, with its own options
        opts = game_options.get("battlenet:battlenet-app") if g.store == "battlenet" and not direct else own
        from .. import abtest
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
        return self.whatChangedSince(key, 0.0)

    @Slot(str, float, result="QVariantMap")
    def whatChangedSince(self, key, since_t):
        """Updates since the game last ran, or since since_t (a slowdown: its last good session)."""
        from .. import syschanges
        g = self.model.find(key)
        if not g:
            return {}
        last = since_t or float(self.model.group_value(self.model.group_of(key) or [g], "lastPlayed") or 0)
        since = last or time.time() - 30 * 86400
        gs = syschanges.groups(syschanges.changes_since(since))
        snap = syschanges.snapshot_before(min((x["when"] for x in gs), default=time.time())) if gs else {}
        for x in gs:
            x["whenText"] = time.strftime("%d %b", time.localtime(x["when"]))
        return {"since": time.strftime("%d %b", time.localtime(since)) if last else "", "ranWell": bool(since_t),
                "groups": gs[:12], "more": max(0, len(gs) - 12),
                "snapshot": dict(snap, whenText=time.strftime("%d %b %H:%M", time.localtime(snap["when"]))) if snap else {},
                "bootMenu": syschanges.boot_menu_lists_snapshots(),
                "tool": "btrfs-assistant" if shutil.which("btrfs-assistant") else "timeshift" if shutil.which("timeshift") else "",
                "pacman": bool(shutil.which("pacman"))}

    @Slot("QVariantList")
    def undoSystemUpdate(self, pkgs):
        """Put these packages back to the version before their last update (pacman's cache)."""
        from .. import syschanges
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
            from .. import logreader, report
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
        from .. import logreader, toastsi18n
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
            from .. import steps
            self._bg(lambda: (steps.after(g.key, text), None)[1])

    @Slot(str, str)
    def addStepPreset(self, key, preset):
        """Options > Before and after: add one of steps.PRESETS to the game's commands."""
        from .. import steps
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
        if store.external_installs:
            self._detach(cmd.argv, cmd.env, cmd.cwd, key)
            self.toast.emit(f"{store.name} is checking the files of {g.title}")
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
        from .. import compress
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
        from .. import compress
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

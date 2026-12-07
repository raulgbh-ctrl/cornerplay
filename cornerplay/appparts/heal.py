"""Fix it for me (healing.py): the problem box's button walks a game through the fixes that suit
what went wrong, starting it again after each one, and keeps the first that works."""
import re
import time

from PySide6.QtCore import QTimer, Signal, Slot

from .. import healing, runner
from ..config import game_options, settings
from ..runner import StoreError
from ..stores.base import Command
from ..appcore import _t


class HealMixin:
    healChanged = Signal(str)   # key: a game's Fix it for me started, moved on or ended
    _heal = {}                  # key -> {"found", "steps", "at", "orig", "tried", "started"}
    _found = {}                 # key -> the last diagnosis (problems.explain), for Fix it for me

    @Slot(str, result=bool)
    def canHeal(self, key):
        g = self.model.find(key)
        return bool(g and not self.demo and g.installed and healing.can_heal(g.store, g.extra.get("platform", ""))
                    and self._heal_steps(g, self._found.get(key, {})))

    @Slot(str, result="QVariantMap")
    def healState(self, key):
        h = self._heal.get(key)
        if not h:
            return {}
        step = h["steps"][h["at"]] if 0 <= h["at"] < len(h["steps"]) else {}
        return {"at": h["at"] + 1, "of": len(h["steps"]), "label": _t(step.get("label", ""))}

    def _heal_steps(self, g, found):
        return healing.ladder(found, game_options.get(g.key), runner.proton_versions(), g.store, healing.load_learned(),
                              settings.get("proton") or "")

    @Slot(str)
    def healStart(self, key):
        g = self.model.find(key)
        if not g or key in self._heal or not self.canHeal(key):
            return
        found = self._found.get(key, {})
        opts = game_options.get(key)
        self._heal[key] = {"found": found, "steps": self._heal_steps(g, found), "at": -1, "tried": [],
                           "orig": {"proton": opts.get("proton"), "env": opts.get("env", "")}}
        self._heal_next(key)

    @Slot(str)
    def healStop(self, key):
        """Stop trying: the options go back to how they were before the first step."""
        h = self._heal.pop(key, None)
        if h:
            self._heal_restore(key, h["orig"])
            self.toast.emit(_t("Stopped trying fixes for %1; its settings are back as they were").replace("%1", self._title(key)))
            self.healChanged.emit(key)

    def _title(self, key):
        g = self.model.find(key)
        return g.title if g else key

    def _heal_restore(self, key, opts):
        for k in ("proton", "env"):
            if opts.get(k) in (None, ""):
                game_options.set(key, k, "")
            else:
                game_options.set(key, k, opts[k])
        self._touch(key)

    def _heal_next(self, key):
        h = self._heal.get(key)
        g = self.model.find(key)
        if not h or not g:
            return
        h["at"] += 1
        if h["at"] >= len(h["steps"]):
            return self._heal_gave_up(key)
        step = h["steps"][h["at"]]
        self._heal_restore(key, healing.applied(h["orig"], step))
        self.healChanged.emit(key)
        self.toast.emit(_t("Fix %1 of %2 for %3: %4").replace("%1", str(h["at"] + 1)).replace("%2", str(len(h["steps"])))
                        .replace("%3", g.title).replace("%4", _t(step["label"])))
        if step["kind"] == "winetricks":
            try:
                with runner.using(self._options_for(g)):
                    kind, run = runner.compat()
                    env = runner.wine_env(g.store, g.id)
            except StoreError:
                return QTimer.singleShot(0, lambda: self._heal_failed(key))
            if kind != "umu" or not re.fullmatch(r"[a-z0-9_]+", step["value"]):
                return QTimer.singleShot(0, lambda: self._heal_failed(key))
            self._start_job(g, "fix", Command([run, "winetricks", "-q", step["value"]], env))
        elif step["kind"] == "repair":
            self.verifyGame(key)
            if key not in self.procs and not any(q[0].key == key for q in self._queue):
                QTimer.singleShot(0, lambda: self._heal_failed(key))
        else:
            self._heal_launch(key)

    def _heal_launch(self, key):
        h = self._heal.get(key)
        if not h:
            return
        h["started"] = time.time()
        self._play(key, "download")
        started = h["started"]
        QTimer.singleShot(healing.OK_AFTER_S * 1000, lambda: self._heal_check(key, started))

    def _heal_check(self, key, started):
        """OK_AFTER_S after a start: still running means this step fixed it."""
        h = self._heal.get(key)
        if h and h.get("started") == started and key in self._playing:
            self._heal_worked(key)

    def _heal_job(self, g, kind, code):
        """An install or repair a step started has finished (installs._job_done)."""
        h = self._heal.get(g.key)
        if not h or kind not in ("fix", "verify") or not (0 <= h["at"] < len(h["steps"])):
            return
        if h["steps"][h["at"]]["kind"] not in ("winetricks", "repair"):
            return
        if code == 0:
            self._heal_launch(g.key)
        else:
            self._heal_failed(g.key)

    def _heal_after(self, key, ran):
        """A session ended (system._after_session). True when Fix it for me takes it from here."""
        h = self._heal.get(key)
        if not h or not h.get("started"):
            return False
        if ran > 25:
            self._heal_worked(key)  # ran a while before closing: not the quick crash any more
        else:
            self._heal_failed(key)
        return True

    def _heal_failed(self, key):
        h = self._heal.get(key)
        if not h:
            return
        step = h["steps"][h["at"]]
        h["tried"].append(step["label"])
        h["started"] = None
        healing.record(h["found"], step["id"], False)
        QTimer.singleShot(1500, lambda: self._heal_next(key))

    def _heal_worked(self, key):
        h = self._heal.pop(key, None)
        if not h:
            return
        step = h["steps"][h["at"]]
        healing.record(h["found"], step["id"], True)
        self.healChanged.emit(key)
        self.toast.emit(_t("Fixed: %1 runs with “%2”. Cornerplay keeps it (the game's Options can change it)")
                        .replace("%1", self._title(key)).replace("%2", _t(step["label"])))

    def _heal_gave_up(self, key):
        h = self._heal.pop(key, None)
        if not h:
            return
        self._heal_restore(key, h["orig"])
        self.healChanged.emit(key)
        tried = ", ".join(_t(t) for t in h["tried"]) or _t("nothing")
        self.launchProblem.emit(key, {
            "title": self._title(key), "cause": _t("None of the fixes worked"), "fix": "proton", "line": "", "gaveUp": True,
            "detail": _t("Tried: %1. Its settings are back as they were. ProtonDB and the game's log may say more.").replace("%1", tried)})

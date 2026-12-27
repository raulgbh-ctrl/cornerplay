"""The phone remote and game night (remote.py): the phone's buttons and pages, votes.

A part of app.AioLaunch (see appparts/__init__.py)."""

from PySide6.QtCore import (Qt, QUrl,
                            Property, Slot)
from PySide6.QtGui import QGuiApplication



from .. import couch
from ..config import settings
from ..appcore import (_t, _covers, _appid)
from .signals import SharedSignals


class RemoteMixin:

    def _remote_apply(self):
        """Start or stop the phone remote's server to match the setting."""
        from .. import remote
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
        from .. import remote
        if not self._remote:
            return {"on": False, "error": self._remote_error}
        url = self._remote.url
        link = f"{url}?c={self._remote.code}"
        svg = remote.qr_svg(link)
        return {"on": True, "url": url, "code": self._remote.code, "link": link, "error": "", "phones": len(remote.phones()),
                "qr": ("data:image/svg+xml;utf8," + QUrl.toPercentEncoding(svg).data().decode()) if svg else ""}

    remoteInfo = Property("QVariantMap", _remote_info, notify=SharedSignals.remoteChanged)

    @Slot()
    def forgetPhones(self):
        """Every paired phone has to type the code again."""
        from .. import remote
        remote.forget_phones()
        if self._remote:
            self._remote.new_code()
        self.remoteChanged.emit()
        self.toast.emit("Paired phones forgotten: they need the code again")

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
        from .. import webui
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
            games.append({"playtime": int(m.group_value(grp, "playtime") or 0),
                          "lastPlayed": int(m.group_value(grp, "lastPlayed") or 0),
                          "key": g.key, "title": g.title, "store": store.name if store else g.store,
                          "cover": (_covers(g) or [""])[0], "installed": any(x.installed for x in grp),
                          "update": bool(g.extra.get("update")), "job": job.get("kind", ""),
                          "progress": float(job.get("progress", 0) or 0), "tonight": g.key in night,
                          "canInstall": store is not None and not g.installed and not store.external_installs})
        games.sort(key=lambda x: x["title"].lower())
        import shutil
        try:
            du = shutil.disk_usage(settings.games_dir if settings.games_dir.exists() else settings.games_dir.parent)
            free = {"free": du.free, "total": du.total}
        except OSError:
            free = {}
        return {"games": games, "downloads": self.jobList(), "playing": [p.get("title", "") for p in self._now_playing()],
                "disk": free}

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

    gameNightInfo = Property("QVariantMap", lambda s: s._gamenight_for(), notify=SharedSignals.gameNightChanged)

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

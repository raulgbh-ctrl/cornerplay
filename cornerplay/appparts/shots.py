"""Screenshots: a game's own, and the Screenshots page.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time
from pathlib import Path

from PySide6.QtCore import (QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices



from .. import details, playtime
from ..config import settings
from ..appcore import (_short_date)
from .signals import SharedSignals


class ScreenshotsMixin:

    # --- your screenshots of a game (screenshots.py) ------------------------------------
    screenshotsReady = Signal(str, "QVariantList")  # key, [{"thumb", "full", "path", "time", "source"}]

    @Slot(str)
    def loadScreenshots(self, key):
        group = self.model.group_of(key) or ([self.model.find(key)] if self.model.find(key) else [])
        if not group or self.demo:
            return
        keys = {g.key for g in group}
        steam = next((g for g in group if g.store == "steam"), None)
        st = self.stores.get("steam")

        def work():
            from .. import screenshots
            steam_dir = None
            if steam and st:
                try:
                    sid = settings.get("steam_id").strip() or st._recent_user()[0]
                    steam_dir = screenshots.steam_folder(st.root(), int(sid) - 76561197960265728, steam.id)
                except (TypeError, ValueError):
                    steam_dir = None
            rows = screenshots.for_game(keys, playtime.sessions(), steam_dir)
            out = [{"thumb": QUrl.fromLocalFile(r["path"]).toString(), "full": QUrl.fromLocalFile(r["path"]).toString(),
                    "path": r["path"], "time": r["time"], "source": r["source"]} for r in rows]
            return lambda: self.screenshotsReady.emit(key, out)
        self._bg(work)

    # --- the Screenshots page: every game's screenshots, newest game first --------------
    allScreenshotsReady = Signal("QVariantList")

    @Slot()
    def loadAllScreenshots(self):
        if self.demo:  # the sample library has no screenshots of yours: the stores' stand in
            out, t = [], time.time()
            for i, group in enumerate(self.model.groups[:6]):
                g = self.model.rep(group)
                d = details.cached(g.key) or {}
                shots = [{"thumb": s.get("thumb", ""), "full": s.get("full", ""), "path": "", "time": t - i * 86400 - j * 600,
                          "when": _short_date(t - i * 86400)} for j, s in enumerate(d.get("screenshots") or [])][:8]
                if shots:
                    out.append({"key": g.key, "title": g.title, "count": len(shots), "when": shots[0]["when"], "shots": shots})
            QTimer.singleShot(300, lambda: self.allScreenshotsReady.emit(out))
            return
        st = self.stores.get("steam")
        titles = {}
        for group in self.model.groups:
            for c in group:
                titles[c.key] = self.model.rep(group).title

        def work():
            from .. import screenshots
            remote = None
            if st:
                try:
                    sid = settings.get("steam_id").strip() or st._recent_user()[0]
                    remote = Path(st.root()) / "userdata" / str(int(sid) - 76561197960265728) / "760" / "remote"
                except (TypeError, ValueError, OSError):
                    remote = None
            rows = screenshots.library(playtime.sessions(), remote, lambda k: titles.get(k, ""))
            out = [{"key": g["key"], "title": g["title"], "count": g["count"], "when": _short_date(g["latest"], True),
                    "shots": [{"thumb": QUrl.fromLocalFile(r["path"]).toString(), "full": QUrl.fromLocalFile(r["path"]).toString(),
                               "path": r["path"], "time": r["time"], "when": _short_date(r["time"])} for r in g["shots"]]}
                   for g in rows]
            return lambda: self.allScreenshotsReady.emit(out)
        self._bg(work)

    @Slot(str)
    def showInFolder(self, path):
        """The folder a screenshot is in (the file manager selects it where it can)."""
        if not path or not os.path.isfile(path):
            return
        from PySide6.QtDBus import QDBusConnection, QDBusMessage
        msg = QDBusMessage.createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1",
                                            "org.freedesktop.FileManager1", "ShowItems")
        msg.setArguments([[QUrl.fromLocalFile(path).toString()], ""])
        reply = QDBusConnection.sessionBus().call(msg, timeout=3000)
        if reply.type() == QDBusMessage.ErrorMessage:
            QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path)))

    sidebarShelves = Property("QVariantList", lambda s: s._once_per_change("shelves", s._sidebar_shelves), notify=SharedSignals.storesChanged)

    # Mood, from a game's genres (details.py); a game with no genres known yet is in both.
    MOODS = {"relaxing": {"Casual", "Simulation", "Puzzle", "Adventure", "Farming Sim", "Strategy", "Indie", "Family",
                          "Point & Click", "Visual Novel", "Building", "Board Game", "Life Sim", "Exploration"},
             "intense": {"Action", "Shooter", "Fighting", "Racing", "Sports", "Survival", "Horror", "Hack and Slash",
                         "Roguelike", "Roguelite", "Battle Royale", "Platformer", "Bullet Hell", "Souls-like"}}

    hiddenCount = Property(int, lambda s: s._once_per_change("hidden", s._hidden_count), notify=SharedSignals.storesChanged)

    DLC_TTL = 30 * 60  # a game's DLC list is asked for again after half an hour (or after a DLC install)

    DLC_WATCH = 40          # games checked for new DLC in the background, the ones you care about most
    DLC_RECHECK = 86400     # each at most once a day

    _dlc_pending = {}  # copy key -> DLC ids still to install after the running/queued one

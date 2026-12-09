"""Games added by hand, imported from other launchers or from a folder, and save backups.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time

from PySide6.QtCore import (QDate, QLocale, QUrl,
                            Signal, Slot)
from PySide6.QtGui import QDesktopServices



from .. import savebackup, importer, storage, epicfree, shelves
from ..config import settings
from ..runner import StoreError
from ..stores import custom as custom_games
from ..appcore import (_t, _short_date, _appid)


class LibraryMixin:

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
        from .. import drives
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
            from .. import toastsi18n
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
        from ..stores import custom
        have = {e.get("args") for e in custom.entries()}
        return sum(1 for g in importer.lutris_games() if importer.lutris_command(g)[1] not in have)

    @Slot()
    def importLutris(self):
        """Lutris's installed games, as games that start through Lutris (added once each)."""
        from ..stores import custom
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
        from ..stores import custom
        have = {e.get("args") for e in custom.entries()}
        return sum(1 for g in importer.bottles_games() if importer.bottles_command(g)[1] not in have)

    @Slot()
    def importBottles(self):
        """Bottles' programs, as games that start through bottles-cli (added once each)."""
        from ..stores import custom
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

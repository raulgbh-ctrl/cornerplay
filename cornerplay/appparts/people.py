"""People: profiles and sync, family limits, favourites, collections, smart lists, your year as a
video, monthly challenges, friends.

A part of app.AioLaunch (see appparts/__init__.py)."""
import os
import time

from PySide6.QtCore import (QTimer, QUrl,
                            Property, Signal, Slot)
from PySide6.QtGui import QDesktopServices, QGuiApplication



from .. import family
from .. import patchnotes, couch, statsdata, personal, details, shelves, playtime
from ..config import game_options, settings
from ..runner import StoreError
from ..appcore import (_t, _covers, _put_away, _PLUGINS, _FAMILY, _has_news, _appid, _cover, _can_notify, _desktop_notify, _refilter, LibraryProxy)
from .signals import SharedSignals


class PeopleMixin:

    # --- people and sync ------------------------------------------------------------
    profilesChanged = Signal()

    profiles = Property("QVariantList", lambda s: personal.profiles(), notify=profilesChanged)
    profile = Property(str, lambda s: personal.current(), notify=profilesChanged)

    def _personal_reloaded(self):
        self.model.played = playtime.load()
        self.model.generation += 1
        self._refilter_all()
        self.profilesChanged.emit()

    @Slot(str)
    def switchProfile(self, name):
        if name == personal.current():
            return
        if family.limited(personal.current()) and family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("switch", name)  # leaving a limited person takes the PIN
            return
        self._do_switch(name)

    def _do_switch(self, name):
        personal.switch(name)
        self._family_unlocked = False
        _FAMILY["only"] = family.rules(name)["only"]
        self._personal_reloaded()
        self.familyChanged.emit()
        self.toast.emit(f"Hi {name}: your favourites, collections and stats")

    # --- family limits (family.py) -----------------------------------------------------------
    pinNeeded = Signal(str, str)   # what for ("switch", "family"), and its argument (a person)
    familyChanged = Signal()
    _family_unlocked = False

    def _family_info(self):
        return {"people": [dict(family.rules(p), name=p, limited=family.limited(p)) for p in personal.profiles()],
                "hasPin": family.has_pin(), "unlocked": self._family_unlocked or not family.has_pin(),
                "limitedNow": family.limited(personal.current())}

    familyInfo = Property("QVariantMap", _family_info, notify=familyChanged)

    @Slot(str, str, str, result=bool)
    def enterPin(self, pin, what, arg):
        """The PIN typed for `what`: carries on with it when right."""
        if not family.pin_ok(pin):
            wait = family.pin_wait()
            self.toast.emit(_t("Too many wrong PINs: try again in %1 s").replace("%1", str(wait)) if wait
                            else _t("That PIN is not right"))
            return False
        self._family_unlocked = True
        self.familyChanged.emit()
        if what == "switch" and arg:
            self._do_switch(arg)
        return True

    @Slot(str, int, str, str)
    def setFamily(self, person, limit, bedtime, only):
        if family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("family", person)
            return
        family.set_rules(person, limit, bedtime, only)
        _FAMILY["only"] = family.rules(personal.current())["only"]
        self._refilter_all()
        self.familyChanged.emit()

    @Slot(str, result=bool)
    def setFamilyPin(self, pin):
        """A new PIN ("" removes it); needs the old one first (enterPin) when there is one."""
        if family.has_pin() and not self._family_unlocked:
            self.pinNeeded.emit("family", "")
            return False
        if pin and (not pin.isdigit() or len(pin) < 4):
            self.toast.emit(_t("A PIN is 4 or more digits"))
            return False
        family.set_pin(pin)
        self._family_unlocked = False
        self.familyChanged.emit()
        self.toast.emit(_t("PIN saved") if pin else _t("PIN removed"))
        return True

    def _family_running(self):
        return [v.get("since", 0) for v in list(self._playing.values()) + list(self._steam_playing.values())]

    def _family_block(self):
        """Why the current person may not start a game now ("" when they may)."""
        who = personal.current()
        if not family.limited(who):
            return ""
        why = family.blocked(who, playtime.sessions(), running_since=self._family_running())
        return {"bedtime": _t("It is past bedtime: games are done for today"),
                "limit": _t("Today's play time is used up")}.get(why, "")

    def _check_family(self):
        """While a limited person plays: a warning five minutes before, then the games close."""
        who = personal.current()
        if not self._now_playing() or not family.limited(who):
            self._family_warned = False
            return
        left = family.minutes_left(who, playtime.sessions(), running_since=self._family_running())
        if left is None:
            return
        if left <= 0:
            for p in list(self._now_playing()):
                self.quitGame(p["key"], False)
            msg = _t("Play time is over for today")
            self.toast.emit(msg)
            self._notify(_t("Family limits"), msg)
        elif left <= 5 and not getattr(self, "_family_warned", False):
            self._family_warned = True
            msg = _t("%1 minutes of play left: time to save").replace("%1", str(max(1, round(left))))
            self.toast.emit(msg)
            if _can_notify():
                _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "-u", "critical", _t("Family limits"), msg])

    @Slot(str, result=str)
    def addProfile(self, name):
        made = personal.add_profile(name)
        if made:
            self.profilesChanged.emit()
        return made

    @Slot(str)
    def removeProfile(self, name):
        if personal.remove_profile(name):
            self._personal_reloaded()

    def _sync_info(self):
        last = personal.last_sync()
        return {"dir": settings.get("sync_dir"), "error": last["error"], "busy": self._syncing,
                "when": time.strftime("%H:%M", time.localtime(last["t"])) if last["t"] else ""}
    syncState = Property("QVariantMap", _sync_info, notify=SharedSignals.syncChanged)

    @Slot(str)
    def setSyncDir(self, folder):
        folder = QUrl(folder).toLocalFile() if folder.startswith("file:") else folder.strip()
        settings.set("sync_dir", folder)
        self.syncChanged.emit()
        self.syncPersonal()

    @Slot()
    def syncPersonal(self):
        if not settings.get("sync_dir") or self._syncing:
            return
        self._syncing = True
        self.syncChanged.emit()

        def work():
            err = personal.sync()

            def done():
                self._syncing = False
                self._personal_reloaded()
                self.storesChanged.emit()  # a game hidden on another PC
                self.syncChanged.emit()
                if err:
                    self.toast.emit(f"Sync: {err}")
            return done
        self._bg(work)

    def _personal_changed(self):
        """A local change (star, collection, note...): sync it out a few seconds later."""
        if settings.get("sync_dir"):
            if not hasattr(self, "_sync_soon"):
                self._sync_soon = QTimer(self, singleShot=True, interval=4000)
                self._sync_soon.timeout.connect(self.syncPersonal)
            self._after.emit(self._sync_soon.start)  # from any thread, onto the UI thread

    # --- favourites and collections ---------------------------------------
    collectionsChanged = Signal()

    def _refilter_all(self, key=None):
        self.proxy.refilter()
        self.tvProxy.refilter()
        self.tvAllProxy.refilter()
        self.model.touch(key)
        self.collectionsChanged.emit()
        self.storesChanged.emit()  # the sidebar's counts
        if key:
            self.gameChanged.emit(key)

    collections = Property("QVariantList", lambda s: shelves.names(), notify=collectionsChanged)

    @Slot(str, str, bool)
    def setInCollection(self, key, cid, on):
        """cid: "fav" for favourites, else a collection's name."""
        group = self.model.group_of(key)
        if not group:
            return
        shelves.set_member(group, cid, on)
        self._refilter_all(key)

    @Slot(str)
    def toggleFavourite(self, key):
        group = self.model.group_of(key)
        if not group:
            return
        on = not shelves.in_group(group, shelves.FAV)
        self.setInCollection(key, shelves.FAV, on)
        self.toast.emit(f"{group[0].title} added to Favourites" if on else f"{group[0].title} removed from Favourites")

    @Slot(str, result=str)
    def createCollection(self, name):
        made = shelves.create(name)
        if made:
            self.collectionsChanged.emit()
            self.storesChanged.emit()  # the sidebar lists collections (it showed a new, empty one only later)
        return made

    @Slot(str)
    def deleteCollection(self, name):
        shelves.delete(name)
        for proxy in (self.proxy, self.tvProxy):
            if proxy.shelf == "c:" + name:
                proxy.shelf = ""
        self._refilter_all()

    @Slot(result="QVariantList")
    def shelfRows(self):
        """The desktop's Shelves view: TV mode's shelves (Continue playing, your lists, Play
        together, ...) and your biggest genres, each with its first games."""
        m = self.model
        groups = [g for g in m.groups if not m.is_hidden(g)]
        tests = {
            "playing": lambda g: m.group_value(g, "lastPlayed") > 0,
            "s:playing": lambda g: shelves.meta(g, "status") == "playing",
            "fav": lambda g: shelves.in_group(g, shelves.FAV),
            "s:want": lambda g: shelves.meta(g, "status") == "want",
            "added": shelves.is_recent,
            "s:finished": lambda g: shelves.meta(g, "status") == "finished",
            "together": lambda g: any(couch.local(_appid(x)) for x in g),
            "away": _put_away,
        }
        genres = {}
        for grp in groups:
            for name in {x for g in grp for x in ((details.cached(g.key) or {}).get("genres") or [])}:
                genres[name] = genres.get(name, 0) + 1
        rows = []
        for shelf in self.shelfList():
            sid = shelf["id"]
            if not sid:
                continue
            test = tests.get(sid) or (lambda g, c=sid[2:]: shelves.in_group(g, c))
            rows.append((sid, shelf["name"], "", test))
        # Look > Home as rows: two more, near the top (installed games to start right away, and
        # the ones never started).
        if settings.get("look_shelves"):
            at = 1 if rows and rows[0][0] == "playing" else 0
            rows[at:at] = [("ready", _t("Ready to play"), "", lambda g: any(x.installed for x in g)),
                           ("unplayed", _t("Not played yet"), "",
                            lambda g: m.group_value(g, "lastPlayed") <= 0 and m.group_value(g, "playtime") <= 0)]
        for name, n in sorted(genres.items(), key=lambda kv: -kv[1])[:4]:
            if n >= 4:
                rows.append(("", name, "genre:" + name,
                             lambda g, name=name: any(name in ((details.cached(x.key) or {}).get("genres") or []) for x in g)))
        out = []
        for sid, name, tag, test in rows:
            hits = [g for g in groups if test(g)]
            if sid in ("playing", "together", "ready"):
                hits.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
            elif sid == "added":
                hits.sort(key=lambda g: -shelves.installed_at(g))
            else:
                hits.sort(key=lambda g: m.rep(g).title.lower())
            games = []
            for grp in hits[:24]:
                g = m.rep(grp)
                games.append({"key": g.key, "title": g.title, "covers": _covers(g), "installed": any(x.installed for x in grp)})
            if games:
                out.append({"id": sid, "tag": tag, "name": name, "count": len(hits), "games": games})
        return out

    def _home_shelves(self):
        """Every row TV mode's home can show, with its game count (0: empty right now), in the
        default order."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        out = []

        def add(sid, name, test):
            out.append({"id": sid, "name": name, "count": sum(1 for g in groups if test(g))})
        add("playing", _t("Continue playing"), lambda g: self.model.group_value(g, "lastPlayed") > 0)
        because = self._because()
        # One match looks random (a lone Terraria after Elden Ring): the row needs two, and says
        # what they share.
        if because and sum(1 for g in groups if self._because_has(g, because)) >= 2:
            why = " · ".join(sorted(because["genres"])[:2])
            add("because", _t("Because you played %1").replace("%1", because["title"]) + (f"  ·  {why}" if why else ""),
                lambda g: self._because_has(g, because))
        add("news", _t("News from your games"), _has_news)
        add("s:playing", _t("Playing"), lambda g: shelves.meta(g, "status") == "playing")
        add("fav", _t("Favourites"), lambda g: shelves.in_group(g, shelves.FAV))
        add("s:want", _t("Want to play"), lambda g: shelves.meta(g, "status") == "want")
        for c in shelves.names():
            add("c:" + c, c, lambda g, c=c: shelves.in_group(g, c))
        add("added", _t("Recently added"), shelves.is_recent)
        add("s:finished", _t("Finished"), lambda g: shelves.meta(g, "status") == "finished")
        add("together", _t("Play together"), lambda g: any(couch.local(_appid(x)) for x in g))
        add("away", _t("Put away"), _put_away)
        for ps in (_PLUGINS["host"].get("shelves") or []):
            def ptest(g, t=ps["test"]):
                try:
                    return bool(t(self._plugin_game(g)))
                except Exception:
                    return False
            add(ps["id"], ps["name"], ptest)
        # Each person's own order and choice of rows (personal.py: synced with their favourites).
        layout = personal.home_layout()
        order, off = layout.get("order") or [], set(layout.get("off") or [])
        rank = {sid: i for i, sid in enumerate(order)}
        default = {s["id"]: i for i, s in enumerate(out)}  # new rows (a new collection) go after the ordered ones
        out.sort(key=lambda s: rank.get(s["id"], len(order) + default[s["id"]]))
        for s in out:
            s["on"] = s["id"] not in off
        return out

    @Slot(result="QVariantList")
    def homeShelves(self):
        """TV mode's Edit Home: every row, in this person's order, on or off."""
        return self._home_shelves()

    @Slot("QVariantList", "QVariantList")
    def setHomeShelves(self, order, off):
        personal.set_home_layout([str(x) for x in order or []], [str(x) for x in off or []])
        self.collectionsChanged.emit()  # TV mode reloads its rows

    @Slot(result="QVariantList")
    def shelfList(self):
        """TV mode's home rows, in this person's order; empty and switched-off ones are left out.
        Every game is on the Library page (TvLibrary.qml), not here; Library is a home row only
        while there is no other row."""
        out = [{"id": s["id"], "name": s["name"], "count": s["count"]}
               for s in self._home_shelves() if s["on"] and s["count"]]
        if not out:
            out.append({"id": "", "name": _t("Library"),
                        "count": sum(1 for g in self.model.groups if not self.model.is_hidden(g))})
        # Two or more controllers: friends are on the sofa, so games to play together come first.
        pads = len(getattr(getattr(self, "gamepad", None), "_pads", None) or {})
        if pads >= 2:
            out.sort(key=lambda s: s["id"] != "together")
        return out

    @Slot()
    def refreshNews(self):
        """Patch notes for the 20 games played last, in the background (each at most every 6 h),
        for TV mode's "News from your games" row."""
        if self.demo or getattr(self, "_news_busy", False):
            return
        m = self.model
        groups = [g for g in m.groups if m.group_value(g, "lastPlayed") > 0]
        groups.sort(key=lambda g: -m.group_value(g, "lastPlayed"))
        ids = [a for a in dict.fromkeys(_appid(x) for grp in groups[:20] for x in grp) if a]
        if not ids:
            return
        self._news_busy = True

        def work():
            try:
                for a in ids:
                    patchnotes.get(a)
            finally:
                self._news_busy = False
            return lambda: self.collectionsChanged.emit()
        self._bg(work)

    def _sidebar_shelves(self):
        """Favourites and the collections, with counts, for the sidebar (shown even when empty)."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        out = [{"id": "fav", "name": _t("Favourites"),
                "count": sum(1 for g in groups if shelves.in_group(g, shelves.FAV))}]
        for c in shelves.names():
            out.append({"id": "c:" + c, "name": c, "count": sum(1 for g in groups if shelves.in_group(g, c))})
        return out

    def _sidebar_statuses(self):
        """Backlog statuses that have games, for the sidebar."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        counts = {}
        for g in groups:
            st = shelves.meta(g, "status")
            if st:
                counts[st] = counts.get(st, 0) + 1
        return [{"id": "s:" + sid, "name": _t(name), "count": counts[sid]} for sid, name in shelves.STATUSES if counts.get(sid)]

    sidebarStatuses = Property("QVariantList", lambda s: s._once_per_change("statuses", s._sidebar_statuses), notify=SharedSignals.storesChanged)

    # --- smart lists: a set of filters saved under a name, in the sidebar with a live count --------
    def _count_filter(self, f):
        p = LibraryProxy(self.model)
        p._store, p._installed, p._tags = f.get("store") or "", bool(f.get("installed")), list(f.get("tags") or [])
        _refilter(p)
        return p.rowCount()

    def _smart_lists(self):
        return [dict(f, count=self._count_filter(f)) for f in settings.get("smart_lists") or [] if f.get("name")]

    smartLists = Property("QVariantList", lambda s: s._once_per_change("smart", s._smart_lists), notify=SharedSignals.storesChanged)

    def _store_smart(self, lists):
        settings.set("smart_lists", lists)
        self._per_change.pop("smart", None)
        self.storesChanged.emit()

    @Slot(str, result=bool)
    def saveSmartList(self, name):
        """Save the library's current filters (store, installed only, filter chips) under a name."""
        name = (name or "").strip()[:40]
        f = {"name": name, "store": self.proxy.storeFilter, "installed": self.proxy.installedOnly,
             "tags": list(self.proxy.tags)}
        if not name or not (f["store"] or f["installed"] or f["tags"]):
            return False
        lists = [x for x in settings.get("smart_lists") or [] if x.get("name") != name] + [f]
        self._store_smart(lists)
        self.toast.emit(_t("Saved the list ") + name)
        return True

    @Slot(str)
    def removeSmartList(self, name):
        self._store_smart([x for x in settings.get("smart_lists") or [] if x.get("name") != name])

    @Slot(str, str)
    def renameSmartList(self, old, new):
        new = (new or "").strip()[:40]
        if not new:
            return
        self._store_smart([dict(x, name=new) if x.get("name") == old else x
                           for x in settings.get("smart_lists") or [] if x.get("name") != new or old == new])

    @Slot("QVariantList", str, str)
    def bulk(self, keys, action, arg=""):
        """One action for several games picked in the library (Ctrl / Shift + click)."""
        keys = [k for k in dict.fromkeys(keys or []) if self.model.find(k)]
        if not keys:
            return
        n = 0
        for k in keys:
            g = self.model.find(k)
            group = self.model.group_of(k) or [g]
            if action in ("fav", "unfav"):
                shelves.set_member(group, shelves.FAV, action == "fav")
            elif action == "collection" and arg:
                shelves.set_member(group, arg, True)
            elif action == "status":
                shelves.set_meta(group, "status", arg if arg in shelves.STATUS_NAMES else "")
            elif action in ("hide", "unhide"):
                for x in group:
                    game_options.set(x.key, "hidden", True if action == "hide" else (False if x.extra.get("steam_hidden") else None))
            elif action == "install":
                if g.installed or k in self.procs:
                    continue
                self.install(k)
            elif action == "update":
                if not (g.installed and g.extra.get("update")) or k in self.procs:
                    continue
                self.update(k)
            else:
                continue
            n += 1
        self._refilter_all()
        self.storesChanged.emit()
        for k in keys:
            self.gameChanged.emit(k)
        if action == "collection":
            self.toast.emit(_t("Games") + f": {n} \u2192 {arg}")
            return
        done = {"fav": "added to Favourites", "unfav": "removed from Favourites", "status": "marked",
                "hide": "hidden", "unhide": "back in the library", "install": "queued to install",
                "update": "queued to update"}.get(action, "")
        self.toast.emit(_t("Games") + f": {n} " + _t(done))

    @Slot(str)
    def openInPrism(self, key):
        """A Minecraft instance's window in Prism Launcher (mods, worlds, resource packs)."""
        g = self.model.find(key)
        if not g or g.store != "prism" or self.demo:
            return
        try:
            cmd = self.stores["prism"].open_instance(g)
        except StoreError as e:
            self.toast.emit(str(e))
            return
        self._detach(cmd.argv, cmd.env, cmd.cwd, g.key + ".prism")

    @Slot(str, str)
    def setStatus(self, key, status):
        group = self.model.group_of(key)
        if group:
            shelves.set_meta(group, "status", status if status in shelves.STATUS_NAMES else "")
            self._refilter_all(key)

    @Slot(str, int)
    def setRating(self, key, stars):
        group = self.model.group_of(key)
        if group:
            shelves.set_meta(group, "rating", max(0, min(5, int(stars))))
            self._refilter_all(key)

    @Slot(str, str)
    def setNote(self, key, text):
        group = self.model.group_of(key)
        if group and text.strip() != (shelves.meta(group, "note") or ""):
            shelves.set_meta(group, "note", text.strip()[:2000])
            self.gameChanged.emit(key)

    statusNames = Property("QVariantList", lambda s: [{"id": i, "name": _t(n)} for i, n in shelves.STATUSES], constant=True)

    @Slot(result="QVariantMap")
    def stats(self):
        """Play stats: totals, per store, most played, and the last weeks from Cornerplay's session log."""
        groups = [g for g in self.model.groups if not self.model.is_hidden(g)]
        rows = []
        for grp in groups:
            secs = self.model.group_value(grp, "playtime")
            rep_ = self.model.rep(grp)
            rows.append((secs, grp, rep_))
        played = [r for r in rows if r[0] > 0]
        per_store = {}
        for secs, grp, rep_ in played:
            name = self.stores[rep_.store].name
            per_store[name] = per_store.get(name, 0) + secs
        top = sorted(played, key=lambda r: -r[0])[:10]
        now = time.time()
        log = playtime.sessions()
        week = sum(e - s for _, s, e in log if e > now - 7 * 86400)
        month = sum(e - s for _, s, e in log if e > now - 30 * 86400)
        days = []  # hours per day, last 14 days (oldest first)
        for d in range(13, -1, -1):
            lo = now - (d + 1) * 86400
            hi = now - d * 86400
            days.append(round(sum(max(0, min(e, hi) - max(s, lo)) for _, s, e in log) / 3600, 2))
        statuses, by_id = {}, {}
        for grp in groups:
            st = shelves.meta(grp, "status")
            if st:
                statuses[shelves.STATUS_NAMES[st]] = statuses.get(shelves.STATUS_NAMES[st], 0) + 1
                by_id[st] = by_id.get(st, 0) + 1
        years = sorted(set(statsdata.years(log)) | {time.localtime(now).tm_year}, reverse=True)
        return {
            "weeks": statsdata.weekly(log, now),
            "backlog": statsdata.backlog(by_id),
            "years": years,
            "year": self.yearStats(years[0]),
            "totalHours": round(sum(r[0] for r in played) / 3600),
            "games": len(groups), "played": len(played), "neverPlayed": len(groups) - len(played),
            "installed": sum(1 for g in groups if any(x.installed for x in g)),
            "weekHours": round(week / 3600, 1), "monthHours": round(month / 3600, 1),
            "sessions": len(log), "days": days, "streak": statsdata.streaks(log, now),
            "perStore": [{"name": n, "hours": round(v / 3600)} for n, v in sorted(per_store.items(), key=lambda kv: -kv[1])],
            "top": [{"key": r[2].key, "title": r[2].title, "hours": round(r[0] / 3600, 1),
                     "cover": _cover(r[2]), "covers": _covers(r[2])} for r in top],
            "statuses": [{"name": n, "count": c} for n, c in statuses.items()],
        }

    @Slot(result="QVariantList")
    def journal(self):
        """Stats > Journal: month by month, the games you played (with their covers)."""
        def title_of(key):
            grp = self.model.group_of(key)
            g = self.model.find(key)
            return self.model.rep(grp).title if grp else (g.title if g else "")
        finished_at = {}
        for grp in self.model.groups:
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    finished_at[self.model.rep(grp).key] = when
        out = statsdata.journal(playtime.sessions(), title_of, finished_at)
        for m in out:
            for g in m["games"]:
                game = self.model.find(g["key"])
                g["covers"] = self.model.value(game, "covers") if game else []
        return out

    @Slot(int, result="QVariantMap")
    def yearStats(self, year):
        """Your year in Cornerplay. Hours come from the session log; for the current year the
        games played also count those whose last-played date (Steam's too) is this year."""
        titles = {}

        def title_of(key):
            if key not in titles:
                grp = self.model.group_of(key)
                g = self.model.find(key)
                titles[key] = self.model.rep(grp).title if grp else (g.title if g else "")
            return titles[key]
        finished_at, played_now = {}, set()
        lo = time.mktime((year, 1, 1, 0, 0, 0, 0, 0, -1))
        hi = time.mktime((year + 1, 1, 1, 0, 0, 0, 0, 0, -1))
        for grp in self.model.groups:
            if self.model.is_hidden(grp):
                continue
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    finished_at[self.model.rep(grp).key] = when
            if year == time.localtime().tm_year and lo <= self.model.group_value(grp, "lastPlayed") < hi:
                played_now.add(self.model.rep(grp).title)
        out = statsdata.year_summary(playtime.sessions(), year, title_of, finished_at)
        if played_now:
            out["games"] = len(played_now | {t["title"] for t in out["top"]} | set(out["newGames"]))
        return out

    # --- your year as a video (recapvideo.py) --------------------------------------------------
    videoBusyChanged = Signal()
    videoBusy = Property(bool, lambda s: getattr(s, "_video_busy", False), notify=videoBusyChanged)

    @Slot(int)
    def makeYearVideo(self, year):
        """A short video of the year's stats, into ~/Videos/Cornerplay/ (opened when done)."""
        if getattr(self, "_video_busy", False):
            return
        yr = dict(self.yearStats(year))
        covers_of = {}
        for t in (yr.get("top") or [])[:3]:
            g = self.model.find(t.get("key", ""))
            if g:
                covers_of[t["title"]] = (_covers(g) or [""])[0]
        yr["covers"] = covers_of
        person = personal.current() if len(personal.profiles()) > 1 else ""
        accent = self._theme.get("primary", "#f0a868")
        from .. import clips
        out_dir = clips.folder("x").parent
        self._video_busy = True
        self.videoBusyChanged.emit()
        self.toast.emit(_t("Making your year's video…"))

        def work():
            from .. import recapvideo
            try:
                path, err = recapvideo.make(yr, person, accent, out_dir)
            except Exception as e:
                path, err = "", str(e)

            def done():
                self._video_busy = False
                self.videoBusyChanged.emit()
                if path:
                    self.toast.emit(_t("Your year's video is ready: ") + os.path.basename(path) + (f" ({err})" if err else ""))
                    QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path) if path.endswith(".mp4") else path))
                else:
                    self.toast.emit(_t("Could not make the video: ") + err)
            return done
        self._bg(work)

    # --- monthly challenges (personal.goals, statsdata.month_progress) --------------------------
    challengesChanged = Signal()

    def _finished_at(self):
        out = {}
        for grp in self.model.groups:
            if shelves.meta(grp, "status") == "finished":
                when = next((personal.get(g.key, "finished_at") for g in grp if personal.get(g.key, "finished_at")), 0)
                if isinstance(when, (int, float)) and when:
                    out[self.model.rep(grp).key] = when
        return out

    @Slot(result="QVariantMap")
    def challenges(self):
        """This month's goals and how far along they are: {month, daysLeft, items: [{id, label,
        goal, done, unit}]}. A goal of 0 is off."""
        def title_of(key):
            grp = self.model.group_of(key)
            return self.model.rep(grp).title if grp else ""
        prog = statsdata.month_progress(playtime.sessions(), title_of, self._finished_at())
        goals = personal.goals()
        names = {"finish": _t("Finish games"), "new": _t("Start games you never played"), "hours": _t("Play hours")}
        items = [{"id": k, "label": names[k], "goal": goals[k], "done": prog[k],
                  "unit": "h" if k == "hours" else ""} for k in personal.GOALS]
        return {"month": prog["month"], "daysLeft": prog["daysLeft"], "items": items,
                "any": any(i["goal"] for i in items)}

    @Slot(str, int)
    def setGoal(self, name, value):
        personal.set_goal(name, value)
        self.challengesChanged.emit()

    def _check_goals(self):
        """After a session: a goal reached this month is celebrated once."""
        c = self.challenges()
        told = set(settings.get("goals_told") or [])
        stamp = time.strftime("%Y-%m")
        for i in c["items"]:
            tag = f"{personal.current()}:{stamp}:{i['id']}:{i['goal']}"
            if i["goal"] and i["done"] >= i["goal"] and tag not in told:
                told.add(tag)
                msg = _t("Challenge done: %1 (%2 of %3) this month").replace("%1", i["label"]) \
                    .replace("%2", str(i["done"])).replace("%3", str(i["goal"]))
                self.toast.emit(msg)
                self._notify(_t("Challenge done"), msg)
        settings.set("goals_told", sorted(told)[-200:])
        self.challengesChanged.emit()

    # --- play with friends (friends.py) --------------------------------------------------
    friendsReady = Signal("QVariantList", str)   # friends, a problem to show ("" when fine)
    sharedReady = Signal("QVariantList")          # games everyone chosen owns

    DEMO_FRIENDS = [("Ana", "online", "Stardew Valley"), ("Mihai", "online", ""), ("Ioana", "away", ""),
                    ("Radu", "offline", ""), ("Elena", "offline", "")]
    DEMO_MULTI = {"1245620", "413150", "105600", "268910", "1091500"}

    def _my_steam_games(self):
        out = {}
        for grp in self.model.groups:
            for g in grp:
                if g.store == "steam" and not self.model.is_hidden(grp):
                    out[str(g.id)] = g.title
        return out

    @Slot()
    def loadFriends(self):
        if self.demo:
            fr = [{"id": f"demo{i}", "name": n, "avatar": "", "state": s, "playing": p, "playingId": ""}
                  for i, (n, s, p) in enumerate(self.DEMO_FRIENDS)]
            QTimer.singleShot(200, lambda: self.friendsReady.emit(fr, ""))
            return
        st = self.stores.get("steam")

        def work():
            from .. import friends
            try:
                me = settings.get("steam_id").strip() or (st._recent_user()[0] if st else "")
                if not me:
                    raise friends.FriendsError("Cornerplay does not know your Steam account yet: open Steam once")
                fr = friends.friends(me)
                return lambda: self.friendsReady.emit(fr, "" if fr else _t("No friends to show (is your friends list public?)"))
            except friends.FriendsError as e:
                return lambda m=str(e): self.friendsReady.emit([], _t(m))
        self._bg(work)

    @Slot("QVariantList")
    def loadShared(self, ids):
        """The multiplayer games you and the chosen friends all (or some) own, best first."""
        ids = [str(i) for i in ids]
        mine = self._my_steam_games()
        demo = self.demo

        def work():
            from .. import friends
            import random
            if demo:
                rnd = random.Random(7)
                chosen = {i: {a: round(rnd.uniform(2, 90), 1) for a in mine if rnd.random() < 0.7} for i in ids}
                multi = lambda a: a in self.DEMO_MULTI
            else:
                chosen = {i: friends.owned(i) for i in ids}
                multi = lambda a: couch.online(a) or not couch.known(a)
            rows = friends.shared(mine, chosen, multi) if ids else []
            for r in rows:
                g = self.model.find("steam:" + r["appid"])
                r["key"] = g.key if g else ""
                r["covers"] = self.model.value(g, "covers") if g else []
                r["installed"] = bool(g and g.installed)
            return lambda: self.sharedReady.emit(rows[:30])
        self._bg(work)

    @Slot(str, str)
    def copyInvite(self, appid, title):
        QGuiApplication.clipboard().setText(f"Game night? Let's play {title} together: steam://run/{appid}")
        self.toast.emit(f"Invite for {title} copied: paste it in your chat")

    @Slot(str)
    def messageFriend(self, steamid):
        self.openUrl(f"steam://friends/message/{steamid}")

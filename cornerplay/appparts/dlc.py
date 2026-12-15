"""DLC: what each copy has, what is new, installing it.

A part of app.AioLaunch (see appparts/__init__.py)."""
import time

from PySide6.QtCore import (QTimer, Slot)



from .. import dlcfinder
from .. import wishlist, shelves, runner
from ..config import settings
from ..runner import StoreError
from ..appcore import (_appid, _heroes, _cover)


class DlcMixin:

    def _dlc_rows(self, g, deals=True, first=None):
        """Blocking: (rows, error) for a game's DLC on its own store, your copies on other stores
        and every other store, grouped (the same DLC on several stores), with IsThereAnyDeal's best
        deals when there is a key. first(rows) gets what your own stores said, before the search."""
        store = self.stores[g.store]
        error = ""
        try:
            own = self._demo_dlcs(g) if self.demo else (store.dlcs(g) or [])
        except StoreError as e:
            own, error = [], str(e)
        for r in own:
            r.update(store=g.store, storeName=store.name, gameKey=g.key)
        mine = set()  # stores where you own it: their own list says what you own and have installed
        for c in [] if self.demo else self._copies(g):
            if c.store in mine:
                continue
            try:
                got = self.stores[c.store].dlcs(c)
            except Exception:  # noqa: BLE001 - the anonymous search below covers that store then
                continue
            if got is not None:
                mine.add(c.store)
                # gameKey: Install puts the DLC into that copy (installDlcs checks it again first)
                own += [dict(r, store=c.store, storeName=self.stores[c.store].name, gameKey=c.key) for r in got]
        if first is not None:
            first(dlcfinder.group([dict(r) for r in own], g.title))
        # then the same game's DLC on the other stores (Steam, GOG, Epic), each sold there
        rows = own + self._demo_other_dlcs(g) if self.demo else dlcfinder.rows(g, self.stores, own, _appid(g), mine)
        rows = dlcfinder.group(rows, g.title)
        # no store has a picture for it: the game's own wide art, so the row is never a blank tile
        art = next(iter(_heroes(g)), "") or _cover(g)
        for r in rows:
            if not r.get("image") and art:
                r["image"], r["artFromGame"] = art, True
        key = str(settings.get("itad_key") or "").strip()
        if key and deals and not self.demo:
            dlcfinder.deals(rows, key, wishlist.country())
        return rows, error

    @Slot(str)
    @Slot(str, bool)
    def loadDlcs(self, key, fresh=False):
        g = self.model.find(key)
        if not g:
            return
        store = self.stores[g.store]
        hit = self._dlc_cache.get(key)
        if hit and not fresh and time.time() - hit[0] < self.DLC_TTL:
            self.dlcsReady.emit(key, hit[1], store.dlc_note if any(r.get("store") == g.store for r in hit[1]) else "")
            return

        def early(rows):  # your own stores' lists show while the others are searched
            if rows:
                self._after.emit(lambda: (self.dlcsReady.emit(key, rows, ""), self.dlcsSearching.emit(key, True)))

        def work():
            try:
                rows, error = self._dlc_rows(g, first=early)
            except Exception as e:  # noqa: BLE001 - the window must not wait forever
                import traceback
                traceback.print_exc()
                return lambda msg=f"Could not look up DLC ({type(e).__name__})": (
                    self.dlcsReady.emit(key, [], msg), self.dlcsSearching.emit(key, False))
            note = store.dlc_note if any(r.get("store") == g.store for r in rows) else ""
            if (rows or not error) and not self.demo:  # the demo's made-up DLC never reach the real counts
                dlcfinder.remember(key, rows)

            def done():
                if rows or not error:
                    self._dlc_cache[key] = (time.time(), rows)
                    self.model.touch(key)
                self.dlcsReady.emit(key, rows, note if rows else error)
                self.dlcsSearching.emit(key, False)
            return done
        self._bg(work)

    @Slot(str)
    def dlcsSeen(self, key):
        """The DLC window was opened: the game's new DLC are not new any more, on every copy of it
        (the card shows the most of its copies, so one left over would keep the badge)."""
        if self.demo:
            return
        g = self.model.find(key)
        for k in [key] + ([c.key for c in self._copies(g)] if g else []):
            if dlcfinder.seen(k):
                self.model.touch(k)

    def _dlc_tick(self):
        """Every 6 hours: look up the DLC of your favourites, installed and recently played games
        (slowly, one each few seconds), for the DLC counts on the cards and the "has DLC to get"
        filter, and announce DLC that came out since the last look."""
        QTimer.singleShot(6 * 3600 * 1000, self._dlc_tick)
        if self.demo or getattr(self, "_dlc_watching", False) or not settings.get("dlc_watch", True):
            return
        now = time.time()
        reps = [self.model.rep(grp) for grp in self.model.groups if not self.model.is_hidden(grp)]
        reps = [g for g in reps if g.store not in ("retro", "prism") and g.id != "battlenet-app"]

        def weight(g):
            grp = self.model.group_of(g.key) or [g]
            return (not shelves.in_group(grp, shelves.FAV), not any(c.installed for c in grp),
                    -self.model.group_value(grp, "lastPlayed"))
        reps.sort(key=weight)
        todo = [g for g in reps[:self.DLC_WATCH] if now - dlcfinder.summary(g.key).get("t", 0) > self.DLC_RECHECK]
        if not todo:
            return
        self._dlc_watching = True

        def work():
            news = []
            for g in todo:
                if getattr(self, "_quitting", False) or self._playing or self._steam_playing:
                    break  # never while a game runs: it may need the network
                try:
                    rows, error = self._dlc_rows(g, deals=False)  # counts only: no deal lookups
                except Exception:  # noqa: BLE001 - one game failing must not stop the rest
                    continue
                if rows or not error:
                    fresh = dlcfinder.remember(g.key, rows)
                    if fresh:
                        news.append((g.title, fresh))
                    self._after.emit(lambda k=g.key: self.model.touch(k))
                time.sleep(3)

            def finish():
                self._dlc_watching = False
                if "dlc" in self.proxy._tags:
                    self.proxy.refilter()
                if len(news) == 1:
                    title, items = news[0]
                    more = f" (+{len(items) - 1})" if len(items) > 1 else ""
                    self.toast.emit(f"New DLC for {title}: {items[0]}{more}")
                    self._notify(f"New DLC for {title}", items[0] + more)
                elif news:
                    self.toast.emit(f"New DLC for {len(news)} games")
                    self._notify(f"New DLC for {len(news)} games", ", ".join(t for t, _ in news[:4]))
            return finish
        self._bg(work)

    @Slot(str, str)
    def installDlc(self, key, dlc_id):
        """Install one owned DLC into the copy `key` (the game's own, or your copy of it on another
        store); it runs as a job on that copy, with progress like an install."""
        self.installDlcs([{"key": key, "id": dlc_id}])

    @Slot("QVariantList")
    def installDlcs(self, items):
        """Install owned DLC: [{"key": copy key, "id": DLC id}]. Each copy installs its DLC one
        after another (GOG fetches all owned DLC in one go); a DLC asked for while that copy is
        busy waits its turn. Everything is checked again here, as the window may be stale."""
        want = {}
        for it in items or []:
            k, i = str((it or {}).get("key") or ""), str((it or {}).get("id") or "")
            if k and i and i not in want.setdefault(k, []):
                want[k].append(i)
        for key, ids in want.items():
            g, store = self._guard(key)
            if not g:
                continue
            if not g.installed:
                self.toast.emit(f"Install {g.title} on {store.name} first, then its DLC")
                continue
            if store.id == "gog":
                ids = ids[:1]  # one update with --with-dlcs brings every owned DLC
            pending = self._dlc_pending.setdefault(key, [])
            if store.id == "gog" and pending:
                continue  # already coming: it brings this one too
            pending += [i for i in ids if i not in pending]
            if key in self.procs or key in self.model.jobs or key in self._paused:  # after what runs or waits now
                self.toast.emit(f"{g.title}: the DLC install starts when the current job finishes")
                self._touch(key)
                continue
            self._dlc_next(key)

    def _dlc_next(self, key):
        """Start the next waiting DLC install of a copy, if it can run now."""
        ids = self._dlc_pending.get(key) or []
        if not ids:
            self._dlc_pending.pop(key, None)
            return
        if key in self.procs or key in self.model.jobs or key in self._paused:
            return  # busy: _job_done calls again
        g, store = self.model.find(key), None
        if g:
            store = self.stores.get(g.store)
        if not g or not store or not g.installed:
            self._dlc_pending.pop(key, None)  # gone or uninstalled meanwhile: nothing to put DLC into
            return
        dlc_id = ids.pop(0)
        try:
            with runner.using(self._options_for(g)):
                cmd = store.install_dlc(g, dlc_id)
        except StoreError as e:
            self._dlc_pending.pop(key, None)
            self.toast.emit(str(e))
            self._touch(key)
            return
        self._forget_dlcs(key)
        self._start_job(g, "dlc", cmd)

    @Slot(str, result=bool)
    def dlcBusy(self, key):
        """A DLC install runs, waits in line or waits its turn on this copy."""
        job = (self.model.jobs.get(key) or {}).get("kind")
        return job == "dlc" or bool(self._dlc_pending.get(key)) or any(
            q[0].key == key and q[1] == "dlc" for q in self._queue)

    def _dlcs_owned_changed(self, keys):
        """A store's library now lists other DLC for these copies (bought, or refunded): every
        DLC list that shows one of them is looked up again, an open DLC window at once."""
        if not keys:
            return
        for k, (_t, rows) in list(self._dlc_cache.items()):
            if k in keys or any(r.get("gameKey") in keys for r in rows):
                self._dlc_cache.pop(k, None)
                self.dlcsStale.emit(k)
        for k in keys:
            g = self.model.find(k)
            if g and g.store in self.stores:
                self.stores[g.store].changed()

    def _forget_dlcs(self, key):
        """Drop every DLC list that shows this copy (its own, and other copies' windows)."""
        for k, (_t, rows) in list(self._dlc_cache.items()):
            if k == key or any(r.get("gameKey") == key for r in rows):
                self._dlc_cache.pop(k, None)
        g = self.model.find(key)
        if g and g.store in self.stores:
            self.stores[g.store].changed()  # e.g. Epic's short-lived list of installed DLC

    @staticmethod
    def _demo_other_dlcs(g):
        others = [("gog", "GOG", "Digital Artbook", "€4.99"), ("epic", "Epic Games", "Expansion Pass", "€19.99 (-20%)"),
                  ("steam", "Steam", "Original Soundtrack", "€7.99"), ("gog", "GOG", "Original Soundtrack", "€6.49"),
                  ("steam", "Steam", "Expansion Pass", "€24.99")]
        rows = [{"id": f"x{i}", "title": f"{g.title}: {t}", "status": "available", "image": "", "price": p,
                 "url": "https://example.com", "canInstall": False, "store": sid, "storeName": name}
                for i, (sid, name, t, p) in enumerate(others) if sid != g.store]
        if g.store != "gog":  # a DLC of your GOG copy of the game: installs into that copy
            rows.append({"id": "g9", "title": f"{g.title}: Farewell Chapter", "status": "owned", "image": "", "price": "",
                         "url": "", "canInstall": True, "store": "gog", "storeName": "GOG", "gameKey": "gog:demo-copy"})
        return rows

    @staticmethod
    def _demo_dlcs(g):
        cdn = "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps"
        return [{"id": "1", "title": f"{g.title}: Expansion Pass", "status": "installed", "image": f"{cdn}/2778580/header.jpg",
                 "price": "", "url": "", "canInstall": False},
                {"id": "2", "title": f"{g.title}: Bonus Outfits", "status": "owned", "image": f"{cdn}/2778590/header.jpg",
                 "price": "", "url": "", "canInstall": True},
                {"id": "3", "title": f"{g.title}: Original Soundtrack", "status": "available", "image": f"{cdn}/3655690/header.jpg",
                 "price": "€9.99 (-30%)", "url": "https://store.steampowered.com", "canInstall": False}]

"""Deals: Epic's free games, Humble's shop window, Steam bundles, wishlist sales and giveaways on
other stores.

A part of app.AioLaunch (see appparts/__init__.py)."""
import time

from PySide6.QtCore import (Property, Signal, Slot)



from ..net import why
from .. import storesearch, humbleshop, steambundles, wishlist, covers, epicfree
from ..config import settings
from ..appcore import (_t, _short_date, _appid, _can_notify, _desktop_notify)
from .signals import SharedSignals


class ShopMixin:

    # --- Epic's free games ---------------------------------------------------
    _epic_free = []

    def _load_epic_free(self, force=False):
        def work():
            games = epicfree.get(force)
            return lambda: (setattr(self, "_epic_free", games), self.epicFreeChanged.emit(), self._epic_free_remind())
        self._bg(work)

    def _epic_free_info(self, home=True):
        """This week's free Epic games (and the next ones), marked when already in the library.
        home: as the home page shows them (not while hidden there)."""
        owned = {covers.norm(g.title) for g in self.model.games if g.store == "epic"}
        now = time.time()
        out = []
        for g in self._epic_free:
            if g.get("end") and g["end"] < now:
                continue  # the offer ran out since the list was fetched
            live = g["now"] or (g.get("start") and g["start"] <= now)
            when = g["end"] if live else g.get("start", 0)
            mine = covers.norm(g["title"]) in owned
            out.append(dict(g, now=bool(live), owned=mine, page=g.get("url", ""),
                            # free now and not claimed: Get goes straight to Epic's checkout (one click)
                            url=g.get("checkout") if live and not mine and g.get("checkout") else g.get("url", ""),
                            when=_short_date(when) if when else ""))
        return out

    def _epic_free_remind(self):
        """Once per game: a free Epic game you have not claimed ends within a day."""
        if self.demo or not self.stores["epic"].logged_in():
            return
        owned = {epicfree._norm(g.title) for g in self.model.games if g.store == "epic"}
        if not owned:
            return  # the Epic library has not come in yet: every game would look unclaimed
        for g in epicfree.due_reminders(self._epic_free, owned):
            self.toast.emit(f"{g['title']} is free on Epic until {_short_date(g['end'])}. Get it from Home or the Store page.")

    epicFree = Property("QVariantList", _epic_free_info, notify=SharedSignals.epicFreeChanged)
    epicFreeAll = Property("QVariantList", lambda s: s._epic_free_info(False), notify=SharedSignals.epicFreeChanged)  # the Store page

    # --- Humble Bundle's shop window: this month's Choice and the game bundles ----
    _humble_shop = {}

    @Slot()
    @Slot(bool)
    def loadHumbleShop(self, force=False):
        """Read on the Humble Bundle page (cached for 3 hours)."""
        def work():
            shop = humbleshop.get(force)
            return lambda: (setattr(self, "_humble_shop", shop), self.humbleShopChanged.emit())
        self._bg(work)

    def _humble_shop_info(self):
        """{"month", "price", "url", "games": [... owned], "bundles": [... when]}: Choice games
        already in the library (any store, usually Steam once the key is redeemed) are marked."""
        shop = self._humble_shop or {}
        choice = shop.get("choice") or {}
        owned = {covers.norm(g.title) for g in self.model.games}
        now = time.time()
        games = [dict(g, owned=covers.norm(g.get("title", "")) in owned) for g in choice.get("games") or []]
        bundles = [dict(b, when=_short_date(b["ends"]) if b.get("ends") else "")
                   for b in shop.get("bundles") or [] if not b.get("ends") or b["ends"] > now]
        return {"month": choice.get("month", ""), "price": choice.get("price", ""),
                "url": choice.get("url") or humbleshop.CHOICE_URL, "games": games, "bundles": bundles,
                "bundlesUrl": humbleshop.BUNDLES_URL}

    humbleShop = Property("QVariantMap", _humble_shop_info, notify=SharedSignals.humbleShopChanged)

    # --- Steam bundles (steambundles.py): with your wishlist games, extras for your games ----
    steamBundlesReady = Signal("QVariantMap")          # {wishlist: [...], extras: [...]}
    gameBundlesReady = Signal(str, "QVariantMap")      # key, {rows, total, url}
    _steam_bundles = {}

    def _bundle_row(self, b, owned, wish_ids=frozenset()):
        y = steambundles.for_you(b, owned)
        return {"id": b["id"], "name": b["name"], "url": b["url"], "image": b["image"], "price": b["price"],
                "forYou": y["price"], "alone": y["alone"], "saving": y["saving"], "ownedCount": y["ownedCount"],
                "newCount": y["newCount"], "count": len(b["items"]), "cents": y["cents"],
                "wish": [i["name"] for i in b["items"] if i["appid"] in wish_ids],
                "adds": [i["name"] for i in b["items"] if i["appid"] not in owned][:6]}

    def _steam_owned(self):
        games = [g for g in self.model.games if g.store == "steam" and g.id.isdigit()]
        return {int(g.id) for g in games}, [g.title for g in games]

    def _mark_owned(self, rows):
        """Each store result gets "owned": that store's copy is in the library (by id, else name)."""
        from ..dlcfinder import norm
        ids, names = set(), set()
        for g in self.model.games:
            if g.extra.get("owned_only") or g.id.startswith("gp-"):
                continue
            ids.add((g.store, str(g.extra.get("store_id") or g.id)))
            names.add((g.store, norm(g.title)))
        for r in rows:
            r["owned"] = (r["store"], r["id"]) in ids or (r["store"], norm(r["title"])) in names
        return rows

    @Slot(str)
    def storeSearch(self, query):
        """The Store page's search: every store at once (storesearch.py); storeSearchReady follows."""
        query = (query or "").strip()
        self._store_query = query
        if not query:
            return self.storeSearchReady.emit("", {"groups": [], "failed": [], "links": []})

        def work():
            try:
                res = storesearch.search(query)
            except Exception:  # noqa: BLE001
                res = {"groups": [], "failed": list(storesearch.SEARCHERS), "links": storesearch.site_links(query)}

            def done():
                if getattr(self, "_store_query", "") != query:
                    return  # typed on since: a newer search is coming
                for g in res["groups"]:
                    self._mark_owned(g["offers"])
                    g["owned"] = any(o["owned"] for o in g["offers"])
                self.storeSearchReady.emit(query, res)
            return done
        self._bg(work)

    @Slot()
    def loadStoreShelves(self):
        def work():
            try:
                shelves = storesearch.shelves()
            except Exception:  # noqa: BLE001
                shelves = []

            def done():
                for s in shelves:
                    self._mark_owned(s["items"])
                self.storeShelvesReady.emit(shelves)
            return done
        self._bg(work)

    @Slot()
    @Slot(bool)
    def loadSteamBundles(self, force=False):
        """For the Steam page: bundles with games from your wishlist, and bundles that only add
        DLC / soundtracks to games you own, each priced for you."""
        wish = [str(w.get("id")) for w in self._wishlist if w.get("store") == "steam" and str(w.get("id", "")).isdigit()]
        made_for = (len(self.model.games), tuple(sorted(wish)))  # done again when the library or wishlist changes
        if self.demo or (self._steam_bundles and not force and getattr(self, "_steam_bundles_for", None) == made_for):
            return self.steamBundlesReady.emit(self._steam_bundles)
        self._steam_bundles_for = made_for
        owned, titles = self._steam_owned()
        by_id = {g.id: g.title for g in self.model.games if g.store == "steam"}

        def work():
            cc = wishlist.country()
            rows_wish, rows_extra = [], []
            try:
                wish_b = steambundles.bundle_ids(wish, cc) if wish else {}
                wanted = {b for ids in wish_b.values() for b in ids}
                own_b = steambundles.bundle_ids(sorted(str(a) for a in owned), cc, names=True) if owned else {}
                for appid, rows in own_b.items():  # only bundles named after the game: its DLC packs
                    t = (by_id.get(appid) or "").lower()
                    wanted |= {bid for bid, name in rows if t and len(t) >= 3 and t in name.lower()}
                found = steambundles.bundles(sorted(wanted), cc)
            except Exception as e:
                msg = f"Could not look up Steam bundles: {why(e)}"
                return lambda: self.toast.emit(msg)
            wish_ids = {int(w) for w in wish}
            for b in found.values():
                if any(i["appid"] in wish_ids for i in b["items"]):
                    rows_wish.append(self._bundle_row(b, owned, wish_ids))
                elif steambundles.is_extras_for(b, owned, titles):
                    rows_extra.append(self._bundle_row(b, owned))
            rows_wish.sort(key=lambda r: r["cents"] / max(1, len(r["wish"])))  # cheapest per wishlist game
            per_game, kept = {}, []
            for r in rows_wish:  # at most two bundles for the same wishlist game(s), so one game doesn't fill the row
                k = tuple(sorted(r["wish"]))
                if per_game.get(k, 0) < 2:
                    per_game[k] = per_game.get(k, 0) + 1
                    kept.append(r)
            rows_wish = kept
            rows_extra.sort(key=lambda r: (r["cents"]))
            data = {"wishlist": rows_wish[:30], "extras": rows_extra[:30]}

            def done():
                self._steam_bundles = data
                self.steamBundlesReady.emit(data)
            return done
        self._bg(work)

    @Slot(str)
    def loadGameBundles(self, key):
        """For a game's page: every Steam bundle it is in, cheapest for you first."""
        g = self.model.find(key)
        appid = _appid(g) if g else ""
        if not appid or self.demo:
            return self.gameBundlesReady.emit(key, {})
        owned, _titles = self._steam_owned()

        def work():
            try:
                cc = wishlist.country()
                ids = steambundles.bundle_ids([appid], cc).get(appid) or []
                found = steambundles.bundles(ids, cc)
            except Exception:
                return lambda: self.gameBundlesReady.emit(key, {})
            rows = sorted((self._bundle_row(b, owned) for b in found.values()), key=lambda r: r["cents"])
            data = {"rows": [r for r in rows if r["newCount"]][:8], "total": len(rows),
                    "url": f"https://store.steampowered.com/app/{appid}/#game_area_purchase"}
            return lambda: self.gameBundlesReady.emit(key, data)
        self._bg(work)

    bundleReady = Signal(str, "QVariantMap")  # url, its tiers priced against buying the games separately

    @Slot(str)
    def loadBundle(self, url):
        """A Humble bundle's tiers, each game marked when you own it and priced with today's best
        deal on any store (IsThereAnyDeal, with its key), and each tier's sums: what its games
        cost separately, and what the ones you don't own cost."""
        from .. import itad
        key = str(settings.get("itad_key") or "").strip()
        owned = {covers.norm(g.title) for g in self.model.games}

        def work():
            b = humbleshop.bundle(url)
            tiers = b.get("tiers") or []
            titles = sorted({i["title"] for t in tiers for i in t["items"]})
            best, err = itad.prices(titles, key, wishlist.country()) if key and titles else ({}, "")
            out = []
            for t in tiers:
                items = [dict(i, owned=covers.norm(i["title"]) in owned, best=best.get(i["title"]) or {}) for i in t["items"]]
                priced = [i for i in items if i["best"] and i["best"]["currency"] == t["currency"]]
                fresh = [i for i in priced if not i["owned"]]
                sep = sum(i["best"]["amount"] for i in priced)
                sep_new = sum(i["best"]["amount"] for i in fresh)
                whole = len(priced) == len(items)  # every game has a price to compare with

                def fmt(x, cur=t["currency"]):
                    return itad.money({"amount": x, "currency": cur}) if x else ""
                out.append({"price": t["price"], "count": len(items), "items": items, "priced": len(priced),
                            "complete": whole, "separately": fmt(sep), "separatelyNew": fmt(sep_new),
                            "newCount": len([i for i in items if not i["owned"]]),
                            "saving": round(100 * (1 - t["amount"] / sep)) if sep > 0 else -999,
                            "savingNew": round(100 * (1 - t["amount"] / sep_new)) if sep_new > 0 else -999})
            data = {"url": url, "tiers": out, "itad": bool(key), "error": err, "read": bool(tiers)}
            return lambda: self.bundleReady.emit(url, data)
        self._bg(work)

    # --- wishlist sales ---------------------------------------------------------
    _wishlist = []

    def _load_wishlist(self, force=False):
        if self.demo or not settings.get("wishlist_sales"):
            return
        steamid = settings.get("steam_id").strip() or self.stores["steam"]._recent_user()[0] or ""
        gog = self.stores["gog"]
        token_fn = gog._token if gog.logged_in() else None

        key = str(settings.get("itad_key") or "").strip()
        cut = int(settings.get("deal_alert_cut") or 50)

        def work():
            res = wishlist.get(steamid, token_fn, force, key, cut)

            def done():
                self._wishlist = res["items"]
                self.wishlistChanged.emit()
                self._announce_releases()
                self._check_price_watch()
                deals = res.get("deals") or []
                if deals:
                    self._announce_deals(deals)
                elif res["new_sales"]:
                    names = res["new_sales"]
                    self.toast.emit(f"On sale from your wishlist: {names[0]}"
                                    + (f" and {len(names) - 1} more" if len(names) > 1 else ""))
            return done
        self._bg(work)

    # --- free to keep on other stores (IsThereAnyDeal giveaways, itad.py) -----------------
    _other_free = []
    otherFreeChanged = Signal()

    def _load_other_free(self, force=False):
        key = str(settings.get("itad_key") or "").strip()
        if self.demo or not key:
            if self._other_free:
                self._other_free = []
                self.otherFreeChanged.emit()
            return

        def work():
            from .. import itad
            rows = itad.giveaways(key, force)
            return lambda: (setattr(self, "_other_free", rows), self.otherFreeChanged.emit())
        self._bg(work)

    def _other_free_info(self):
        owned = {covers.norm(g.title) for g in self.model.games}
        out = []
        for r in self._other_free:
            ends = r.get("ends") or 0
            out.append(dict(r, owned=covers.norm(r["title"]) in owned,
                            when=_short_date(ends) if ends else ""))
        return out

    otherFree = Property("QVariantList", _other_free_info, notify=otherFreeChanged)

    def _announce_deals(self, deals):
        """A desktop notification (it reaches you in a game or with Cornerplay in the tray), and a toast."""
        def line(d):
            return f"{d['title']}: {d['price']} on {d['shop']} (-{d['cut']}%{', lowest ever' if d['low'] else ''})"
        title = "Wishlist deal" if len(deals) == 1 else f"{len(deals)} wishlist deals"
        body = "\n".join(line(d) for d in deals[:5]) + (f"\nand {len(deals) - 5} more" if len(deals) > 5 else "")
        self.toast.emit(f"{title}: {line(deals[0])}" + (f" and {len(deals) - 1} more" if len(deals) > 1 else ""))
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", title, body])

    def _release_calendar(self):
        """Wishlist games not out yet (or out in the last two weeks), soonest first: the Store
        page's release calendar. Dated ones first; "Coming soon" ones after."""
        owned = {covers.norm(g.title) for g in self.model.games}
        now = time.time()
        out = []
        for w in self._wishlist:
            rel = int(w.get("release") or 0)
            upcoming = w.get("soon") or rel > now
            recent = 0 < rel <= now and now - rel < 14 * 86400
            if not (upcoming or recent) or covers.norm(w["title"]) in owned:
                continue
            days = int((rel - now) // 86400) if rel else None
            exact = rel and not w.get("releaseText")
            when = (w.get("releaseText") or (_short_date(rel) if rel else _t("Coming soon")))
            if recent:
                label = _t("Out now")
            elif exact and days is not None and days <= 0:
                label = _t("Out today")
            elif exact and days == 1:
                label = _t("Tomorrow")
            elif exact and days is not None and days < 60:
                label = _t("%1 days").replace("%1", str(days))
            else:
                label = ""
            month = time.strftime("%B %Y", time.localtime(rel)) if exact else _t("Later")
            out.append(dict(w, when=when, label=label, month=month, out=bool(recent), order=rel if exact else 9e12))
        out.sort(key=lambda w: (not w["out"], w["order"], w["title"].lower()))
        return out

    releaseCalendar = Property("QVariantList", _release_calendar, notify=SharedSignals.wishlistChanged)

    def _announce_releases(self):
        """A wishlist game came out in the last three days: say so once (a toast and a notification)."""
        now = time.time()
        seen = set(settings.get("releases_announced") or [])
        owned = {covers.norm(g.title) for g in self.model.games}
        fresh = [w for w in self._wishlist if 0 < int(w.get("release") or 0) <= now and now - int(w["release"]) < 3 * 86400
                 and not w.get("releaseText") and f"{w['store']}:{w['id']}" not in seen and covers.norm(w["title"]) not in owned]
        if not fresh:
            return
        settings.set("releases_announced", sorted(seen | {f"{w['store']}:{w['id']}" for w in fresh})[-500:])
        names = ", ".join(w["title"] for w in fresh[:3]) + (f" and {len(fresh) - 3} more" if len(fresh) > 3 else "")
        self.toast.emit(f"Out now from your wishlist: {names}")
        if _can_notify():
            _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", "Out now from your wishlist", names])

    def _wishlist_sales(self, home=True):
        owned = {covers.norm(g.title) for g in self.model.games}
        sales = [w for w in self._wishlist
                 if (w.get("discount") or (w.get("best") or {}).get("cut")) and covers.norm(w["title"]) not in owned]
        return sales

    wishlistSales = Property("QVariantList", _wishlist_sales, notify=SharedSignals.wishlistChanged)
    wishlistSalesAll = Property("QVariantList", lambda s: s._wishlist_sales(False), notify=SharedSignals.wishlistChanged)  # the Store page

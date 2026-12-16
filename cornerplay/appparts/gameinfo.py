"""About one game: its details (description, genres, similar games), colours taken from its
cover, the developer's patch notes, and animated art.

A part of app.AioLaunch (see appparts/__init__.py)."""
import time

from PySide6.QtCore import Signal, Slot



from .. import patchnotes, covers, details, gamecolour
from ..config import settings
from ..appcore import _short_date, _covers, _appid


class GameInfoMixin:
    gameColourReady = Signal(str, str)  # key, accent ("" = no clear colour)
    detailsReady = Signal(str, "QVariantMap")  # key, {description, genres, developer, year}
    patchNotesReady = Signal(str, "QVariantList")  # key, [{title, when, text, url, patch, new}]

    @Slot(str)
    def loadPatchNotes(self, key):
        """The developer's latest announcements on Steam (patchnotes.py); patchNotesReady follows.
        Ones posted since you last played are marked new."""
        g = self.model.find(key)
        appid = _appid(g) if g and g.id != "battlenet-app" else ""
        if not appid:
            return self.patchNotesReady.emit(key, [])
        last = self.model.group_value(self.model.group_of(key) or [g], "lastPlayed") or 0
        this_year = time.localtime().tm_year

        def work():
            notes = patchnotes.get(appid)
            rows = [dict(n, when=_short_date(n["date"], time.localtime(n["date"]).tm_year != this_year) if n.get("date") else "",
                         new=bool(last and n.get("date", 0) > last)) for n in notes]
            return lambda: self.patchNotesReady.emit(key, rows)
        self._bg(work)

    @Slot(str, result="QVariantMap")
    def gameDetails(self, key):
        """Description, genres, developer and year; {} until known (detailsReady follows)."""
        g = self.model.find(key)
        if not g or g.id == "battlenet-app":
            return {}
        d = details.cached(key)
        if d is not None:
            return d
        if key not in self._details_pending:
            self._details_pending.add(key)
            appid = _appid(g)

            def work():
                d = details.fetch(g, appid)
                return lambda: (self._details_pending.discard(key), self.detailsReady.emit(key, d))
            self._bg(work)
        return {}

    @Slot(str, result="QVariantList")
    def similarGames(self, key):
        """Games in your library like this one: most shared genres, then the same developer."""
        mine = details.cached(key) or {}
        genres, dev = set(mine.get("genres") or []), (mine.get("developer") or "").split(",")[0].strip()
        if not genres and not dev:
            return []
        me = self.model.group_of(key)
        scored = []
        for grp in self.model.groups:
            if grp is me or self.model.is_hidden(grp):
                continue
            g = self.model.rep(grp)
            d = details.cached(g.key) or {}
            score = len(genres & set(d.get("genres") or [])) * 2 + (2 if dev and dev in (d.get("developer") or "") else 0)
            if score >= 2:
                scored.append((score, self.model.group_value(grp, "playtime") == 0, g))
        scored.sort(key=lambda x: (-x[0], not x[1], x[2].title.lower()))
        return [{"key": g.key, "title": g.title, "covers": _covers(g), "installed": g.installed,
                 "unplayed": unplayed} for _s, unplayed, g in scored[:12]]

    @Slot(result="QVariantList")
    def genreList(self):
        """Genres in the library (from the details fetched so far), most common first."""
        counts = {}
        for grp in self.model.groups:
            for x in (details.cached(self.model.rep(grp).key) or {}).get("genres") or []:
                counts[x] = counts.get(x, 0) + 1
        return [g for g, _n in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))]

    detailsGrew = Signal()

    def _prefetch_details(self):
        """Fetch every game's details slowly in the background (one each 1.5 s, inside Steam's
        rate limit), so filters, search and similar games can use genres and controller support."""
        if getattr(self, "_prefetching", False) or self.demo:
            return
        todo = [self.model.rep(grp) for grp in self.model.groups]
        todo = [g for g in todo if details.cached(g.key) is None and g.id != "battlenet-app"]
        if not todo:
            return
        self._prefetching = True

        def work():
            done = 0
            for g in todo:
                if getattr(self, "_quitting", False):
                    break
                try:
                    details.fetch(g, _appid(g))
                except Exception:
                    pass
                done += 1
                if done % 25 == 0:
                    self._after.emit(self.detailsGrew.emit)
                time.sleep(1.5)

            def finish():
                self._prefetching = False
                self.detailsGrew.emit()
                if self.proxy.tags or self.proxy.search:
                    self.proxy.refilter()
            return finish
        self._bg(work)

    @Slot(str, result=str)
    def gameColour(self, key):
        """Accent taken from a game's cover; "" until it is known (gameColourReady follows)."""
        g = self.model.find(key)
        if not g or g.id == "battlenet-app":
            return ""
        value = gamecolour.cached(key)
        if value is not None:
            return gamecolour.accent(value, self._theme.get("dark", True))
        if key not in self._colour_pending:
            self._colour_pending.add(key)
            urls = _covers(g)[:3]

            def work():
                value = gamecolour.compute(key, urls)

                def done():
                    self._colour_pending.discard(key)
                    if value is not None:
                        self.gameColourReady.emit(key, gamecolour.accent(value, self._theme.get("dark", True)))
                return done
            self._bg(work)
        return ""

    gamePaletteReady = Signal(str, "QVariantList")

    @Slot(str, result="QVariantList")
    def gamePalette(self, key):
        """Three colours from a game's cover (Look > Aurora); [] until known (gamePaletteReady)."""
        g = self.model.find(key)
        if not g:
            return []
        dark = self._theme.get("dark", True)
        value = gamecolour.cached_palette(key)
        if value is not None:
            return [gamecolour.accent(v, dark) for v in value]
        pend = self.__dict__.setdefault("_palette_pending", set())
        if key not in pend:
            pend.add(key)
            urls = _covers(g)[:3]

            def work():
                value = gamecolour.palette(key, urls)

                def done():
                    pend.discard(key)
                    if value is not None:
                        self.gamePaletteReady.emit(key, [gamecolour.accent(v, dark) for v in value])
                return done
            self._bg(work)
        return []

    # --- animated art (TV mode, and the library's covers when pointed at) ----------
    animatedArtReady = Signal(str, "QVariantMap")

    @Slot(str, result="QVariantMap")
    def animatedArt(self, key):
        """Animated cover and banner (SteamGridDB, needs its key); {} until known. With the library's
        animated covers on, the cover also comes as "sheet" (covers.animated_sheet), made once in
        the background; animatedArtReady follows either."""
        sgdb = settings.get("steamgriddb_key").strip()
        g = self.model.find(key)
        if not sgdb or not g or g.id == "battlenet-app" or not (settings.get("tv_animated") or settings.get("desk_animated")):
            return {}
        hit = covers.animated_cached(key)
        sheets = bool(settings.get("desk_animated"))
        if hit is not None:
            if not sheets or not hit.get("grid") or hit["grid"] in covers.SHEET_FAILED:
                return hit
            sheet = covers.animated_sheet_cached(hit["grid"])
            if sheet:
                return dict(hit, sheet=sheet)
        pend = "anim:" + key
        if pend not in self._details_pending:
            self._details_pending.add(pend)

            def work():
                d = hit if hit is not None else (covers.animated(key, g.title, _appid(g), sgdb) or {})
                sheet = covers.animated_sheet(d["grid"]) if sheets and d.get("grid") else None
                if sheet:
                    d = dict(d, sheet=sheet)
                return lambda: (self._details_pending.discard(pend), self.animatedArtReady.emit(key, d))
            self._bg(work, self.anim_pool)  # two at a time: a screen of covers is asked for at once
        return hit or {}

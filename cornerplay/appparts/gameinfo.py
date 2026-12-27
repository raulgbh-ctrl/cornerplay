"""About one game: its details (description, genres, similar games), colours taken from its
cover, the developer's patch notes, and animated art.

A part of app.AioLaunch (see appparts/__init__.py)."""
import time

from PySide6.QtCore import Signal, Slot



from .. import patchnotes, covers, details, gamecolour
from ..config import game_options, settings
from ..appcore import _short_date, _covers, _heroes, _appid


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
        d, appid = details.cached(key), _appid(g)
        if not details.due(g, appid):
            return d
        if key not in self._details_pending:
            self._details_pending.add(key)

            def work():
                d = details.fetch(g, appid)
                return lambda: (self._details_pending.discard(key), self.detailsReady.emit(key, d))
            self._bg(work)
        return d or {}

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
        todo = [g for g in todo if g.id != "battlenet-app" and details.due(g, _appid(g))]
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

    stageReady = Signal(str, "QVariantMap")  # picture, stage.py's facts ({} when it could not be looked at)

    @Slot(str, result="QVariantMap")
    def stageFacts(self, url):
        """How to stage this wide picture for the stage; {} until known (stageReady follows)."""
        from .. import stage
        if not url:
            return {}
        known = self.__dict__.setdefault("_stage_known", {})
        if url not in known:
            got = stage.cached(url)
            if got:
                known[url] = got
        if url in known:
            return self._dressed(url, known[url])
        pend = self.__dict__.setdefault("_stage_pending", set())
        if url not in pend:
            pend.add(url)

            def work():
                try:
                    got = stage.compute(url)
                except Exception:  # noqa: BLE001 - an odd picture is shown as it is
                    got = None

                def done():
                    pend.discard(url)
                    if got:
                        known[url] = got
                    self.stageReady.emit(url, self._dressed(url, got) if got else {})
                return done
            self._bg(work)
        return {}

    @Slot(str, result=str)
    def stageInstead(self, url):
        """A screenshot to stage instead of this blurred picture; "" when the game has none that is known."""
        for grp in self.model.groups:
            g = self.model.rep(grp)
            if url in _heroes(g):
                shots = (details.cached(g.key) or {}).get("screenshots") or []
                full = shots[0].get("full", "") if shots else ""
                if full:
                    self.__dict__.setdefault("_shot_of", {})[full] = url   # dressed as the picture it stands in for
                return full
        return ""

    def _dressed(self, url, facts):
        """The picture's facts in the clothes of its game: its world, and what only this game has (identity.py)."""
        from .. import identity, themes
        got = themes.dress(facts, *self._kind_of(url))
        about = self.__dict__.setdefault("_about", {}).get(self.__dict__.get("_shot_of", {}).get(url, url))
        return identity.wear(got, identity.of(*about, library=self._titles())) if about else got

    def _titles(self):
        """Every game's title, gone through only if somebody asks: most of the time the look is known already."""
        return (g.extra.get("art_title") or g.title for g in map(self.model.rep, self.model.groups))

    @Slot(result="QVariantList")
    def looks(self):
        """The worlds a game's options offer."""
        from .. import themes
        return sorted(({"label": label, "value": kind} for kind, label in themes.LABELS.items()), key=lambda x: x["label"])

    @Slot(str)
    def lookChanged(self, key):
        """Its options chose another world or emblem: the stage that shows it dresses again."""
        g = self.model.find(key)
        known = self.__dict__.setdefault("_stage_known", {})
        wide = _heroes(g) if g else []
        for url in [*wide, *(shot for shot, of in self.__dict__.get("_shot_of", {}).items() if of in wide)]:
            self.__dict__.setdefault("_kinds", {}).pop(url, None)
            if url in known:
                self.stageReady.emit(url, self._dressed(url, known[url]))

    @Slot(str)
    def anotherEmblem(self, key):
        from .. import identity
        g = self.model.find(key)
        for url in _heroes(g) if g else []:
            self._kind_of(url)
            about = self.__dict__.setdefault("_about", {}).get(url)
            if about:
                identity.another(*about[:5], library=self._titles())
                break
        self.lookChanged(key)

    @Slot(str)
    def resetLook(self, key):
        from .. import identity
        g = self.model.find(key)
        if g:
            identity.reset(g.extra.get("art_title") or g.title)
        self.lookChanged(key)

    def _kind_of(self, url):
        """How the game this wide picture belongs to is dressed (themes.of_game)."""
        from .. import themes
        at, url = self.__dict__.setdefault("_kinds", {}), self.__dict__.get("_shot_of", {}).get(url, url)
        if url not in at:
            for grp in self.model.groups:
                g = self.model.rep(grp)
                if url not in _heroes(g):
                    continue
                tags = g.extra.get("tags") or []
                d = details.cached(g.key) or {}
                title, text = g.extra.get("art_title") or g.title, d.get("description") or g.extra.get("description") or ""
                kind = themes.of_game(tags, title, d.get("genres") or [], text)
                look = game_options.get(g.key).get("look")
                if look in themes.STYLES:
                    kind = (look, *kind[1:])
                self.__dict__.setdefault("_about", {})[url] = (title, kind[0], tags, themes.tag_names(tags), text, bool(d))
                if not d:
                    return kind   # its description is still on its way: looked at again next time
                at[url] = kind
                break
        return at.get(url, ("", False, False))

    letteringReady = Signal(str, str, "QVariantMap")  # logo, title, lettering.py's facts

    @Slot(str, str, result="QVariantMap")
    def lettering(self, url, title):
        """How this game's logo is lettered (its Play button follows it); {} until known (letteringReady
        follows), {"none": True} for a logo that could not be read (it is tried again)."""
        from .. import lettering
        if not url:
            return {}
        known = self.__dict__.setdefault("_letter_known", {})
        at = (url, title)
        if at not in known:
            got = lettering.cached(url, title)
            if got:
                known[at] = lettering.load(got)
        if at in known:
            return known[at]
        pend = self.__dict__.setdefault("_letter_pending", set())
        failed = self.__dict__.setdefault("_letter_failed", set())
        if at not in pend:
            pend.add(at)

            def work():
                try:
                    got = lettering.compute(url, title)
                except Exception:  # noqa: BLE001 - an odd logo: the button keeps the picture's style
                    got = None

                def done():
                    pend.discard(at)
                    if got:
                        failed.discard(at)
                        known[at] = lettering.load(got)
                    else:
                        failed.add(at)
                    self.letteringReady.emit(url, title, got or {"none": True})
                return done
            self._bg(work)
        return {"none": True} if at in failed else {}

    @Slot(str, result="QVariantMap")
    def titleFace(self, kind):
        """How the name of a game without a logo is set, on a stage dressed as this kind."""
        from .. import lettering
        return lettering.load(lettering.of_kind(kind))

    @Slot(str)
    def stagePrepare(self, key):
        """The pointer rests on a game: have its picture looked at before its page opens."""
        g = self.model.find(key)
        urls = _heroes(g) if g else []
        if urls:
            self.stageFacts(urls[0])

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

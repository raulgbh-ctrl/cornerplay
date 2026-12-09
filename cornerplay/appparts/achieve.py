"""Achievements: each game's progress and its list, from Steam, GOG, Epic and Xbox, and the ones
you unlock while you play.

While a game runs (nowPlaying), its achievements are looked at when it starts (what you already
have), every ACH_POLL_MS, and once more a little after it closes. A new one shows as a toast
and a desktop notification, except in Steam's games: Steam shows its own. When the game has
closed, achievementsUnlocked lists the session's (the after-session card shows them).
GOG's games only unlock achievements with comet running beside them (comet.py, session.py).

A part of app.AioLaunch (see appparts/__init__.py)."""
import os

from PySide6.QtCore import QTimer, Signal, Slot

from .. import achievements
from ..config import settings
from ..appcore import _t, _can_notify, _desktop_notify, ui_language


class AchievementsMixin:
    achievementListReady = Signal(str, "QVariantMap")   # key, achievementList()'s answer
    achievementsUnlocked = Signal(str, "QVariantList")  # key, the session's unlocks (items, each with "told")
    ACH_POLL_MS = 60 * 1000
    ACH_FINAL_MS = 15 * 1000  # after a game closes: stores take a moment to record the last unlock

    def _ach_source(self, g):
        """(stored key, fetch) for a game whose achievements can be read here, else (None, why):
        why is "steam_key" (Steam needs the Web API key or a sign-in), "signin" or "" (the
        store has none). fetch runs on a worker; its answer may be {"refused": why}."""
        if not g:
            return None, ""
        if g.store == "xbox" and os.name != "nt":
            tid = g.extra.get("title_id") or ""
            return ("xbox:" + tid, lambda: achievements.xbox_list(tid)) if tid else (None, "")
        if g.store == "gog":
            gog = self.stores.get("gog")
            if not gog or not gog.logged_in():
                return None, "signin"
            return "gog:" + g.id, lambda: achievements.gog_list(gog, g.id)
        if g.store == "epic":
            epic = self.stores.get("epic")
            if not epic or not epic.logged_in():
                return None, "signin"
            return "epic:" + g.id, lambda: _refused_as(self._ach_epic(epic, g), "signin")
        if g.store == "steam":
            from .. import steamweb
            key = settings.get("steam_api_key").strip()
            signed_in = not key and bool((steamweb._load() or {}).get("cookies"))
            if not key and not signed_in:
                return None, "steam_key"
            steamid = settings.get("steam_id").strip() or (self.stores["steam"]._recent_user()[0] or "")
            if not steamid:
                return None, "steam_key"

            def steam():
                token = ""
                if not key:
                    try:
                        token = steamweb.token()
                    except Exception:
                        return {"refused": "steam_key"}  # the sign-in ran out
                return _refused_as(achievements.steam_list(g.id, key, steamid, ui_language(), token), "steam_key")
            return g.id, steam
        return None, ""

    @staticmethod
    def _ach_epic(epic, g):
        """Epic's list with legendary's sign-in, renewed first when it ran out."""
        import time as _time
        from datetime import datetime as _dt
        user = epic._user()
        try:
            ends = _dt.fromisoformat(str(user.get("expires_at") or "").replace("Z", "+00:00")).timestamp()
        except ValueError:
            ends = 0
        if ends and ends < _time.time() + 60:
            from ..stores.base import run as _run
            try:
                _run([epic.tool(), "status"], timeout=60)  # legendary renews its session on the way
            except Exception:
                pass
            user = epic._user()
        ns = g.extra.get("epic_ns") or ""
        return achievements.epic_list(g.id, ns, user.get("account_id") or "", user.get("access_token") or "", ui_language())

    @staticmethod
    def _ach_unit(key):
        """What a game's achievement points are called: Xbox's gamerscore, Epic's XP."""
        return "G" if key.startswith("xbox:") else "XP" if key.startswith("epic:") else ""

    def _comet_prepare(self):
        """Fetch comet (comet.py) ahead of the first GOG game, when you are signed in to GOG and
        it is wanted; quietly, it is tried again at a GOG game's start (session.py)."""
        from .. import comet
        gog = self.stores.get("gog")
        if self.demo or not settings.get("gog_comet") or not comet.supported() or comet.ready() or not gog or not gog.logged_in():
            return

        def work():
            try:
                comet.fetch()
            except Exception:
                pass
        self._bg(work)

    # --- progress: the count on a game's page and the ring on its cover --------------------
    @Slot(str, result="QVariantMap")
    def achievements(self, key):
        """A game's achievement progress ({"done", "total"}; Xbox adds "score", "scoreTotal");
        {} until known (achievementsReady follows)."""
        g = self.model.find(key)
        if self.demo:
            return {"done": 3, "total": 8}
        ck, fetch = self._ach_source(g)
        if not ck:
            return {}
        hit = achievements.cached(ck)
        if hit is not None:
            return hit
        self._ach_fetch(key, fetch)
        return {}

    def _ach_fetch(self, key, fetch):
        """Ask the store in the background; achievementsReady and achievementListReady follow."""
        pend = "ach:" + key
        if pend in self._details_pending:
            return
        self._details_pending.add(pend)

        def work():
            got = fetch()

            def done():
                self._details_pending.discard(pend)
                got_ = got or {}
                why = "offline" if got is None else got_.get("refused") or ""
                if not why:
                    self.achievementsReady.emit(key, {k: v for k, v in got_.items() if k not in ("items", "partial")})
                self.achievementListReady.emit(key, self._ach_answer({} if why else got_, why, self._ach_unit(key)))
            return done
        self._bg(work)

    # --- the list: the Achievements window ------------------------------------------------
    @staticmethod
    def _ach_answer(got, why="", unit=""):
        items = got.get("items") or []
        # Unlocked first, newest first; then the locked ones, the most common first (the next
        # you are likely to get); hidden ones last.
        items = sorted(items, key=lambda a: (not a["done"], -a["time"] if a["done"] else 0,
                                             a.get("hidden", False) and not a["done"], -a.get("rarity", -1)))
        done = sum(1 for a in items if a["done"])
        return {"items": items, "done": done, "total": 0 if got.get("partial") else len(items),
                "partial": bool(got.get("partial")), "score": sum(a.get("points", 0) for a in items if a["done"]),
                "scoreTotal": sum(a.get("points", 0) for a in items), "unit": unit, "why": why}

    @Slot(str, result="QVariantMap")
    def achievementList(self, key):
        """A game's achievements one by one: {"items", "done", "total", "partial", "score",
        "scoreTotal", "unit", "why"}; why says why there are none ("steam_key", "signin",
        "offline", "loading", ""); unit: what score counts ("G", "XP", "").
        What is stored comes at once; a fresh list follows as achievementListReady when it is old."""
        if self.demo:
            return self._ach_answer({"items": self._ach_demo(key)})
        g = self.model.find(key)
        ck, fetch = self._ach_source(g)
        if not ck:
            return self._ach_answer({}, fetch)
        stored = achievements.cached_list(ck, any_age=True)
        if stored is None or achievements.cached_list(ck) is None:
            self._ach_fetch(key, fetch)
        return self._ach_answer(stored or {}, "" if stored is not None else "loading", self._ach_unit(g.key))

    @staticmethod
    def _ach_demo(key):
        """The demo's sample achievements (no store is asked)."""
        names = ["First steps", "Explorer", "Collector", "Night owl", "Speedrunner", "Completionist", "Secret room", "Untouchable"]
        return [{"id": str(i), "name": n, "desc": "A sample achievement for the demo.", "icon": "", "iconLocked": "",
                 "done": i < 3, "time": 1765000000 - i * 86400 if i < 3 else 0, "rarity": [64.2, 41.0, 22.5, 12.1, 6.4, 3.3, 1.8, 0.7][i],
                 "hidden": i == 6, "points": 0, "progress": 0.6 if i == 3 else -1.0} for i, n in enumerate(names)]

    # --- new unlocks while you play ---------------------------------------------------------
    def _ach_playing(self):
        """nowPlayingChanged: start watching games that started, wind down those that closed."""
        watch = self.__dict__.setdefault("_ach_watch", {})
        playing = {p["key"] for p in self._now_playing()}
        if not self.demo and settings.get("ach_watch"):
            for key in playing:
                w = watch.get(key)
                if w:
                    w["ending"] = False  # started again before the last look: one session
                    continue
                g = self.model.find(key)
                ck, fetch = self._ach_source(g)
                if not ck:
                    continue
                stored = achievements.cached_list(ck, any_age=True)
                watch[key] = {"fetch": fetch, "store": g.store, "title": g.title, "base": None,
                              "fallback": (stored or {}).get("items"), "new": [], "ending": False, "busy": False}
                self._ach_poll(key)  # what you already have, fresh: only what comes after is new
        for key in set(watch) - playing:
            if not watch[key]["ending"]:
                watch[key]["ending"] = True
                QTimer.singleShot(self.ACH_FINAL_MS, lambda k=key: self._ach_poll(k, final=True))
        timer = self.__dict__.get("_ach_timer")
        if watch and timer is None:
            timer = self._ach_timer = QTimer(self, interval=self.ACH_POLL_MS)
            timer.timeout.connect(lambda: [self._ach_poll(k) for k, w in list(self._ach_watch.items()) if not w["ending"]])
        if timer is not None:
            (timer.start() if watch else timer.stop())

    def _ach_poll(self, key, final=False):
        w = self.__dict__.get("_ach_watch", {}).get(key)
        if not w or (final and not w["ending"]):
            return
        if w["busy"]:
            if final:  # the last look must happen: try again when this one is done
                QTimer.singleShot(5000, lambda: self._ach_poll(key, final=True))
            return
        w["busy"] = True

        def work():
            got = w["fetch"]()

            def apply():
                w["busy"] = False
                if got is not None and not got.get("refused"):
                    items = got.get("items") or []
                    if w["base"] is None:
                        w["base"] = items
                        # Offline at the start: what was stored is the best guess of what you had.
                        if w["fallback"] is not None:
                            self._ach_new(key, w, achievements.new_unlocks(w["fallback"], items))
                    else:
                        self._ach_new(key, w, achievements.new_unlocks(w["base"], items))
                    self.achievementsReady.emit(key, {k: v for k, v in got.items() if k not in ("items", "partial")})
                    self.achievementListReady.emit(key, self._ach_answer(got, "", self._ach_unit(key)))
                if final and w["ending"]:
                    self._ach_watch.pop(key, None)
                    if w["new"]:
                        self.achievementsUnlocked.emit(key, w["new"])
                    if not self._ach_watch and self.__dict__.get("_ach_timer"):
                        self._ach_timer.stop()
            return apply
        self._bg(work)

    def _ach_new(self, key, w, fresh):
        seen = {a["id"] for a in w["new"]}
        for a in fresh:
            if a["id"] in seen:
                continue
            told = w["store"] != "steam"  # Steam shows its own, in the game
            w["new"].append(dict(a, told=told))
            if not told:
                continue
            msg = _t("Achievement unlocked: %1").replace("%1", a["name"])
            self.toast.emit(msg)
            self._ach_notify(w["title"], msg + (f"\n{a['desc']}" if a.get("desc") else ""))

    def _ach_notify(self, title, body):
        """A desktop notification, the one sign of an unlock over a full-screen game. Cornerplay's
        own do-not-disturb for the game (focus.py) lets it through for a few seconds; one you
        turned on yourself is left alone (the after-session card lists them)."""
        if not _can_notify():
            return
        send = lambda: _desktop_notify(["--app-name=Cornerplay", "--icon=cornerplay", title, body])
        focus = self._focus or {}
        if not focus.get("dnd"):
            return send()
        owner = focus

        def lift():
            from .. import focus as focus_mod
            back = focus_mod.let_through(owner["dnd"], send)
            # Put back while the same game runs; if it closed, focus.end() has restored it already.
            if not back:
                return None
            return lambda: QTimer.singleShot(6000, lambda: self._focus is owner and self._bg(lambda: (back(), None)[1]))
        self._bg(lift)


def _refused_as(got, why):
    """A store's {"refused": True} as {"refused": why}, the reason the window shows."""
    return {"refused": why} if isinstance(got, dict) and got.get("refused") else got

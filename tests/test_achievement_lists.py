"""Achievements one by one (achievements.py) and the ones unlocked while playing (appparts/achieve.py)."""
from types import SimpleNamespace as NS

from PySide6.QtCore import QObject, Signal

from cornerplay import achievements
from cornerplay.appparts import achieve
from cornerplay.appparts.achieve import AchievementsMixin


class Resp:
    def __init__(self, data, status=200):
        self._data, self.status_code, self.ok = data, status, status < 400
    def json(self): return self._data
    def raise_for_status(self): pass


def test_steam_list_joins_the_schema_and_rarity(monkeypatch):
    achievements._steam_meta.clear()
    langs = []

    def get(url, params=None, timeout=None, headers=None):
        if url == achievements.API:
            langs.append(params["l"])
            return Resp({"playerstats": {"success": True, "achievements": [
                {"apiname": "A", "achieved": 1, "unlocktime": 1700000000, "name": "Alpha", "description": "First"},
                {"apiname": "B", "achieved": 0, "unlocktime": 0, "name": "Beta", "description": ""}]}})
        if url == achievements.SCHEMA:
            return Resp({"game": {"availableGameStats": {"achievements": [
                {"name": "A", "icon": "a.jpg", "icongray": "a-grey.jpg", "hidden": 0},
                {"name": "B", "icon": "b.jpg", "icongray": "b-grey.jpg", "hidden": 1, "displayName": "Beta"}]}}})
        assert url == achievements.GLOBAL
        return Resp({"achievementpercentages": {"achievements": [{"name": "A", "percent": "84.53"}, {"name": "B", "percent": 2}]}})
    monkeypatch.setattr(achievements.requests, "get", get, raising=False)
    got = achievements.steam_list("620", "key", "7656", "ro")
    assert (got["done"], got["total"]) == (1, 2)
    a, b = got["items"]
    assert a == {"id": "A", "name": "Alpha", "desc": "First", "icon": "a.jpg", "iconLocked": "a-grey.jpg",
                 "done": True, "time": 1700000000, "rarity": 84.5, "hidden": False, "points": 0, "progress": -1.0}
    assert b["hidden"] and not b["done"] and b["time"] == 0 and b["rarity"] == 2.0
    assert achievements.cached("620")["total"] == 2 and achievements.progress("620") == 0.5
    assert achievements.cached_list("620")["items"] == got["items"]
    assert achievements.fetch("620", "key", "7656") == {"done": 1, "total": 2}  # the old answer, unchanged
    assert langs == ["romanian", "english"]  # the interface's language; fetch() has none


def test_gog_that_shows_only_your_unlocks_has_no_total(monkeypatch):
    from cornerplay.config import CACHE_DIR, write_json
    write_json(CACHE_DIR / "gog_user.json", {"galaxyUserId": "1"})
    write_json(achievements.GOG_CLIENTS, {"9": {"id": "c", "secret": "s"}})

    def get(url, params=None, headers=None, timeout=None):
        if url == "https://auth.gog.com/token":
            return Resp({"access_token": "t"})
        return Resp({"achievements_mode": "only_unlocked_visible", "items": [
            {"achievement_key": "k1", "name": "Saved it", "description": "d", "image_url_unlocked": "u.jpg",
             "image_url_locked": "l.jpg", "date_unlocked": "2026-03-01T10:00:00+00:00", "rarity": 47.6, "visible": True}]})
    monkeypatch.setattr(achievements.requests, "get", get, raising=False)
    store = NS(logged_in=lambda: True, _creds=lambda: {"refresh_token": "r"})
    got = achievements.gog_list(store, "9")
    assert got["partial"] and got["done"] == 1 and "total" not in got
    assert got["items"][0]["time"] > 0 and got["items"][0]["icon"] == "u.jpg"
    assert achievements.progress("gog:9") == -1.0  # no ring: how many there are is unknown
    assert AchievementsMixin._ach_answer(achievements.cached_list("gog:9"))["total"] == 0


def test_xbox_items_read_both_shapes():
    flat = achievements._xbox_item({"id": 1, "name": "N", "state": "Unlocked", "gamerscore": 20,
                                    "timeUnlocked": "2026-01-02T03:04:05Z", "rarity": {"currentPercentage": 12.34}})
    assert flat["done"] and flat["points"] == 20 and flat["time"] > 0 and flat["rarity"] == 12.3
    service = achievements._xbox_item({"id": "2", "name": "M", "progressState": "NotStarted", "isSecret": True,
                                       "lockedDescription": "???", "description": "real",
                                       "mediaAssets": [{"type": "Icon", "url": "i.png"}],
                                       "progression": {"timeUnlocked": "0001-01-01T00:00:00Z"}})
    assert not service["done"] and service["time"] == 0 and service["hidden"] and service["icon"] == "i.png"
    assert service["desc"] == "???"


def test_new_unlocks():
    a = lambda i, done: {"id": i, "done": done}
    assert achievements.new_unlocks([a("1", True), a("2", False)], [a("1", True), a("2", True), a("3", False)]) == [a("2", True)]
    assert achievements.new_unlocks(None, [a("1", True)]) == [a("1", True)]


def _item(i, done):
    return {"id": i, "name": "Ach " + i, "desc": "", "icon": "", "iconLocked": "", "done": done,
            "time": 1 if done else 0, "rarity": -1.0, "hidden": False, "points": 0}


class Watcher(QObject, AchievementsMixin):
    toast = Signal(str)
    achievementsReady = Signal(str, "QVariantMap")

    def __init__(self, games):
        super().__init__()
        self.demo = False
        self._details_pending = set()
        self.playing = []
        self.games = games
        self.model = NS(find=lambda k: self.games.get(k))
        self.stores = {}

    def _now_playing(self):
        return [{"key": k} for k in self.playing]

    def _bg(self, fn, pool=None):  # at once, on this thread
        done = fn()
        if done:
            done()


def test_unlocks_while_playing_are_told_and_listed_after(monkeypatch):
    monkeypatch.setattr(achieve, "_can_notify", lambda: False)
    lists = {"gog:5": [_item("1", True), _item("2", False), _item("3", False)],
             "620": [_item("a", False)]}
    w = Watcher({"gog:5": NS(store="gog", id="5", title="Ghost", extra={}),
                 "steam:620": NS(store="steam", id="620", title="Portal", extra={})})
    monkeypatch.setattr(w, "_ach_source", lambda g: (("gog:5" if g.store == "gog" else "620"),
                                                     lambda ck=("gog:5" if g.store == "gog" else "620"): {"items": [dict(x) for x in lists[ck]]}))
    toasts, after = [], []
    w.toast.connect(toasts.append)
    w.achievementsUnlocked.connect(lambda k, items: after.append((k, [a["name"] for a in items], [a["told"] for a in items])))

    w.playing = ["gog:5", "steam:620"]
    w._ach_playing()           # the start: what you already have, nothing told
    assert toasts == [] and set(w._ach_watch) == {"gog:5", "steam:620"}

    lists["gog:5"][1]["done"] = True
    lists["620"][0]["done"] = True
    w._ach_poll("gog:5"); w._ach_poll("steam:620")
    assert toasts == ["Achievement unlocked: Ach 2"]   # Steam's: Steam shows its own
    w._ach_poll("gog:5")
    assert len(toasts) == 1                           # told once

    lists["gog:5"][2]["done"] = True                   # the last one, as the game closes
    w.playing = []
    w._ach_playing()
    w._ach_poll("gog:5", final=True); w._ach_poll("steam:620", final=True)
    assert sorted(after) == [("gog:5", ["Ach 2", "Ach 3"], [True, True]), ("steam:620", ["Ach a"], [False])]
    assert w._ach_watch == {} and not w._ach_timer.isActive()


def test_a_game_started_again_before_the_last_look_is_one_session(monkeypatch):
    w = Watcher({"gog:5": NS(store="gog", id="5", title="Ghost", extra={})})
    monkeypatch.setattr(w, "_ach_source", lambda g: ("gog:5", lambda: {"items": [_item("1", False)]}))
    after = []
    w.achievementsUnlocked.connect(lambda k, items: after.append(k))
    w.playing = ["gog:5"]; w._ach_playing()
    w.playing = []; w._ach_playing()
    w.playing = ["gog:5"]; w._ach_playing()
    w._ach_poll("gog:5", final=True)               # the closed session's last look comes late: ignored
    assert "gog:5" in w._ach_watch and after == []


def test_the_list_says_why_it_is_empty():
    w = Watcher({"amazon:1": NS(store="amazon", id="1", title="A", extra={})})
    assert w.achievementList("amazon:1")["why"] == ""        # Amazon has none to read
    w.stores = {"gog": NS(logged_in=lambda: False)}
    w.games["gog:2"] = NS(store="gog", id="2", title="G", extra={})
    assert w.achievementList("gog:2")["why"] == "signin"
    d = AchievementsMixin._ach_answer({"items": [_item("1", False), _item("2", True)]})
    assert [a["id"] for a in d["items"]] == ["2", "1"] and (d["done"], d["total"]) == (1, 2)


# --- Epic, Steam's sign-in, Xbox's progress -------------------------------------------------
def test_epic_list_reads_definitions_and_your_unlocks(monkeypatch):
    calls = []

    def post(url, json=None, headers=None, timeout=None):
        assert url == achievements.EPIC_GRAPHQL and "EpicGamesLauncher" in headers["User-Agent"]
        calls.append(headers.get("Authorization"))
        q = json["query"]
        if "productAchievementsRecordBySandbox" in q:
            assert 'sandboxId: "ns1"' in q
            return Resp({"data": {"Achievement": {"productAchievementsRecordBySandbox": {"productId": "p1", "achievements": [
                {"achievement": {"name": "Act1", "hidden": True, "unlockedDisplayName": "The Wait", "lockedDisplayName": "???",
                                 "unlockedDescription": "Act I", "unlockedIconLink": "https://u", "lockedIconLink": "https://l",
                                 "XP": 50, "rarity": {"percent": 7}}},
                {"achievement": {"name": "Act2", "hidden": False, "unlockedDisplayName": "", "lockedDisplayName": "The Ascent",
                                 "unlockedDescription": "", "lockedDescription": "Act II", "XP": 10, "rarity": {"percent": 4.5}}}]}}}})
        assert 'epicAccountId: "acc"' in q and 'productId: "p1"' in q
        return Resp({"data": {"PlayerProfile": {"playerProfile": {"productAchievements": {
            "__typename": "PlayerProductAchievementsResponseSuccess", "data": {"playerAchievements": [
                {"playerAchievement": {"achievementName": "Act1", "unlocked": True, "unlockDate": "2022-05-22T07:39:26.283Z"}},
                {"playerAchievement": {"achievementName": "Act2", "unlocked": False, "progress": 0.25}}]}}}}}})
    monkeypatch.setattr(achievements.requests, "post", post, raising=False)
    got = achievements.epic_list("Game1", "ns1", "acc", "tok")
    assert calls == [None, "bearer tok"]  # what a game has is public; what you have is asked as you
    a, b = got["items"]
    assert (a["name"], a["done"], a["points"], a["rarity"], a["hidden"]) == ("The Wait", True, 50, 7.0, True)
    assert a["time"] > 0 and b["name"] == "The Ascent" and b["desc"] == "Act II" and b["progress"] == 0.25
    assert (got["done"], got["total"]) == (1, 2) and achievements.progress("epic:Game1") == 0.5


def test_epic_never_played_and_ran_out(monkeypatch):
    def post(url, json=None, headers=None, timeout=None):
        if "productAchievementsRecordBySandbox" in json["query"]:
            return Resp({"data": {"Achievement": {"productAchievementsRecordBySandbox": {
                "productId": "p", "achievements": [{"achievement": {"name": "A", "unlockedDisplayName": "A"}}]}}}})
        return Resp({"data": {"PlayerProfile": {"playerProfile": {"productAchievements": {"__typename": "ServiceError"}}}}})
    monkeypatch.setattr(achievements.requests, "post", post, raising=False)
    got = achievements.epic_list("G", "ns", "acc", "tok")
    assert got["done"] == 0 and got["total"] == 1     # never played: nothing unlocked yet
    monkeypatch.setattr(achievements.requests, "post", lambda *a, **k: Resp({}, status=401), raising=False)
    assert achievements.epic_list("G", "ns", "acc", "tok") == {"refused": True}
    assert achievements.epic_list("G", "", "acc", "tok") is None  # no namespace: not asked


def test_steam_without_a_key_uses_the_sign_in(monkeypatch):
    seen = []

    def get(url, params=None, timeout=None, headers=None):
        seen.append(dict(params))
        return Resp({}, status=403)
    monkeypatch.setattr(achievements.requests, "get", get, raising=False)
    assert achievements.steam_list("1", "", "7656", token="t") == {"refused": True}
    assert seen[0]["access_token"] == "t" and "key" not in seen[0]
    assert achievements.fetch("1", "k", "7656") is None


def test_xbox_backend_progress():
    a = achievements._xbox_item({"id": "x", "name": "N", "state": "in-progress", "progress": 40, "gamerscore": 15,
                                 "iconUrl": "https://images-eds-ssl.xboxlive.com/i", "secret": False})
    assert not a["done"] and a["progress"] == 0.4 and a["icon"].startswith("https://images-eds") and a["points"] == 15


def test_refusals_say_what_to_do():
    w = Watcher({"steam:1": NS(store="steam", id="1", title="S", extra={})})
    got = []
    w.achievementListReady.connect(lambda k, d: got.append(d["why"]))
    w._ach_fetch("steam:1", lambda: {"refused": "steam_key"})
    assert got == ["steam_key"]
    assert AchievementsMixin._ach_unit("epic:x") == "XP" and AchievementsMixin._ach_unit("xbox:x") == "G"


# --- unlocks through Cornerplay's do-not-disturb (focus.py) ---------------------------------
def test_dnd_lets_one_notification_through_when_it_is_cornerplays(monkeypatch):
    from cornerplay import focus
    flags = []
    monkeypatch.setattr(focus, "_ryoku_flags", lambda change=None: flags.append(change) or {})
    monkeypatch.setattr(focus.time if hasattr(focus, "time") else __import__("time"), "sleep", lambda s: None)
    sent = []
    back = focus.let_through({"ryoku": True}, lambda: sent.append(1))
    assert sent == [1] and flags == [{"dnd": False}]
    back()
    assert flags[-1] == {"dnd": True}
    assert focus.let_through({"mako": True}, lambda: sent.append(2)) is None   # mako would show everything it held
    assert focus.let_through({}, lambda: sent.append(3)) is None              # yours: left alone
    assert sent == [1]


def test_unlock_notification_goes_through_cornerplays_dnd(monkeypatch):
    from cornerplay import focus
    monkeypatch.setattr(achieve, "_can_notify", lambda: True)
    posted = []
    monkeypatch.setattr(achieve, "_desktop_notify", lambda args: posted.append(args[-1]))
    lifted = []
    monkeypatch.setattr(focus, "let_through", lambda undo, send: (lifted.append(undo), send(), (lambda: None))[2])
    w = Watcher({})
    w._focus = None
    w._ach_notify("Game", "Achievement unlocked: A")
    assert posted == ["Achievement unlocked: A"] and lifted == []
    w._focus = {"dnd": {"ryoku": True}}
    w._ach_notify("Game", "Achievement unlocked: B")
    assert lifted == [{"ryoku": True}] and posted[-1] == "Achievement unlocked: B"


# --- comet (GOG) ------------------------------------------------------------------------
def test_comet_signs_in_through_a_link_and_registers_its_service(tmp_path, monkeypatch):
    import os
    from cornerplay import comet
    monkeypatch.setattr(comet, "HOME", tmp_path / "comet")
    monkeypatch.setattr(comet, "FOLDER", tmp_path / "comet" / comet.VERSION)
    auth = tmp_path / "gog_auth.json"
    auth.write_text("{}")
    view = comet.auth_view(auth)
    link = os.path.join(view, "heroic", "gog_store", "auth.json")
    assert os.path.realpath(link) == str(auth) and oct(os.stat(view).st_mode & 0o777) == "0o700"
    assert comet.auth_view(auth) == view  # again: the same link
    svc = comet.FOLDER / "dummy-service"
    svc.mkdir(parents=True)
    for n in ("install-dummy-service.bat", "GalaxyCommunication.exe"):
        (svc / n).write_text("x")
    argv = comet.install_service_argv("/usr/bin/umu-run")
    assert argv[:3] == ["/usr/bin/umu-run", "cmd", "/c"] and argv[3].startswith("Z:\\") and argv[3].endswith("\\install-dummy-service.bat")
    prefix = tmp_path / "pfx"
    assert not comet.service_installed(prefix)
    (prefix / comet.REDISTS).mkdir(parents=True)
    (prefix / comet.REDISTS / "GalaxyCommunication.exe").write_text("x")
    assert comet.service_installed(prefix)
    assert "--from-heroic" in comet.command("me") and "--quit" in comet.command("me")


def test_a_gog_game_starts_without_comet_when_it_is_off(monkeypatch, tmp_path):
    from cornerplay import session
    from cornerplay.config import settings
    from cornerplay.stores.base import Game
    real = settings.get
    monkeypatch.setattr(settings, "get", lambda k, *a: False if k == "gog_comet" else real(k, *a))
    assert session._comet_start(Game(store="gog", id="1", title="T"), {}, str(tmp_path / "g.log")) is None
    session._comet_stop(None)

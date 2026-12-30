"""Store apps kept out of sight while their games start, and Steam's own downloads listed."""
from cornerplay import hypr, launcherhide as lh


def _fake(monkeypatch, wins):
    moves, closed = [], []
    monkeypatch.setattr(hypr, "clients", lambda: wins)
    monkeypatch.setattr(hypr, "lua", lambda: False)
    monkeypatch.setattr(hypr, "workspace", lambda: "2")
    monkeypatch.setattr(hypr, "focus_window", lambda a: True)

    def move(a, ws, silent=True):
        moves.append((a, ws))
        next(w for w in wins if w["address"] == a)["workspace"] = {"name": ws}
        return True
    monkeypatch.setattr(hypr, "move_window", move)
    monkeypatch.setattr(hypr, "close_window", lambda a: closed.append(a) or True)
    return moves, closed


def test_steam_windows_hidden_but_never_its_games(monkeypatch):
    spec = lh.get("steam")
    wins = [{"address": "main", "class": "steam", "title": "Steam", "workspace": {"name": "1"}},
            {"address": "game", "class": "steam_app_620", "title": "Portal 2", "workspace": {"name": "1"}},
            {"address": "guard", "class": "steam", "title": "Steam Guard - Computer Authorization Required",
             "workspace": {"name": "1"}}]
    moves, closed = _fake(monkeypatch, wins)
    assert lh.park(spec) == 1 and moves == [("main", spec.place)]
    assert lh.asking(spec)["address"] == "guard"
    lh.put_away(spec)  # Steam opened only for the game: its hidden window closes (to the tray)
    assert closed == ["main"]


def test_a_hidden_window_that_raises_itself_stays_hidden(monkeypatch):
    """Steam raises its main window as a game starts. With misc:focus_on_activate on, Hyprland then
    opened the hidden workspace over everything, Steam in it, until the game's window was seen."""
    rules = []
    monkeypatch.setattr(hypr, "lua", lambda: True)
    monkeypatch.setattr(hypr, "window_rule", lambda name, match, **props: rules.append((match, props)) or True)
    spec = lh.get("steam")
    assert lh.rule(spec, True)
    assert rules[0][0] == {"class": "(?i)^(steam)$"} and rules[0][1]["focus_on_activate"] is False


def test_windows_open_before_stay_where_they_are(monkeypatch):
    spec = lh.get("steam")
    wins = [{"address": "main", "class": "steam", "title": "Steam", "workspace": {"name": "1"}}]
    moves, closed = _fake(monkeypatch, wins)
    h = lh.Hider(spec)
    assert h.was_open and lh.park(spec, h.keep) == 0
    wins.append({"address": "dlg", "class": "Steam", "title": "Launching", "workspace": {"name": "1"}})
    assert lh.park(spec, h.keep) == 1
    h.finish()
    assert closed == [] and moves[-1] == ("dlg", "2")  # back on screen, quietly


def test_hider_hides_while_the_game_runs_and_brings_it_back_after(monkeypatch):
    import time
    spec = lh.get("prism")
    wins = []
    moves, _closed = _fake(monkeypatch, wins)
    h = lh.Hider(spec, poll=0.01).start()  # not open before: it appears once the game is started
    wins.append({"address": "p", "class": "org.prismlauncher.PrismLauncher", "title": "Prism Launcher",
                 "workspace": {"name": "1"}})
    for _ in range(200):
        if moves:
            break
        time.sleep(0.01)
    h.finish()
    assert moves[0] == ("p", spec.place) and moves[-1] == ("p", "2")


def test_hiding_goes_on_until_the_games_window_is_up(monkeypatch):
    """Steam raised its window when the game's process was up but its window not yet, after the
    5 s the hider kept watch for: the Steam window showed right before the game."""
    import time
    spec = lh.get("steam")
    wins = []
    moves, _closed = _fake(monkeypatch, wins)
    monkeypatch.setattr(lh, "AFTER_UP", 0.05)
    monkeypatch.setattr(lh, "WINDOW_SETTLE", 0.1)
    monkeypatch.setattr(lh, "WINDOW_WAIT", 10)
    up = {"process": False, "window": False}
    h = lh.Hider(spec, started=lambda: up["process"], shown=lambda: up["window"], poll=0.01).start()
    up["process"] = True
    time.sleep(0.4)  # well past AFTER_UP: without a window to wait for, the hider would have stopped
    assert h._thread.is_alive()
    wins.append({"address": "late", "class": "steam", "title": "Steam", "workspace": {"name": "1"}})
    for _ in range(200):
        if moves:
            break
        time.sleep(0.01)
    assert moves and moves[0] == ("late", spec.place)  # hidden, though the process had been up for a while
    up["window"] = True
    h._thread.join(timeout=5)
    assert not h._thread.is_alive()  # and it stops a moment after the game's window
    h.finish()


def test_hider_without_a_window_to_watch_stops_soon_after_the_game_is_up(monkeypatch):
    spec = lh.get("steam")
    _fake(monkeypatch, [])
    monkeypatch.setattr(lh, "AFTER_UP", 0.05)
    h = lh.Hider(spec, started=lambda: True, poll=0.01).start()  # Windows, or a game whose window cannot be seen
    h._thread.join(timeout=5)
    assert not h._thread.is_alive()
    h.finish()


def test_steam_download_state():
    from cornerplay.stores.steam import download_state
    assert download_state({"StateFlags": "4"}) == {}
    assert download_state({"StateFlags": "1026", "BytesToDownload": "200", "BytesDownloaded": "50",
                           "buildid": "0"}) == {"kind": "install", "progress": 25.0}
    assert download_state({"StateFlags": "1030", "BytesToDownload": "100", "BytesDownloaded": "100",
                           "buildid": "123"})["kind"] == "update"
    assert download_state({"StateFlags": str(1026 | 512), "BytesToDownload": "1"}) == {}  # paused in Steam
    assert download_state({"StateFlags": "x"}) == {}


def test_windows_hides_by_program(monkeypatch):
    from cornerplay import winwindows
    monkeypatch.setattr(lh, "WINDOWS", True)
    state = {1: "desktop", 2: "desktop", 3: "desktop"}
    progs = {1: "steamwebhelper.exe", 2: "notepad.exe", 3: "steamwebhelper.exe"}
    titles = {1: "Steam", 2: "notes", 3: "Steam Guard"}
    monkeypatch.setattr(winwindows, "clients", lambda: [
        {"address": h, "class": progs[h], "title": titles[h], "workspace": {"name": state[h]}} for h in state])
    monkeypatch.setattr(winwindows, "hide", lambda h: state.__setitem__(h, winwindows.HIDDEN) or True)
    monkeypatch.setattr(winwindows, "show", lambda h, focus=True: state.__setitem__(h, "desktop") or True)
    closed = []
    monkeypatch.setattr(winwindows, "close", lambda h: closed.append(h) or True)
    spec = lh.get("steam")
    assert lh.get("xbox") is None  # the Xbox app is left alone on Windows
    assert lh.park(spec) == 1 and state == {1: "hidden", 2: "desktop", 3: "desktop"}
    assert lh.asking(spec)["address"] == 3
    assert lh.rule(spec, True) is False
    lh.put_away(spec)
    assert closed == [1]


def test_steam_games_started_from_the_app_get_a_hider(monkeypatch):
    """Steam is not started through session.py, so nothing hid its "Launching..." window: the app does."""
    import types
    from cornerplay.appparts.launch import LaunchMixin as holder
    made = []

    class FakeHider:
        def __init__(self, spec, started=None, on_need=None, shown=None, **kw):
            made.append((spec.store, started, on_need, shown))
            self.finished = False

        def start(self):
            return self

        def finish(self):
            self.finished = True
    monkeypatch.setattr(lh, "Hider", FakeHider)
    monkeypatch.setattr(lh, "available", lambda: True)
    toasts = []
    me = types.SimpleNamespace(_worker_toast=types.SimpleNamespace(emit=toasts.append))
    game = types.SimpleNamespace(store="steam", id="620", title="Portal 2")
    holder._hide_steam(me, game)
    assert [m[0] for m in made] == ["steam"] and made[0][3] is not None  # a window to wait for (Linux)
    made[0][2]("Steam Guard")
    assert toasts == ["Steam needs you (Steam Guard) before Portal 2 can start"]
    holder._hide_steam(me, types.SimpleNamespace(store="epic", id="x", title="E"))   # other stores: session.py's job
    holder._hide_steam(me, types.SimpleNamespace(store="steam", id="abc", title="Shortcut"))  # not a Steam app id
    assert len(made) == 1


def test_a_stream_closes_steams_main_window_and_nothing_else(monkeypatch):
    """Moonshine keeps any Steam window in front of Cornerplay, and there is no Hyprland to hide it."""
    titles, closed = {"1": "Steam", "2": "Steam Guard", "3": ""}, []

    def xdotool(*args):
        if args[0] == "search":
            return "\n".join(titles)
        return titles.get(args[1], "")
    monkeypatch.setattr(lh, "_xdotool", xdotool)
    monkeypatch.setattr(lh, "_close_x11", lambda wid: (closed.append(wid), titles.pop(str(wid))))
    monkeypatch.setattr(lh.shutil, "which", lambda n: "/usr/bin/" + n)
    monkeypatch.delenv("MOONSHINE_CLIENT_WIDTH", raising=False)
    lh.clear_stream(lh.get("steam"), seconds=0.05, poll=0.01)
    assert closed == []  # on the desktop: not its business
    monkeypatch.setenv("MOONSHINE_CLIENT_WIDTH", "1920")
    monkeypatch.setenv("HYPRLAND_INSTANCE_SIGNATURE", "handed-down")
    assert not hypr.running()
    lh.clear_stream(lh.get("steam"), seconds=0.05, poll=0.01)
    assert closed == [1]

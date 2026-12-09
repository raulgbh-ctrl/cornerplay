"""Battle.net: product.db states, the registered uninstaller, following the game's own process."""
import struct
import subprocess
import time
import types

from cornerplay.stores import battlenet as B


def _v(n):
    out = b""
    while True:
        b, n = n & 0x7F, n >> 7
        out += bytes([b | (0x80 if n else 0)])
        if not n:
            return out


def _f(num, val):
    if isinstance(val, bool) or isinstance(val, int):
        return _v(num << 3) + _v(int(val))
    if isinstance(val, float):
        return _v(num << 3 | 1) + struct.pack("<d", val)
    val = val.encode() if isinstance(val, str) else val
    return _v(num << 3 | 2) + _v(len(val)) + val


def _product(uid, code, path, installed, playable, done, progress, version="1.0"):
    base = _f(1, installed) + _f(2, playable) + _f(3, done) + _f(7, version)
    state = _f(1, base) + _f(4, _f(2, progress))
    return _f(1, _f(1, uid) + _f(2, code) + _f(3, _f(1, path)) + _f(4, state))


def test_product_states(tmp_path):
    db = tmp_path / "product.db"
    db.write_bytes(_product("pro", "Pro", "C:/Program Files (x86)/Overwatch", True, True, True, 1.0, "2.15")
                   + _product("fenris", "Fen", "C:/Program Files (x86)/Diablo IV", False, False, False, 0.42)
                   + _product("wow", "WoW", "C:/Program Files (x86)/World of Warcraft", True, True, False, 0.5))
    got = {p["uid"]: p for p in B.products(str(db))}
    assert got["pro"]["playable"] and got["pro"]["busy"] is None and got["pro"]["version"] == "2.15"
    assert not got["fenris"]["playable"] and got["fenris"]["busy"] == {"kind": "install", "progress": 42.0}
    assert got["wow"]["playable"] and got["wow"]["busy"] == {"kind": "update", "progress": 50.0}
    assert B.read_product_db(str(db))[0] == ("pro", "Pro", "C:/Program Files (x86)/Overwatch")


def test_uid_for_game_page_and_moved_titles(tmp_path, monkeypatch):
    assert B.UID_BY_LAUNCH["fen"] == "fenris" and B.UID_BY_LAUNCH["wtcg"] == "hs_beta"
    monkeypatch.setattr(B, "OWNED_FILE", tmp_path / "owned.json")
    games = B.save_owned({"games": [{"titleId": 1146311730, "localizedGameName": "Destiny 2"},
                                    {"titleId": 4613486, "localizedGameName": "Diablo IV"}]})
    assert [g["title"] for g in games] == ["Diablo IV"]


def test_uninstaller_from_registry(tmp_path):
    (tmp_path / "system.reg").write_text(
        '[Software\\\\Wow6432Node\\\\Microsoft\\\\Windows\\\\CurrentVersion\\\\Uninstall\\\\Overwatch] 1\n'
        '"UninstallString"="\\"C:\\\\ProgramData\\\\Battle.net\\\\Agent\\\\Blizzard Uninstaller.exe\\" '
        '--lang=enUS --uid=pro --displayname=\\"Overwatch\\""\n')
    assert B.uninstall_argv(str(tmp_path), "pro") == [
        "C:\\ProgramData\\Battle.net\\Agent\\Blizzard Uninstaller.exe", "--lang=enUS", "--uid=pro", "--displayname=Overwatch"]
    assert B.uninstall_argv(str(tmp_path), "wow") == []


def test_watch_follows_the_game_not_the_launcher(monkeypatch):
    """Battle.net's starter exits at once; the game (argv0 in its folder) runs on, then closes."""
    starter = subprocess.Popen(["true"])
    game = subprocess.Popen(["bash", "-c", 'exec -a "C:\\Games\\Overwatch\\Overwatch.exe" sleep 3'])
    store = types.SimpleNamespace(product_db=lambda: "/nonexistent", linux_path=lambda p: p, prefix=lambda: "/nonexistent")
    g = types.SimpleNamespace(id="pro", extra={"uid": "pro"}, install_path="C:/Games/Overwatch")
    seen = []
    t0 = time.time()
    started, ended = B.watch(store, g, starter, seen.append, poll=0.2, grace=0.5)
    game.wait()
    assert started and ended >= started and seen and seen[0] == [game.pid]
    assert 2 <= time.time() - t0 < 10


def test_watch_gives_up_when_battlenet_closes_without_the_game(monkeypatch):
    starter = subprocess.Popen(["true"])
    store = types.SimpleNamespace(product_db=lambda: "/nonexistent", linux_path=lambda p: p, prefix=lambda: "/nonexistent")
    g = types.SimpleNamespace(id="pro", extra={}, install_path="/nonexistent/Overwatch")
    clock = [0.0]
    monkeypatch.setattr(B, "launcher_running", lambda s: False)  # not this PC's real Battle.net
    monkeypatch.setattr(time, "time", lambda: clock[0])
    monkeypatch.setattr(time, "sleep", lambda s: clock.__setitem__(0, clock[0] + s))
    assert B.watch(store, g, starter, lambda p: None, poll=5) == (0.0, 0.0)
    assert clock[0] < 60


def test_hide_parks_quiet_windows_and_shows_the_one_asking(monkeypatch):
    from cornerplay import bnethide, hypr
    wins = [{"address": "a", "class": bnethide.CLASS, "title": "Battle.net", "workspace": {"name": "1"}},
            {"address": "b", "class": bnethide.CLASS, "title": "Battle.net Login", "workspace": {"name": bnethide.PLACE}},
            {"address": "c", "class": "kitty", "title": "shell", "workspace": {"name": "1"}}]
    moves = []
    monkeypatch.setattr(hypr, "clients", lambda: wins)
    monkeypatch.setattr(hypr, "move_window", lambda a, ws, silent=True: moves.append((a, ws)) or True)
    monkeypatch.setattr(hypr, "focus_window", lambda a: True)
    monkeypatch.setattr(hypr, "workspace", lambda: "3")
    assert bnethide.park() == 1 and moves == [("a", bnethide.PLACE)]
    assert bnethide.asking()["address"] == "b"
    moves.clear()
    bnethide.show(bnethide.asking())
    assert moves == [("b", "3")]


def test_launch_without_battlenet_for_wow(tmp_path, monkeypatch):
    from cornerplay.stores.base import Game
    exe = tmp_path / "_retail_" / "Wow.exe"
    exe.parent.mkdir()
    exe.write_text("")
    g = Game(store="battlenet", id="wow", title="World of Warcraft", installed=True, install_path=str(tmp_path),
             extra={"uid": "wow", "launch": "WoW"})
    s = B.BattleNet()
    monkeypatch.setattr(s, "launcher_exe", lambda: "/x/Battle.net.exe")
    monkeypatch.setattr(B, "wrapper_argv", lambda gamescope=True: ["umu-run"])  # CI has no umu-launcher
    monkeypatch.setattr(s, "env", lambda: {})
    monkeypatch.setattr(B.game_options, "get", lambda k: {"bnet_direct": True})
    assert s.launch(g).argv[-1] == str(exe)
    monkeypatch.setattr(B.game_options, "get", lambda k: {})
    monkeypatch.setattr(B, "keep_signed_in", lambda p: None)
    assert s.launch(g).argv[-1] == "--exec=launch WoW"


def test_agent_progress_from_log(tmp_path):
    """product.db stays at 0 while Battle.net downloads; the Agent's log (CRLF) has the live figure."""
    logs = tmp_path / "Agent.9886" / "Logs"
    logs.mkdir(parents=True)
    now = time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime())

    def reply(stamp, progress):
        return (f"[I {stamp}.0555] Request GET /install/ark \r\nResponse 200 (0.2570 ms): {{\r\n"
                f'  "download_rate": 107871567,\r\n  "estimated_time_in_sec": 622,\r\n'
                f'  "paused": false,\r\n  "progress": {progress},\r\n  "product_family": "ark"\r\n}}\r\n')
    (logs / "Agent-20261209T141237.log").write_text(
        reply("2026-12-09 14:18:48", 0.29) + reply(now, 0.4) + f"[I {now}.0600] Request GET /install/ark \r\nResponse 200 (0.1 ms): {{\r\n  \"progr",
        newline="")
    got = B.agent_progress(str(tmp_path / "product.db"))
    assert got == {"ark": {"progress": 0.4, "paused": False, "speed": 107871567.0, "eta": 622}}
    # An old reply (the Agent stopped answering): its progress still, no speed or time left.
    (logs / "Agent-20261209T141237.log").write_text(reply("2026-12-09 14:18:48", 0.29), newline="")
    assert B.agent_progress(str(tmp_path / "product.db"))["ark"] == {"progress": 0.29, "paused": False, "speed": 0.0, "eta": None}


def test_save_backups_look_in_the_battlenet_prefix():
    """Battle.net games share the app's prefix: their saves are found (and restored) there."""
    from cornerplay import savebackup
    from cornerplay.runner import prefix_path
    g = types.SimpleNamespace(store="battlenet", id="ark", install_path="", title="The Outer Worlds 2", extra={})
    pfx = prefix_path("battlenet", "launcher")
    assert savebackup.prefix_for(g) == pfx
    save = pfx + "/drive_c/users/steamuser/Saved Games/TheOuterWorlds2/slot1.sav"
    port = savebackup.portable(save, g)
    assert port == "<prefix>/drive_c/users/steamuser/Saved Games/TheOuterWorlds2/slot1.sav"
    assert savebackup.local_path(port, g) == save


def test_live_progress_overrides_stale_product_db(tmp_path, monkeypatch):
    """product.db says 0% while Battle.net downloads: the Agent's figure wins, and once the
    download is done (1.0) but the game is not playable yet, a spinner instead of 0%."""
    db = tmp_path / "product.db"
    db.write_bytes(_product("ark", "ark", "C:/Program Files (x86)/The Outer Worlds 2", False, False, False, 0.0, ""))
    live = {"ark": {"progress": 0.4, "paused": False, "speed": 1e8, "eta": 470}}
    monkeypatch.setattr(B, "agent_progress", lambda _p: live)
    assert B.products(str(db))[0]["busy"] == {"kind": "install", "progress": 40.0, "speed": 1e8, "eta": 470}
    live["ark"] = {"progress": 1.0, "paused": False, "speed": 0.0, "eta": None}
    assert B.products(str(db))[0]["busy"] == {"kind": "install", "progress": -1.0}


def test_battlenet_windows_stay_once_the_game_runs(monkeypatch, tmp_path):
    """Hidden while the game starts; once it has run a while, a Battle.net window opened from
    its tray icon stays where you are (the hide rule is dropped, nothing is parked)."""
    from cornerplay import bnethide, session
    from cornerplay.config import settings
    clock = [1000.0]
    monkeypatch.setattr(session.time, "time", lambda: clock[0])
    monkeypatch.setattr(settings, "get", lambda k, *d: {"launchers_hide": True, "battlenet_warm": False}.get(k, d[0] if d else None))
    monkeypatch.setattr(bnethide, "available", lambda: True)
    parks, rules = [], []
    monkeypatch.setattr(bnethide, "park", lambda: parks.append(clock[0]) or 0)
    monkeypatch.setattr(bnethide, "asking", lambda: {})
    monkeypatch.setattr(bnethide, "rule", lambda on: rules.append(on) or True)
    monkeypatch.setattr(bnethide, "show", lambda *a: True)
    monkeypatch.setattr(B, "launcher_running", lambda s: True)
    monkeypatch.setattr(B, "close_launcher", lambda s: True)

    def fake_watch(store, game, proc, on_change, on_tick=None, **_k):
        for t, running in ((0, False), (5, True), (15, True), (30, True), (60, True)):
            clock[0] = 1000.0 + t
            on_tick(running)
        return 1005.0, 1060.0
    monkeypatch.setattr(B, "watch", fake_watch)
    g = types.SimpleNamespace(key="battlenet:ark", id="ark", title="The Outer Worlds 2", store="battlenet", extra={})
    proc = types.SimpleNamespace(poll=lambda: 0)
    session._battlenet(g, proc, str(tmp_path / "s.json"), 1000.0)
    assert parks == [1000.0, 1005.0, 1015.0]  # not after the game has run 20 s
    assert rules[:2] == [True, False]

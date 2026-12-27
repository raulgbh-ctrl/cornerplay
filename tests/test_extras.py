from cornerplay import appcore as appmod



def test_dupes_tag_needs_two_stores():
    p = appmod.LibraryProxy.__new__(appmod.LibraryProxy)
    a = type("G", (), {"store": "steam"})()
    b = type("G", (), {"store": "gog"})()
    c = type("G", (), {"store": "steam"})()
    assert p._has_tag(None, [a, b], "dupes") is True
    assert p._has_tag(None, [a, c], "dupes") is False


def test_because_row_is_empty_without_a_game():
    assert appmod._BECAUSE["test"]([]) is False


def test_fps_cap_wins_over_the_profile(monkeypatch):
    from cornerplay import runner
    with runner.using({"perf": "balanced", "fps_cap": 40, "perf_log": False, "show_fps": False}):
        env = runner.perf_env("epic", "x")
    assert env["DXVK_FRAME_RATE"] == "40" and "fps_limit=40" in env["MANGOHUD_CONFIG"]
    assert env.get("WINE_FULLSCREEN_FSR") == "1"  # Balanced's upscaling stays


def test_month_progress_counts_this_month_only():
    from datetime import datetime
    from cornerplay import statsdata
    now = datetime(2026, 11, 18, 12).timestamp()
    nov = datetime(2026, 11, 5).timestamp()
    oct_ = datetime(2026, 10, 5).timestamp()
    log = [["a", nov, nov + 7200], ["b", oct_, oct_ + 3600], ["b", nov, nov + 1800], ["c", nov, nov + 60]]
    p = statsdata.month_progress(log, lambda k: k.upper(), {"a": nov, "b": oct_}, now)
    assert p["hours"] == 2.5 and p["new"] == 2 and p["finish"] == 1 and p["daysLeft"] == 12


def test_goals_merge_newer_wins():
    from cornerplay import personal
    a = {"games": {}, "goals": {"finish": 3, "t": 5}}
    b = {"games": {}, "goals": {"finish": 1, "hours": 20, "t": 9}}
    assert personal._merge(a, b)["goals"]["hours"] == 20


def test_family_limits(monkeypatch):
    import time
    from cornerplay import family
    store = {}
    monkeypatch.setattr(family.settings, "get", lambda k, d=None: store.get(k, d))
    monkeypatch.setattr(family.settings, "set", lambda k, v: store.__setitem__(k, v))
    family.set_rules("Kid", 60, "21:00", "")
    assert family.limited("Kid") and not family.limited("Me")
    noon = time.mktime((2026, 11, 18, 12, 0, 0, 0, 0, -1))
    played = [["a", noon - 3000, noon - 1200]]  # 30 min this morning
    assert family.blocked("Kid", played, noon) == ""
    assert round(family.minutes_left("Kid", played, noon)) == 30
    assert family.blocked("Kid", played, noon, running_since=[noon - 1800]) == "limit"
    late = time.mktime((2026, 11, 18, 21, 30, 0, 0, 0, -1))
    assert family.blocked("Kid", [], late) == "bedtime"
    family.set_pin("1234")
    assert family.pin_ok("1234") and not family.pin_ok("0000")


def test_lutris_games_from_its_database(tmp_path, monkeypatch):
    import sqlite3
    from cornerplay import importer
    db = tmp_path / "pga.db"
    con = sqlite3.connect(db)
    con.execute("CREATE TABLE games (id INTEGER, name TEXT, runner TEXT, installed INTEGER)")
    con.executemany("INSERT INTO games VALUES (?,?,?,?)", [(3, "Diablo II", "wine", 1), (4, "Portal", "steam", 1), (5, "Old", "wine", 0)])
    con.commit()
    con.close()
    monkeypatch.setattr(importer, "LUTRIS_DBS", (str(db),))
    games = importer.lutris_games()
    assert [g["title"] for g in games] == ["Diablo II"]
    assert importer.lutris_command(games[0])[1] == "lutris:rungameid/3"


def test_plugins_load_only_when_switched_on(tmp_path, monkeypatch):
    from cornerplay import plugins
    monkeypatch.setattr(plugins, "FOLDER", tmp_path / "plugins")
    monkeypatch.setattr(plugins, "STATE", tmp_path / "plugins.json")
    plugins.make_example()
    bad = tmp_path / "plugins" / "bad"
    bad.mkdir()
    (bad / "plugin.py").write_text("def register(api):\n    raise RuntimeError('nope')\n")
    assert {p["name"]: p["on"] for p in plugins.available()} == {"bad": False, "example": False}
    assert plugins.load(print)["shelves"] == []
    plugins.set_on("example", True)
    plugins.set_on("bad", True)
    host = plugins.load(print)
    assert [s["name"] for s in host["shelves"]] == ["Quick to try"] and len(host["actions"]) == 1
    assert "nope" in host["errors"]["bad"]
    test = plugins.test_of(host, host["shelves"][0]["id"])
    assert test({"installed": True, "playtime": 600}) and not test({"installed": True, "playtime": 9000})
    host["start"].append(("boom", lambda g: 1 / 0))
    plugins.call(host, "start", {"title": "x"})
    assert "boom" in host["errors"] and all(n != "boom" for n, _ in host["start"])


def test_openrgb_led_count_and_hue_colour():
    import struct
    from cornerplay import lights

    def text(s):
        b = s.encode() + b"\0"
        return struct.pack("<H", len(b)) + b
    mode = text("Direct") + struct.pack("<9I", 0, 0, 0, 0, 0, 0, 0, 0, 1) + struct.pack("<H", 1) + b"\0\0\0\0"
    zone = text("Keys") + struct.pack("<iIII", 0, 1, 104, 104) + struct.pack("<H", 1) + struct.pack("<II", 2, 2) + b"\0" * 16
    body = struct.pack("<i", 5) + b"".join(text(x) for x in ("Kbd", "d", "v", "s", "l")) + struct.pack("<H", 1) + struct.pack("<i", 0) \
        + mode + struct.pack("<H", 1) + zone + struct.pack("<H", 104)
    assert lights.led_count(struct.pack("<I", len(body) + 4) + body) == 104
    assert lights.rgb_to_xy((255, 0, 0))[0] > 0.6
    assert lights.hex_rgb("#ff8000") == (255, 128, 0)


def test_year_video_slides_and_pictures_without_ffmpeg(tmp_path, monkeypatch):
    from PySide6.QtGui import QGuiApplication
    QGuiApplication.instance() or QGuiApplication([])
    from cornerplay import recapvideo
    yr = {"year": 2026, "hours": 12, "games": 3, "top": [{"title": "A", "hours": 10}], "months": [0] * 10 + [12, 0],
          "busiestMonth": "November", "newCount": 1, "finishedCount": 0, "finished": [], "longest": {}}
    assert len(recapvideo.slides(yr, "", "#f0a868")) == 6  # title, hours, top, months, started, the end
    monkeypatch.setattr(recapvideo.shutil, "which", lambda name: None)
    path, err = recapvideo.make(yr, "", "#f0a868", tmp_path)
    assert "ffmpeg" in err and len(list((tmp_path / "Cornerplay 2026").glob("*.png"))) == 6


def test_stats_go_by_the_calendar():
    """Last night is yesterday's bar, and "this week" is the week the chart shows."""
    from datetime import datetime
    from cornerplay import statsdata
    now = datetime(2026, 12, 28, 17).timestamp()    # a Monday
    at = lambda *d: datetime(2026, *d).timestamp()
    log = [["a", at(12, 27, 20), at(12, 27, 22)], ["a", at(12, 27, 23, 30), at(12, 28, 0, 30)], ["b", at(11, 30, 23), at(12, 1, 1)]]
    assert statsdata.daily(log, now)[-3:] == [0, 2.5, .5]
    assert statsdata.weekly(log, now)[-1]["hours"] == .5
    assert statsdata.this_month(log, now) == 4.0    # from the first at midnight

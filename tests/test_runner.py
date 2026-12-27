import pytest

from cornerplay import runner
from cornerplay.config import settings


def test_parse_env():
    assert runner.parse_env('DXVK_HUD=fps "PATH_X=a b" bad-key=1 noequals') == {"DXVK_HUD": "fps", "PATH_X": "a b"}
    assert runner.parse_env('unbalanced "quote A=1') == {"A": "1"}
    assert runner.parse_env("") == {}


def test_game_overrides_beat_settings():
    settings.data["env"] = "A=1 B=2"
    try:
        with runner.using({"env": "B=3", "perf": "battery"}):
            assert runner.user_env() == {"A": "1", "B": "3"}
            assert runner.opt("perf") == "battery"
        assert runner.opt("perf") == settings.get("perf")
    finally:
        settings.data["env"] = ""


def test_perf_profiles():
    settings.data["shader_cache"] = False
    try:
        with runner.using({"perf": "battery"}):
            env = runner.perf_env("epic", "x")
        assert env["DXVK_FRAME_RATE"] == "30" and env["WINE_FULLSCREEN_FSR"] == "1"
        assert "fps_limit=30" in env["MANGOHUD_CONFIG"]
        with runner.using({"perf": "quality"}):
            assert runner.perf_env("epic", "x") == {}
        with runner.using({"perf": "none"}):
            assert runner.perf_env("epic", "x") == {}
    finally:
        settings.data["shader_cache"] = True


def test_prefix_path_is_safe():
    p = runner.prefix_path("gog", "../../etc/passwd x")
    assert "/prefixes/gog-.._.._etc_passwd_x" in p


def test_gamescope(monkeypatch):
    monkeypatch.setattr(runner.shutil, "which", lambda name: f"/usr/bin/{name}")
    monkeypatch.delenv("GAMESCOPE_WAYLAND_DISPLAY", raising=False)
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "Hyprland")
    monkeypatch.setitem(settings.data, "screen_size", [2560, 1440])
    with runner.using({"gamescope": "fsr", "gamescope_hdr": True, "show_fps": True}):
        argv = runner.extras()
    assert argv[:argv.index("--") + 1] == ["/usr/bin/gamescope", "-f", "-W", "2560", "-H", "1440", "-w", "1706", "-h", "960",
                                           "-F", "fsr", "--hdr-enabled", "--mangoapp", "--"]
    assert "mangohud" not in argv  # gamescope's own overlay instead
    with runner.using({"gamescope": "fullscreen"}):
        assert runner.gamescope_argv()[2:8] == ["-W", "2560", "-H", "1440", "-w", "2560"]
        assert runner.extras(gamescope=False) == []  # the Battle.net app
    with runner.using({"gamescope": "off"}):
        assert runner.gamescope_argv() == []
    monkeypatch.setenv("XDG_CURRENT_DESKTOP", "gamescope")  # Steam Deck Game Mode: never nested
    with runner.using({"gamescope": "fsr"}):
        assert runner.gamescope_argv() == []


def test_gamescope_missing(monkeypatch):
    monkeypatch.setattr(runner.shutil, "which", lambda name: None)
    with runner.using({"gamescope": "fullscreen"}):
        assert runner.gamescope_argv() == []


def test_two_games_started_at_once_keep_their_own_options():
    import threading
    a_in, b_in, a_out, seen = threading.Event(), threading.Event(), threading.Event(), {}

    def first():
        with runner.using({"proton": "A"}):
            a_in.set()
            b_in.wait(5)
        a_out.set()

    def second():
        a_in.wait(5)
        with runner.using({"proton": "B"}):
            b_in.set()
            a_out.wait(5)
            seen["b"] = runner.opt("proton")
        seen["after"] = runner._overrides.get()
    jobs = [threading.Thread(target=f) for f in (first, second)]
    for j in jobs:
        j.start()
    for j in jobs:
        j.join(10)
    assert seen == {"b": "B", "after": {}}


def test_launch_options_with_an_open_quote_say_so():
    assert runner.split_args('-name "Two Words" -w') == ["-name", "Two Words", "-w"] and runner.split_args(None) == []
    with pytest.raises(runner.StoreError, match="quote"):
        runner.split_args('-name "Two')

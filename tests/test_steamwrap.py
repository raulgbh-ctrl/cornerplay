"""Cornerplay's options for Steam games: Cornerplay goes into a Steam game's launch options as a
wrapper and comes out again without touching the rest (steamwrap.py), and `cornerplay --wrap`
runs the game with its options (__main__.wrap)."""
from cornerplay import steamwrap, vdf

EXE = "/home/me/.local/bin/cornerplay"
OURS = f"{EXE} --wrap steam:620 --"


def test_add_to_empty_and_arguments():
    assert steamwrap.add("", "620", EXE) == f"{OURS} %command%"
    assert steamwrap.add("-novid", "620", EXE) == f"{OURS} %command% -novid"


def test_switches_stay_in_front_wrappers_after():
    got = steamwrap.add("PROTON_ENABLE_WAYLAND=1 VKD3D_CONFIG=a,b artitux %command%", "620", EXE)
    assert got == f"PROTON_ENABLE_WAYLAND=1 VKD3D_CONFIG=a,b {OURS} artitux %command%"


def test_bash_wrappers_keep_working():
    bash = 'bash -c "cmd=(%command%)"\'; "${cmd[@]}"\''
    assert steamwrap.add(bash, "620", EXE) == f"{OURS} {bash}"


def test_a_path_with_spaces_is_quoted_and_comes_out_again():
    exe = "/home/me/My Games/cornerplay"
    got = steamwrap.add("gamemoderun %command%", "620", exe)
    assert got == "'/home/me/My Games/cornerplay' --wrap steam:620 -- gamemoderun %command%"
    assert steamwrap.remove(got, "620") == "gamemoderun %command%"


def test_add_twice_is_once_and_remove_restores():
    for before in ("", "A=1 gamemoderun %command%", "linuwux %command%"):
        once = steamwrap.add(before, "620", EXE)
        assert steamwrap.add(once, "620", EXE) == once
        assert steamwrap.remove(once, "620") == before


def test_with_the_hdr_switches_too():
    from cornerplay import steamhdr
    both, added = steamhdr.add(steamwrap.add("", "620", EXE))
    assert both.startswith("PROTON_ENABLE_WAYLAND=1") and OURS in both
    assert steamwrap.remove(steamhdr.remove(both, added), "620") == ""


def test_set_wrap_in_localconfig(tmp_path):
    path = tmp_path / "localconfig.vdf"
    conf = {"UserLocalConfigStore": {"Software": {"Valve": {"Steam": {"apps": {"620": {"LaunchOptions": "-novid"}}}}}}}
    path.write_text(vdf.dumps(conf), encoding="utf-8")
    steamwrap.set_wrap(str(path), "620", True, EXE)
    assert steamwrap.current(str(path), "620")
    steamwrap.set_wrap(str(path), "620", False)
    apps = vdf.load(str(path))["UserLocalConfigStore"]["Software"]["Valve"]["Steam"]["apps"]
    assert apps["620"]["LaunchOptions"] == "%command% -novid"


def test_wrap_runs_the_game_even_when_cornerplay_fails(monkeypatch):
    import cornerplay.__main__ as m
    ran = []
    monkeypatch.setattr(m, "_wrapped", lambda key, argv: (_ for _ in ()).throw(RuntimeError("boom")))
    monkeypatch.setattr("subprocess.call", lambda argv: ran.append(argv) or 0)
    assert m.wrap("steam:620", ["/steam/reaper", "SteamLaunch", "--", "game.exe"]) == 0
    assert ran == [["/steam/reaper", "SteamLaunch", "--", "game.exe"]]

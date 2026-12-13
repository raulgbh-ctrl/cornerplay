"""HDR while playing for Steam games: the switches go into the game's launch options in Steam's
localconfig.vdf, and only Cornerplay's own come out again (steamhdr.py)."""
from cornerplay import steamhdr, vdf

ALL = " ".join(steamhdr.SWITCHES)


def test_add_to_empty_and_to_arguments():
    assert steamhdr.add("") == (ALL + " %command%", steamhdr.SWITCHES)
    assert steamhdr.add("-novid -high")[0] == ALL + " %command% -novid -high"


def test_add_goes_in_front_of_wrappers_and_bash():
    bash = 'bash -c "cmd=(%command%)"\'; "${cmd[@]}"\''
    assert steamhdr.add(bash)[0] == ALL + " " + bash
    assert steamhdr.add(" /home/me/.local/bin/artitux %command%")[0] == ALL + " /home/me/.local/bin/artitux %command%"


def test_switches_you_typed_are_not_added_twice_nor_taken_away():
    mine = "PROTON_ENABLE_WAYLAND=1 PROTON_ENABLE_NVAPI=1 %command%"
    after, added = steamhdr.add(mine)
    assert added == ["PROTON_ENABLE_HDR=1", "DXVK_HDR=1"]
    assert after.count("PROTON_ENABLE_WAYLAND=1") == 1
    assert steamhdr.remove(after, added) == mine


def test_remove_leaves_nothing_when_only_ours():
    after, added = steamhdr.add("")
    assert steamhdr.remove(after, added) == ""
    assert steamhdr.remove("FOO_PROTON_ENABLE_HDR=1 %command%", ["PROTON_ENABLE_HDR=1"]) == "FOO_PROTON_ENABLE_HDR=1 %command%"


def _conf(tmp_path, options=None):
    app = {"LastPlayed": "1"}
    if options is not None:
        app["LaunchOptions"] = options
    conf = {"UserLocalConfigStore": {"Software": {"Valve": {"Steam": {"apps": {"620": app}}}},
                                     "apps": {"620": {"UseSteamControllerConfig": "2"}}}}
    path = tmp_path / "localconfig.vdf"
    path.write_text(vdf.dumps(conf), encoding="utf-8")
    return str(path)


def _options(path):
    return vdf.load(path)["UserLocalConfigStore"]["Software"]["Valve"]["Steam"]["apps"]["620"].get("LaunchOptions")


def test_set_on_and_off_in_localconfig(tmp_path):
    path = _conf(tmp_path, "gamemoderun %command%")
    ours = steamhdr.set_hdr(path, "620", True)
    assert ours == steamhdr.SWITCHES
    assert _options(path) == ALL + " gamemoderun %command%"
    assert steamhdr.current(path, "620")
    # the controller setting under the other "apps" is left alone
    assert vdf.load(path)["UserLocalConfigStore"]["apps"]["620"]["UseSteamControllerConfig"] == "2"
    assert steamhdr.set_hdr(path, "620", False, ours) == []
    assert _options(path) == "gamemoderun %command%"
    assert not steamhdr.current(path, "620")


def test_off_with_nothing_left_removes_the_value(tmp_path):
    path = _conf(tmp_path)
    ours = steamhdr.set_hdr(path, "620", True)
    steamhdr.set_hdr(path, "620", False, ours)
    assert _options(path) is None


def test_a_game_steam_has_no_entry_for_yet(tmp_path):
    path = _conf(tmp_path)
    steamhdr.set_hdr(path, "1091500", True)
    apps = vdf.load(path)["UserLocalConfigStore"]["Software"]["Valve"]["Steam"]["apps"]
    assert apps["1091500"]["LaunchOptions"] == ALL + " %command%"

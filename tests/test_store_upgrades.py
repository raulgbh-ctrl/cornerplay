"""Steam, Epic and Battle.net: the parts that read what the stores really say."""
import json
import subprocess
import types

import pytest

from cornerplay import __main__ as cli
from cornerplay import playtime, runner
from cornerplay.config import backend_asset, settings
from cornerplay.stores import battlenet as B
from cornerplay.stores import epic as E
from cornerplay.stores import steam as S
from cornerplay.stores.base import Game


# --- the store tools --------------------------------------------------------------------------
def test_release_files_of_every_tool_are_recognised():
    linux, windows = backend_asset("legendary", "linux"), backend_asset("legendary", "windows")
    assert linux("legendary_linux_x64") and linux("legendary_linux_x86_64")
    assert not linux("legendary_linux_arm64") and not linux("legendary_windows_x64.exe")
    assert windows("legendary_windows_x64.exe") and not windows("legendary_windows_arm64.exe")


@pytest.mark.parametrize("says, tag, same", [
    ('legendary version "0.21.1", codename "Lowlife"', "0.21.1", True),
    ('legendary version "0.20.43", codename "Riding Shotgun (Heroic)"', "0.21.1", False),
    ("1.4.1\n", "v1.4.1", True), ("1.4.10\n", "v1.4.1", False)])
def test_a_tool_that_is_up_to_date_is_not_downloaded_again(monkeypatch, says, tag, same):
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: types.SimpleNamespace(stdout=says))
    assert cli._tool_has("/x/tool", tag) is same


# --- Proton's own fixes -------------------------------------------------------------------------
def test_games_get_the_id_protons_fixes_know_them_by(tmp_path, monkeypatch):
    fixes = tmp_path / "GE-Proton" / "protonfixes"
    fixes.mkdir(parents=True)
    (fixes / "umu-database.csv").write_text(
        "TITLE,STORE,CODENAME,UMU_ID,COMMON ACRONYM (Optional)\n"
        "Borderlands 3,egs,Catnip,umu-397540,bl3,,\nShort row\nOdd,egs,odd,not an id,,\n", encoding="utf-8")
    with runner.using({"proton": str(tmp_path / "GE-Proton")}):
        assert runner.fixes_id("epic", "Catnip") == "umu-397540"
        assert runner.fixes_id("gog", "Catnip") == "umu-default"  # another store's id
        assert runner.fixes_id("epic", "odd") == runner.fixes_id("custom", "x") == "umu-default"
        monkeypatch.setattr(runner, "WINDOWS", False)
        monkeypatch.setattr(runner, "compat", lambda: ("umu", "/usr/bin/umu-run"))
        assert runner.wine_env("epic", "Catnip")["GAMEID"] == "umu-397540"
        assert runner.wine_env("battlenet", "launcher", B.UMU_ID)["GAMEID"] == "umu-battlenet"
    monkeypatch.setattr("cornerplay.protons.find", lambda: [])
    with runner.using({"proton": ""}):
        assert runner.fixes_id("epic", "Catnip") == "umu-default"  # no Proton with a list here


# --- Epic ---------------------------------------------------------------------------------------
def test_epic_playtime_is_kept_while_epic_cannot_be_asked(tmp_path, monkeypatch):
    monkeypatch.setattr(E, "PLAYTIME_FILE", tmp_path / "epic_playtime.json")
    monkeypatch.setattr(E.Epic, "_user", lambda self: {"account_id": "me", "access_token": "t"})
    answer = types.SimpleNamespace(raise_for_status=lambda: None,
                                   json=lambda: [{"artifactId": "Catnip", "totalTime": 7200}])
    monkeypatch.setattr(E.requests, "get", lambda *a, **k: answer, raising=False)
    assert E.Epic()._playtime() == {"Catnip": 7200}

    def offline(*a, **k):
        raise E.requests.ConnectionError("no network")
    monkeypatch.setattr(E.requests, "get", offline, raising=False)
    assert E.Epic()._playtime() == {"Catnip": 7200}
    monkeypatch.setattr(E.Epic, "_user", lambda self: {"account_id": "someone else"})
    assert E.Epic()._playtime() == {}


def test_epic_hours_add_to_the_ones_played_here():
    g = Game("epic", "Catnip", "Borderlands 3", extra={"epic_playtime": 7200})
    assert playtime.of(g, {"epic:Catnip": {"seconds": 600, "last": 9}}) == (7800, 9)


# --- Steam --------------------------------------------------------------------------------------
def test_steam_shows_waiting_updates_but_not_running_ones(tmp_path, monkeypatch):
    apps = tmp_path / "steamapps"
    apps.mkdir()
    for appid, flags in (("10", 4), ("20", 6), ("30", 1030), ("40", 2)):  # ready, waiting, downloading, never installed
        (apps / f"appmanifest_{appid}.acf").write_text(
            f'"AppState"\n{{\n"appid" "{appid}"\n"name" "Game {appid}"\n"StateFlags" "{flags}"\n"installdir" "g{appid}"\n}}\n')
    monkeypatch.setattr(S.Steam, "library_dirs", lambda self: [str(tmp_path)])
    monkeypatch.setattr(S.Steam, "root", lambda self: tmp_path)
    monkeypatch.setattr(S.Steam, "client", lambda self: ["steam"])
    monkeypatch.setitem(settings.data, "steam_api_key", "")
    games = {g.id: g for g in S.Steam().fetch()}
    assert [i for i, g in sorted(games.items()) if g.extra.get("update")] == ["20"]
    assert S.Steam().verify(games["10"]).argv == S.Steam().update(games["10"]).argv == ["steam", "steam://validate/10"]


# --- Battle.net ---------------------------------------------------------------------------------
def _catalog(folder):
    def write(name, data):
        path = folder / "aa" / "bb" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data if isinstance(data, bytes) else json.dumps(data).encode())

    def product(code, title, title_id, uid, **types_):
        return {"products": [{"id": code, "base": {"name": f"x#{code}", "title_id": title_id,
                                                   "types": {"retail": {"uid": uid}, **types_}}}],
                "strings": {"default": {f"x#{code}": title, "x#ERA": "World of Warcraft Classic"}}}
    write("1", product("MALB", "Cyberpunk 2077\u2122", 77, "malb"))
    write("2", product("HYDR", "Orchid", 77, "hydr"))
    write("3", product("WoW", "World of Warcraft", 5730135, "wow",
                       era={"uid": "wow_classic_era", "name": "x#ERA", "override_product_id": "WoWC"}))
    write("4", product("CORN", "Corn", None, "corn"))  # not on sale
    write("5", b"\x89PNG not a list")
    write("6", b'{"cut off')
    write("7", {"products": ["odd"], "strings": []})


def test_battlenet_names_games_newer_than_its_table(tmp_path, monkeypatch):
    _catalog(tmp_path)
    data = B._read_catalog(tmp_path)
    assert data["uids"]["malb"] == ("Cyberpunk 2077", "MALB")
    assert data["uids"]["wow_classic_era"] == ("World of Warcraft Classic", "WoWC")
    assert "CORN" not in data["codes"]
    assert B._read_catalog(tmp_path / "missing") == {"codes": {}, "uids": {}}

    s = B.BattleNet()
    monkeypatch.setattr(s, "catalog", lambda: data)
    monkeypatch.setattr(s, "launcher_exe", lambda: "/x/Battle.net.exe")
    monkeypatch.setattr(s, "linux_path", lambda p: p)
    monkeypatch.setattr(B, "products", lambda path: [
        {"uid": "malb", "code": "malb", "path": "C:/Games/CP", "playable": True, "version": "", "busy": None}])
    monkeypatch.setattr(B, "owned", lambda: {"games": [
        {"title_id": 77, "title": "Cyberpunk 2077\u2122", "launch": ""},   # installed: listed once
        {"title_id": 5272175, "title": "Overwatch 2", "launch": "Pro"}]})   # an older sign-in's name for it
    got = {g.title: g for g in s.fetch()}
    assert sorted(got) == ["Battle.net", "Cyberpunk 2077", "Overwatch"]
    assert got["Cyberpunk 2077"].installed and got["Cyberpunk 2077"].extra["launch"] == "MALB"
    assert got["Overwatch"].extra["uid"] == "prometheus"  # its page in the app; "pro" opens nothing


@pytest.mark.parametrize("uid, launch, order", [
    ("wow", "WoW", "--exec=launch WoW"), ("wow_classic", "WoWC", "--exec=launch WoWC"),
    ("wow_classic_era", "WoWC", "--exec=launch_uid wow_classic_era")])
def test_each_wow_version_starts_itself(monkeypatch, uid, launch, order):
    s = B.BattleNet()
    monkeypatch.setattr(s, "launcher_exe", lambda: "/x/Battle.net.exe")
    monkeypatch.setattr(s, "env", lambda: {})
    monkeypatch.setattr(B, "wrapper_argv", lambda gamescope=True: [])
    monkeypatch.setattr(B, "keep_signed_in", lambda p: None)
    g = Game("battlenet", uid, "WoW", installed=True, extra={"uid": uid, "launch": launch})
    assert s.launch(g).argv[-1] == order


def test_steam_does_its_own_repairs_and_updates():
    """Handed to the client: no job of Cornerplay's own that would end at once and say "Repaired"."""
    from cornerplay.appparts.installs import InstallsMixin
    from cornerplay.appparts.running import RunningMixin
    g = Game("steam", "10", "Hades", installed=True, extra={"update": True})
    cmd = types.SimpleNamespace(argv=["steam", "steam://validate/10"], env={}, cwd="")
    store = types.SimpleNamespace(name="Steam", external_installs=True, verify=lambda g: cmd, update=lambda g: cmd)
    sent, said = [], []
    app = types.SimpleNamespace(_guard=lambda key: (g, store), procs={}, _options_for=lambda g: {},
                                _detach=lambda argv, env, cwd, name: sent.append(argv),
                                toast=types.SimpleNamespace(emit=said.append))  # no _start_job: using it fails
    RunningMixin.verifyGame(app, g.key)
    InstallsMixin.update(app, g.key)
    assert sent == [cmd.argv, cmd.argv]
    assert said == ["Steam is checking the files of Hades", "Steam is taking over the update of Hades"]


def test_store_tools_are_renewed_once_per_cornerplay_version(tmp_path, monkeypatch):
    from cornerplay import __version__, config
    from cornerplay.appparts.system import SystemMixin
    monkeypatch.setattr(config, "BIN_DIR", tmp_path)
    monkeypatch.setitem(settings.data, "tools_for", "")
    monkeypatch.setattr(settings, "set", lambda k, v: settings.data.__setitem__(k, v))
    ran = []
    monkeypatch.setattr(cli, "fetch_backends", lambda: ran.append(1) or 0)

    def start():
        app = types.SimpleNamespace(demo=False, _tools_checked=False, procs={}, _network_ok=lambda: True,
                                    _bg=lambda work: (work() or (lambda: None))())
        SystemMixin._update_tools(app)
    start()
    assert not ran  # nothing of Cornerplay's own to renew (the distribution's package, say)
    from cornerplay.osinfo import exe
    (tmp_path / exe("legendary")).write_text("")
    start()
    start()
    assert ran == [1] and settings.get("tools_for") == __version__


def test_a_run_out_blizzard_link_can_be_renewed(monkeypatch):
    """The old list is kept, so the button must still offer Link, and the sign-in window must hear the end."""
    from cornerplay.appparts import accounts
    from cornerplay.appparts.accounts import AccountsMixin as Acc
    kept = {"games": [{}], "expired": True}
    monkeypatch.setattr(accounts.battlenet, "owned", lambda: kept)
    monkeypatch.setattr(accounts.battlenet, "save_owned", lambda raw: [{}, {}])
    monkeypatch.setattr(accounts.battlenet, "mark_expired", lambda: False)
    assert Acc.blizzardLinked.fget(None) is False
    said = []

    def signal(name):
        return types.SimpleNamespace(emit=lambda *a: said.append((name, *a)))
    app = types.SimpleNamespace(web_login=True, _blizzard_signing_in=False, BLIZZARD_LOGIN="", refresh=lambda s: None,
                                **{n: signal(n) for n in ("loginWeb", "loginDone", "toast", "storesChanged")})
    Acc.blizzardFailed(app, "the Blizzard sign-in has expired")  # a Refresh, no window: nothing to tell twice
    assert not [s for s in said if s[0] == "loginDone"]
    Acc.blizzardLink(app)
    Acc.blizzardFailed(app, "the Blizzard sign-in has expired")
    Acc.blizzardOwned(app, "{}")
    assert [s[:3] for s in said if s[0] == "loginDone"] == [("loginDone", "blizzard", False), ("loginDone", "blizzard", True)]
    kept["expired"] = False
    assert Acc.blizzardLinked.fget(None) is True


def test_gta_v_is_started_by_the_stand_in_for_epics_launcher(tmp_path, monkeypatch):
    """Rockstar's launcher says "not owned" unless a program called EpicGamesLauncher.exe started the game."""
    monkeypatch.setattr(E, "PARENT", tmp_path / "epic-parent" / "EpicGamesLauncher.exe")
    monkeypatch.setattr(E, "WINDOWS", False)
    monkeypatch.setattr(E, "wine_env", lambda store, gid: {"GAMEID": "x"})
    monkeypatch.setattr(E, "wrapper_flags", lambda: [])
    monkeypatch.setattr(E.Epic, "tool", lambda self: "legendary")
    monkeypatch.setattr(E, "run", lambda *a, **k: types.SimpleNamespace(returncode=0, stdout=json.dumps(
        {"launch_command": ["umu-run"], "game_directory": "/g", "game_executable": "Play.exe", "egl_parameters": ["-epic"]})))
    fetched = []

    def download(url, dest, sha):
        fetched.append(sha)
        dest.write_bytes(b"MZ")
    monkeypatch.setattr(E, "download_checked", download)
    gta, other = Game("epic", E.GTA_V[0], "Grand Theft Auto V"), Game("epic", "Catnip", "Borderlands 3")
    assert E.Epic().launch(other).argv == ["umu-run", "/g/Play.exe", "-epic"] and not fetched
    for _ in range(2):
        cmd = E.Epic().launch(gta)
        assert cmd.argv == ["umu-run", str(E.PARENT), "/g/Play.exe", "-epic"]
        assert cmd.env["STEAM_COMPAT_INSTALL_PATH"] == "/g"  # umu shows Proton the game's drive, not the stand-in's
    assert len(fetched) == 1

    E.PARENT.unlink()

    def offline(*a):
        raise RuntimeError("no network")
    monkeypatch.setattr(E, "download_checked", offline)
    with pytest.raises(E.StoreError):
        E.Epic().launch(gta)


def test_a_report_never_shows_epics_one_time_code():
    from cornerplay import net  # the stand-in writes the game's whole command to its log
    assert "s3cret" not in net.redact("Wrapper: Executing: PlayGTAV.exe -AUTH_LOGIN=unused -AUTH_PASSWORD=s3cret -epicapp=x")


def test_battlenet_comes_into_sight_for_an_install(monkeypatch):
    """Kept ready in the background, its windows open hidden: Install only seemed to do nothing."""
    from cornerplay import bnethide
    from cornerplay.appparts import launch
    from cornerplay.appparts.installs import InstallsMixin
    done = []
    monkeypatch.setattr(bnethide, "available", lambda: True)
    monkeypatch.setattr(bnethide, "rule", lambda on: done.append(("rule", on)))
    monkeypatch.setattr(bnethide, "show", lambda: done.append("show") or True)
    monkeypatch.setattr(launch.battlenet, "launcher_running", lambda store: True)
    g = Game("battlenet", "owned-Fen", "Diablo IV", extra={"owned_only": True})
    cmd = types.SimpleNamespace(argv=["Battle.net.exe", "--game=fenris"], env={}, cwd="")
    store = types.SimpleNamespace(name="Battle.net", external_installs=True, install=lambda g: cmd)
    app = types.SimpleNamespace(_paused={}, procs={}, _guard=lambda key: (g, store), _options_for=lambda g: {}, onWindows=False,
                                _install_kwargs=lambda g, s: {}, stores={"battlenet": store},
                                _detach=lambda argv, *a: done.append(argv[-1]), toast=types.SimpleNamespace(emit=lambda m: None))
    app._show_battlenet = lambda: launch.LaunchMixin._show_battlenet(app)
    InstallsMixin.installAnyway(app, g.key)
    assert done == [("rule", False), "show", "--game=fenris"]

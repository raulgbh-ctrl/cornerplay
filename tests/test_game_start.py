"""Starting a game: the helper that runs it (session.py) has to find Cornerplay, however Cornerplay itself was started."""
import os
import subprocess
import sys
import types
from pathlib import Path

from cornerplay.appparts import launch, protonmix
from cornerplay.stores.base import Command, Game



def test_the_helper_finds_cornerplay_without_a_path_set(monkeypatch, tmp_path):
    monkeypatch.delenv("PYTHONPATH", raising=False)
    mixin = next(c for c in vars(launch).values() if isinstance(c, type) and "_start" in vars(c))
    seen = []
    me = types.SimpleNamespace(_hide_steam=lambda g: None, _now_playing=lambda: [], _launch_state=lambda k, s: seen.append(s),
                               _detach=lambda argv, env, cwd, name: seen.append((argv, env)) or True)
    mixin._start(me, Game(store="custom", id="x", title="X"), Command(["true"]), False)
    argv, env = seen[0]
    assert seen[1] == "ok" and argv[2] == "cornerplay.session"
    found = subprocess.run([sys.executable, "-c", "import cornerplay.session"], cwd=tmp_path, capture_output=True, text=True,
                           env=dict(os.environ, PYTHONPATH=env["PYTHONPATH"]))
    assert found.returncode == 0, found.stderr


def test_proton_versions_are_looked_up_once_until_one_is_installed(monkeypatch):
    mixin = next(c for c in vars(protonmix).values() if isinstance(c, type) and "_protons" in vars(c))
    looked = []
    monkeypatch.setattr(protonmix.runner, "proton_versions", lambda: looked.append(1) or [{"label": "A", "value": "a"}])
    me = types.SimpleNamespace(_proton_found=(-1e9, []), protonsChanged=types.SimpleNamespace(emit=lambda: None))
    for _ in range(3):
        mixin._protons(me).append("not in the kept list")
    assert len(looked) == 1 and mixin._protons(me) == [{"label": "A", "value": "a"}]
    mixin._protons_moved(me)
    mixin._protons(me)
    assert len(looked) == 2


def test_an_old_proton_list_is_looked_up_again_out_of_the_way(monkeypatch):
    """A disk that was asleep held the window up for 3 seconds as a game's page opened."""
    mixin = next(c for c in vars(protonmix).values() if isinstance(c, type) and "_protons" in vars(c))
    disk, jobs, told = [["a"]], [], []
    monkeypatch.setattr(protonmix.runner, "proton_versions", lambda: disk[0])
    me = types.SimpleNamespace(_proton_found=(-1e9, ["old"]), protonsChanged=types.SimpleNamespace(emit=lambda: told.append(1)), _bg=jobs.append)
    me._look_for_protons = lambda: mixin._look_for_protons(me)
    assert mixin._protons(me) == ["old"] and mixin._protons(me) == ["old"]   # at once, and asked for once
    assert len(jobs) == 1
    jobs[0]()()
    assert told == [1] and mixin._protons(me) == ["a"]
    me._proton_found = (-1e9, ["a"])
    mixin._protons(me)
    jobs[1]()()
    assert told == [1]   # the same again: nothing is redrawn


def test_a_growing_title_does_not_load_its_logo_again_at_every_size():
    """Qt keeps a copy for each size asked for: the logo on a game's page was one per frame while it opened."""
    qml = (Path(launch.__file__).parent.parent / "qml" / "LogoTitle.qml").read_text()
    assert "sourceSize.height: Math.min(720, Math.ceil(Math.max(lt.largest, lt.logoHeight) / 90 / lt.cutH) * 180)" in qml


def test_launch_options_with_an_open_quote_fail_the_start(monkeypatch):
    """Not left on "starting" for 20 seconds."""
    mixin = next(c for c in vars(launch).values() if isinstance(c, type) and "_play" in vars(c))
    g, states, toasts = Game(store="custom", id="x", title="X"), [], []
    monkeypatch.setattr(launch.settings, "get", lambda k: False)
    monkeypatch.setattr(launch.family, "rules", lambda who: {"only": ""})
    store = types.SimpleNamespace(launch=lambda g: Command(["true"]))
    me = types.SimpleNamespace(_guard=lambda k: (g, store), _starting={}, START_GRACE=12, _family_block=lambda: "", _sync_ok={},
                               _vulkan_warning=lambda g: None, _prelaunch=lambda g: None, _options_for=lambda g: {"args": '-name "Two'},
                               _shares_saves=lambda g: False, _launch_state=lambda k, s: states.append(s), _start=lambda *a: states.append("ok"),
                               toast=types.SimpleNamespace(emit=toasts.append), _bg=lambda fn: fn()())
    mixin._play(me, "custom:x", "download")
    assert states == ["start", "fail"] and "quote" in toasts[-1]

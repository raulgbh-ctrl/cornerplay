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


def test_a_growing_title_does_not_load_its_logo_again_at_every_size():
    """Qt keeps a copy for each size asked for: the logo on a game's page was one per frame while it opened."""
    qml = (Path(launch.__file__).parent.parent / "qml" / "LogoTitle.qml").read_text()
    assert "sourceSize.height: Math.min(720, Math.ceil(Math.max(lt.largest, lt.logoHeight) / 90 / lt.cutH) * 180)" in qml

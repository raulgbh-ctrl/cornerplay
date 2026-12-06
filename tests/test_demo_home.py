"""--demo runs in a throwaway home: none of your settings, Steam, prefixes or games folder."""
import os
import tempfile

from cornerplay import __main__ as cp_main


def test_demo_gets_its_own_home(monkeypatch, tmp_path):
    for var in ("HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"):
        monkeypatch.setenv(var, os.environ.get(var, ""))  # restored after the test
    monkeypatch.setenv("XDG_CONFIG_HOME", "/home/someone/.config")    # a session that sets it
    monkeypatch.setenv("XDG_CACHE_HOME", "/home/someone/.cache")
    tool_copy = tempfile.mkdtemp()                                     # a tool's copy in the temp folder
    monkeypatch.setenv("XDG_DATA_HOME", tool_copy)
    home = cp_main.demo_home()
    assert os.environ["HOME"] == home and os.path.isdir(home)
    assert os.environ["XDG_CONFIG_HOME"] == os.path.join(home, ".config")   # never the real one
    assert os.environ["XDG_DATA_HOME"] == tool_copy                          # kept
    assert os.environ["XDG_CACHE_HOME"].startswith(home)


def test_demo_refuses_what_reaches_past_its_home():
    from cornerplay.app import AioLaunch
    said = []
    fake = type("F", (), {"demo": True, "toast": type("T", (), {"emit": staticmethod(said.append)})()})()
    assert AioLaunch._demo_refuses(fake) is True and said == ["Demo mode: nothing on this PC is changed"]
    fake.demo = False
    assert AioLaunch._demo_refuses(fake) is False

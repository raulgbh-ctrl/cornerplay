"""Stream now, copy meanwhile, the app's side (appparts/installs.py): which PC the copy comes
from, when it is left alone, and the speed limit around a stream."""
from types import SimpleNamespace

from cornerplay.appparts import installs
from cornerplay.appparts.installs import InstallsMixin


class Fake(InstallsMixin):
    def __init__(self, tmp_path, installed=False, have=None):
        self.procs, self.copied, self.toasts = {}, [], []
        game = SimpleNamespace(key="epic:a", title="A Game", installed=installed)
        self.model = SimpleNamespace(jobs={}, find=lambda k: game if k == "epic:a" else None)
        self._lan_have = {"epic:a": have if have is not None else [{"peer": "attic"}, {"peer": "desk"}]}
        self._lan_copies = {}
        self.toast = SimpleNamespace(emit=self.toasts.append)
        self.LAN_LIMIT_FILE = tmp_path / "lan_limit"

    def copyFromPc(self, key, peer):
        self.copied.append((key, peer))
        self.model.jobs[key] = {"kind": "install"}


def test_copies_from_the_pc_that_streams_it(tmp_path):
    f = Fake(tmp_path)
    f._copy_while_streaming("epic:a", "desk")
    assert f.copied == [("epic:a", "desk")] and f.toasts


def test_another_pc_when_the_streaming_one_cannot_share(tmp_path):
    f = Fake(tmp_path)
    f._copy_while_streaming("epic:a", "gaming-pc")
    assert f.copied == [("epic:a", "attic")]


def test_left_alone_when_installed_unshared_or_off(tmp_path, monkeypatch):
    for f in (Fake(tmp_path, installed=True), Fake(tmp_path, have=[])):
        f._copy_while_streaming("epic:a", "desk")
        assert f.copied == []
    monkeypatch.setattr(installs.settings, "get", lambda k, d=None: False if k == "stream_copy" else d)
    f = Fake(tmp_path)
    f._copy_while_streaming("epic:a", "desk")
    assert f.copied == []


def test_the_limit_file(tmp_path, monkeypatch):
    f = Fake(tmp_path)
    monkeypatch.setattr(installs.settings, "get", lambda k, d=None: 15 if k == "lan_stream_limit" else d)
    monkeypatch.setattr(installs.QTimer, "singleShot", lambda *a: None)
    f._stream_started()
    assert f.LAN_LIMIT_FILE.read_text() == "15"
    f._lan_limit(0)
    assert f.LAN_LIMIT_FILE.read_text() == ""


def test_moonlight_is_seen_native_flatpak_and_windows():
    from cornerplay import stream
    assert stream.moonlight_running([(1, "/usr/bin/moonlight")])
    assert stream.moonlight_running([(1, "/app/bin/moonlight")])  # the Flatpak, seen from the host
    assert stream.moonlight_running([(1, "C:\\Program Files\\Moonlight Game Streaming\\Moonlight.exe")])
    assert not stream.moonlight_running([(1, "/usr/bin/sunshine"), (2, "/usr/bin/kitty")])

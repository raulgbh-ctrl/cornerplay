"""One Cornerplay at a time: a start while another copy is still building its window hands over
to it (it used to run a second copy, which then took the first one's socket away)."""
import time

from PySide6.QtCore import QCoreApplication

from cornerplay import tray


def _pump(until, seconds=2.0):
    end = time.time() + seconds
    while time.time() < end and not until():
        QCoreApplication.processEvents()
        time.sleep(0.01)


def test_a_start_during_startup_hands_over_and_waits_for_the_window(tmp_path, monkeypatch):
    monkeypatch.setattr(tray, "_socket_path", lambda: str(tmp_path / "cp.sock"))
    first = tray.Instance(None)  # listening, but its window is not up yet
    assert not first.elsewhere
    got = []
    assert tray.hand_over("show")
    _pump(lambda: first._pending)
    assert first._pending == ["show"] and not got
    first.ready(got.append)  # the window is up: what came in meanwhile is delivered
    assert got == ["show"]
    assert tray.hand_over("tv")
    _pump(lambda: len(got) == 2)
    assert got == ["show", "tv"]
    first.server.close()


def test_a_live_copy_keeps_its_socket(tmp_path, monkeypatch):
    monkeypatch.setattr(tray, "_socket_path", lambda: str(tmp_path / "cp.sock"))
    got = []
    first = tray.Instance(got.append)
    second = tray.Instance(None)
    assert second.elsewhere, "a second copy must see the live one, not take its socket"
    assert tray.hand_over("show")
    _pump(lambda: got)
    assert got == ["show"], "the first copy still gets the messages"
    first.server.close()

"""Cornerplay light while out of sight: what only a window needs is let go with it (ui.py)."""
import subprocess

import pytest
from PySide6.QtCore import QCoreApplication, QTimer

from cornerplay import details, hangs, runner, ui


@pytest.fixture
def watch(monkeypatch, tmp_path):
    """The freeze watcher running, with a stand-in for its helper process."""
    app = QCoreApplication.instance() or QCoreApplication([])
    monkeypatch.setattr(hangs, "LOG_DIR", tmp_path)
    for name in ("_file", "_last", "_native", "_helper"):
        monkeypatch.setattr(hangs, name, None)
    started = []
    monkeypatch.setattr(hangs, "_start_native", lambda: started.append(subprocess.Popen(["true"])) or started[-1])
    timer = QTimer(app)
    timer.setInterval(hangs.BEAT)
    monkeypatch.setattr(hangs, "_timer", timer)
    timer.start()
    yield timer, started
    timer.stop()
    hangs.faulthandler.cancel_dump_traceback_later()
    if hangs._file:
        hangs._file.close()


def test_the_freeze_watcher_rests_without_a_window(watch):
    timer, started = watch
    hangs._helper = helper = subprocess.Popen(["true"])
    hangs.pause()
    assert not timer.isActive() and hangs._helper is None and hangs._last is None
    assert helper.returncode is not None, "waited for: no zombie left behind"
    hangs.pause()  # again: nothing to do
    hangs.resume()
    assert timer.isActive() and len(started) == 1 and hangs._last is not None
    hangs.resume()
    assert len(started) == 1, "one helper, not one per call"


def test_watcher_never_started_stays_off(monkeypatch):
    monkeypatch.setattr(hangs, "_timer", None)
    monkeypatch.setattr(hangs, "_start_native", lambda: pytest.fail("started"))
    hangs.pause()
    hangs.resume()


def test_settling_keeps_everything_when_the_window_is_back(monkeypatch):
    app = QCoreApplication.instance() or QCoreApplication([])
    u = ui.Ui(app, None)
    calls = []
    monkeypatch.setattr(ui.hangs, "pause", lambda: calls.append("pause"))
    monkeypatch.setattr(ui, "give_back_memory", lambda: calls.append("trim"))
    u.window = object()
    u._settle()
    assert calls == []
    u.window = None
    u._settle()
    assert calls == ["pause", "trim"]


def test_details_come_back_from_disk(tmp_path, monkeypatch):
    f = tmp_path / "d.json"
    f.write_text('{"a": 1}')
    monkeypatch.setattr(details, "FILE", f)
    monkeypatch.setattr(details, "_mem", None)
    assert details._cache() == {"a": 1}
    ui.drop_caches()
    assert details._mem is None and details._cache() == {"a": 1}


@pytest.mark.parametrize("out,count", [("2\n", 2), ("0\n", 0), ("-1\n", -1), ("", 1), ("driver noise\n1\n", 1)])
def test_vulkan_is_asked_in_its_own_process(monkeypatch, out, count):
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: subprocess.CompletedProcess(a, 0, out, ""))
    assert runner._vulkan_gpus() == count


def test_a_hung_driver_is_not_a_missing_one(monkeypatch):
    def hang(*a, **k):
        raise subprocess.TimeoutExpired("vkcheck", 15)
    monkeypatch.setattr(subprocess, "run", hang)
    assert runner._vulkan_gpus() == 1


def test_details_fetched_while_the_cache_is_let_go_are_kept(tmp_path, monkeypatch):
    """forget() landing between a fetch storing its result and writing the file lost that result."""
    import threading
    from types import SimpleNamespace
    from cornerplay import details
    monkeypatch.setattr(details, "FILE", tmp_path / "details.json")
    monkeypatch.setattr(details, "_mem", None)
    monkeypatch.setattr(details.timetobeat, "fetch", lambda *a: None)
    real, letting_go = details._cache, []

    def cache():
        got = real()
        if not letting_go:  # the window is let go right here, on another thread
            letting_go.append(threading.Thread(target=details.forget))
            letting_go[0].start()
            letting_go[0].join(0.3)
        return got
    monkeypatch.setattr(details, "_cache", cache)
    details.fetch(SimpleNamespace(key="x:1", store="x", id="1", title="T", extra={"description": "A game."}), None)
    letting_go[0].join()
    assert details.cached("x:1")["description"] == "A game."

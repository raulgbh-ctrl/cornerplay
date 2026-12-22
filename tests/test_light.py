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


def _proxy(titles):
    from cornerplay.appcore import LibraryModel, LibraryProxy
    from cornerplay.stores.base import Game
    model = LibraryModel({"epic": None})
    model.set_games([Game("epic", str(i), t) for i, t in enumerate(titles)])
    return model, LibraryProxy(model)


def _titles(model, proxy):
    return [model.find(proxy.keyAt(r)).title for r in range(proxy.rowCount())]


def test_the_library_keeps_its_order_through_searches_and_new_games():
    from cornerplay.stores.base import Game
    model, proxy = _proxy(["Zelda-like", "abzu", "Braid", "9 Days", "Celeste"])
    assert _titles(model, proxy) == ["9 Days", "abzu", "Braid", "Celeste", "Zelda-like"]
    proxy.search = "cel"
    assert _titles(model, proxy) == ["Celeste"]
    proxy.search = ""
    assert _titles(model, proxy) == ["9 Days", "abzu", "Braid", "Celeste", "Zelda-like"]
    model.set_games(model.games + [Game("epic", "x", "Bastion")])  # a new list: the places are worked out again
    assert _titles(model, proxy) == ["9 Days", "abzu", "Bastion", "Braid", "Celeste", "Zelda-like"]


def test_letters_come_without_a_record_of_every_game():
    model, proxy = _proxy(["Zelda-like", " abzu", "Braid", "9 Days", "Élan"])
    letters = proxy.initials()
    assert letters == [proxy.initialAt(r) for r in range(proxy.rowCount())]
    assert dict(zip(_titles(model, proxy), letters)) == {"9 Days": "#", " abzu": "A", "Braid": "B", "Zelda-like": "Z", "Élan": "#"}
    assert _titles(model, proxy)[proxy.firstWith("br")] == "Braid" and proxy.firstWith("q") == -1


def test_the_save_index_is_not_read_for_its_date(tmp_path, monkeypatch):
    import time
    from cornerplay import savebackup
    from cornerplay.config import write_json
    f = tmp_path / "save_index.json"
    monkeypatch.setattr(savebackup, "INDEX", f)
    monkeypatch.setattr(savebackup, "_index", None)
    assert savebackup.index_is_old(), "none yet"
    write_json(f, {"t": time.time(), "v": savebackup.INDEX_VERSION, "games": {"a": {}}, "steam": {}})  # as build_index() writes it
    monkeypatch.setattr(savebackup, "read_json", lambda *a: pytest.fail("read whole"))
    assert not savebackup.index_is_old() and savebackup._index is None
    write_json(f, {"t": 5, "v": savebackup.INDEX_VERSION, "games": {}, "steam": {}})
    assert savebackup.index_is_old()
    monkeypatch.undo()
    monkeypatch.setattr(savebackup, "_index", {"games": {}})
    ui.drop_caches()
    assert savebackup._index is None


def test_a_cover_that_cannot_be_had_does_not_keep_the_window_drawing():
    """The sweeping light ran for as long as a cover was not there: with no network, or a dead link,
    for good (320 frames a second, 15% of a core)."""
    from pathlib import Path
    text = (Path(ui.QML_DIR) / "GameCard.qml").read_text()
    sweep = text.index("id: shimBox")
    active = [line for line in text[:sweep].splitlines() if "active:" in line][-1]
    assert "img.status === Image.Loading" in active


@pytest.mark.parametrize("name, read, var", [("savebackup", "index", "_index"), ("details", "_cache", "_mem")])
def test_a_cache_let_go_while_a_worker_reads_it_is_still_handed_over(name, read, var, monkeypatch):
    """The window is let go on its own thread; a save scan in another was given None and broke."""
    import importlib
    import sys
    mod = importlib.import_module("cornerplay." + name)
    fn = getattr(mod, read)
    monkeypatch.setattr(mod, var, {"games": {}})

    def forget_before_the_last_line(frame, event, arg):
        if event == "line" and frame.f_lineno == last:
            setattr(mod, var, None)
        return forget_before_the_last_line

    last = max(line for _a, _b, line in fn.__code__.co_lines() if line)
    before = sys.gettrace()
    sys.settrace(lambda frame, event, arg: forget_before_the_last_line if frame.f_code is fn.__code__ else None)
    try:
        got = fn()
    finally:
        sys.settrace(before)
    assert got == {"games": {}}

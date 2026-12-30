"""A freeze leaves a trace: the watchdog writes every thread's stack when the event loop stops."""
import time

from cornerplay import hangs


def _stall(seconds):
    """Hold Python's lock the whole time (as a long Qt call does): no Python thread can run."""
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        sum(range(10_000_000))  # one call holds the lock throughout


def test_a_stall_holding_pythons_lock_still_writes_the_stacks(tmp_path, monkeypatch):
    monkeypatch.setattr(hangs, "LOG_DIR", tmp_path)
    monkeypatch.setattr(hangs, "_file", None)
    monkeypatch.setattr(hangs, "SLOW", 0.3)
    monkeypatch.setattr(hangs, "_last", None)  # fresh, as at start(): the first beat only arms
    try:
        hangs._beat()          # armed
        _stall(1.0)            # the UI thread stops beating
        hangs._beat()          # it answers again: the stall's line follows the stacks
        text = (tmp_path / "threads.txt").read_text()
        assert "_stall" in text  # where it was stuck
        assert text.count("=====") == 1 and "did not answer for" in text
        hangs._beat()          # a quick beat after: nothing more written
        assert (tmp_path / "threads.txt").read_text() == text
    finally:
        hangs._unwatch()
        if hangs._file:
            hangs._file.close()


def test_nothing_runs_while_the_stacks_are_read():
    """Python's own timer reads them without the lock: frames freed meanwhile crashed Cornerplay (0xC0000005)."""
    from pathlib import Path
    for f in Path(hangs.__file__).parent.rglob("*.py"):
        assert "dump_traceback_later(" not in f.read_text(encoding="utf-8"), f


def test_start_up_time_shows_in_health_check(monkeypatch):
    from cornerplay import health
    rows = []

    def add(cid, name, ok, detail, fix=None):
        rows.append((cid, ok, detail))
    monkeypatch.setitem(health.STARTUP, "first_frame", None)
    health.startup_row(add)
    assert rows == []  # in the tray, or not drawn yet: no row
    monkeypatch.setitem(health.STARTUP, "first_frame", 0.42)
    health.startup_row(add)
    monkeypatch.setitem(health.STARTUP, "first_frame", 9.0)
    health.startup_row(add)
    assert rows[0] == ("startup", True, "Window ready 0.4 s after start")
    assert rows[1][1] is False and "CORNERPLAY_DEBUG=1" in rows[1][2]


def test_a_long_freeze_writes_qts_own_stack(tmp_path, monkeypatch):
    """The helper process takes the UI thread's native stack (eu-stack) when the beats stop."""
    import shutil
    import pytest
    if not shutil.which("eu-stack"):
        pytest.skip("eu-stack (elfutils) is not installed")
    monkeypatch.setattr(hangs, "LOG_DIR", tmp_path)
    monkeypatch.setattr(hangs, "_file", None)
    monkeypatch.setattr(hangs, "_native", None)
    monkeypatch.setattr(hangs, "NATIVE", 1.0)
    helper = hangs._start_native()
    assert helper is not None
    try:
        hangs._beat()
        _stall(4.0)  # no beats: the helper takes the stack, once
        end = time.monotonic() + 30
        while time.monotonic() < end and "Qt's stack" not in (tmp_path / "threads.txt").read_text():
            time.sleep(0.2)
        text = (tmp_path / "threads.txt").read_text()
        assert text.count("Qt's stack of the UI thread") == 1, text[-2000:]
        assert "#0 " in text or "#1 " in text, text[-2000:]  # native frames, not a refusal
    finally:
        import os
        hangs._unwatch()
        os.close(hangs._native)  # end of file: the helper ends
        helper.wait(10)
        if hangs._file:
            hangs._file.close()

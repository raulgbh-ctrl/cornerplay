"""A freeze leaves a trace: the watchdog writes every thread's stack when the event loop stops."""
import threading
import time

from cornerplay import hangs


def test_a_stalled_event_loop_writes_one_dump(tmp_path, monkeypatch):
    monkeypatch.setattr(hangs, "LOG_DIR", tmp_path)
    monkeypatch.setattr(hangs, "_file", None)
    monkeypatch.setattr(hangs, "STALL", 0.5)
    monkeypatch.setattr(hangs, "_last", time.monotonic() - 5)  # the UI thread stopped beating
    threading.Thread(target=hangs._watch, daemon=True).start()
    end = time.time() + 5
    while time.time() < end and not (tmp_path / "threads.txt").exists():
        time.sleep(0.1)
    time.sleep(1.5)  # still stalled: no second dump for the same freeze
    text = (tmp_path / "threads.txt").read_text()
    assert text.count("=====") == 1 and "has not answered" in text
    assert "Thread" in text or "Current thread" in text  # faulthandler's stack lines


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

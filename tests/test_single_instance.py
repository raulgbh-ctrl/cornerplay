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


def test_a_start_while_the_old_copy_is_still_quitting_opens_its_own_window(tmp_path):
    """After its window is gone, Cornerplay waits for lookups still on the network (up to 20 s).
    A start in that time was handed to the closing copy, which answered nobody: nothing opened."""
    import os
    import subprocess
    import sys
    from pathlib import Path
    root = str(Path(__file__).resolve().parent.parent)
    env = dict(os.environ, XDG_RUNTIME_DIR=str(tmp_path), QT_QPA_PLATFORM="offscreen", PYTHONPATH=root)
    old = subprocess.Popen([sys.executable, "-c", (
        "import sys, time\n"
        "from concurrent.futures import ThreadPoolExecutor\n"
        "from PySide6.QtCore import QTimer\n"
        "from PySide6.QtGui import QGuiApplication\n"
        "from cornerplay import tray\n"
        "def main():\n"
        "    app = QGuiApplication([])\n"
        "    instance = tray.Instance(None, app)\n"
        "    pool = ThreadPoolExecutor(1)\n"
        "    pool.submit(time.sleep, 4)\n"
        "    pool.shutdown(wait=False)\n"
        "    QTimer.singleShot(0, app.quit)\n"
        "    code = app.exec()\n"
        "    print('loop over', flush=True)\n"
        "    return code\n"
        "sys.exit(main())\n")], env=env, stdout=subprocess.PIPE, text=True)
    try:
        assert old.stdout.readline().strip() == "loop over"
        asked = subprocess.run([sys.executable, "-c", "from cornerplay import tray; print(tray.hand_over('show'))"],
                               env=env, capture_output=True, text=True, timeout=20)
        assert old.poll() is None  # still there, waiting for its lookup
        assert asked.stdout.strip() == "False"
    finally:
        old.kill()
        old.wait()

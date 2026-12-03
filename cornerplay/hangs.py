"""When the window stops answering: every thread's Python stack goes to LOG_DIR/threads.txt.

- On its own: a watchdog thread notices the event loop has not turned for STALL seconds and
  writes one dump per freeze (another only after the window has answered again).
- By hand: `kill -USR1 <pid>` writes one at any time (not on Windows).

Qt's own waits release Python's lock, so the watchdog still runs while the UI thread is stuck;
the dump then shows where the UI thread is waiting (app.exec for a wait inside Qt itself).
"""
import faulthandler
import os
import signal
import threading
import time

from .config import LOG_DIR

STALL = 10.0   # seconds without an event-loop turn that count as a freeze
BEAT = 1000    # ms between the UI thread's heartbeats

_file = None
_last = time.monotonic()
_timer = None


def _open():
    global _file
    if _file is None:
        LOG_DIR.mkdir(parents=True, exist_ok=True)
        _file = open(LOG_DIR / "threads.txt", "a", encoding="utf-8")  # kept open: faulthandler writes to its fd
    return _file


def path():
    return LOG_DIR / "threads.txt"


def dump(reason):
    f = _open()
    f.write(f"\n===== {time.strftime('%Y-%m-%d %H:%M:%S')}  pid {os.getpid()}  {reason}\n")
    f.flush()
    faulthandler.dump_traceback(file=f, all_threads=True)
    f.flush()


def _beat():
    global _last
    _last = time.monotonic()


def _watch():
    dumped = False
    while True:
        time.sleep(1.0)
        stalled = time.monotonic() - _last
        if stalled >= STALL and not dumped:
            dump(f"the window has not answered for {stalled:.0f} s")
            dumped = True
        elif stalled < STALL:
            dumped = False


def start(app):
    """Call once the QGuiApplication exists."""
    global _timer
    from PySide6.QtCore import QTimer
    if hasattr(signal, "SIGUSR1"):
        faulthandler.register(signal.SIGUSR1, file=_open(), all_threads=True)
    _timer = QTimer(app)
    _timer.setInterval(BEAT)
    _timer.timeout.connect(_beat)
    _timer.start()
    _beat()
    threading.Thread(target=_watch, name="hang-watch", daemon=True).start()

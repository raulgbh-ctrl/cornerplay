"""When the window stops answering: every thread's Python stack goes to LOG_DIR/threads.txt.

- On its own: a thread of ours looks at the UI thread's heartbeats; when the event loop has not
  turned for SLOW seconds it writes every thread's stack, once a freeze. It holds Python's lock as
  it does, so no other thread runs meanwhile. Python's own watchdog (faulthandler.dump_traceback_later)
  does not: it read frames that a running thread had just freed, and Cornerplay crashed, mostly as it
  started slowly on Windows. The price: when a thread holds that lock through a long Qt call, the stacks
  are written only as it lets go; Qt's own stack (below) still comes from the middle of it.
  Once the window answers again a line with the time and the stall's length follows.
- Qt's own stack (Linux, when elfutils' eu-stack is there): most freezes sit inside Qt (the
  Python stack only shows app.exec), so a small helper process gets one heartbeat byte per beat
  through a pipe and, after NATIVE seconds without one, writes the UI thread's native stack
  (eu-stack) once per freeze. Nothing in this process has to run for that, and only that helper
  may read this process's memory (PR_SET_PTRACER; Yama's default otherwise refuses it).
- By hand: `kill -USR1 <pid>` writes one at any time (not on Windows; without the lock, so it can crash too).
"""
import faulthandler
import os
import shutil
import signal
import subprocess
import sys
import threading
import time

from .config import LOG_DIR

SLOW = 1.5     # seconds without an event-loop turn that count as a stutter worth recording
BEAT = 250     # ms between the UI thread's heartbeats

_file = None
_last = None  # the UI thread's last heartbeat; None until start() arms the watchdog
_timer = None
_watch = None    # set to end the watching thread; None while nothing is watched
_native = None   # write end of the pipe to the native-stack helper, or None
_helper = None   # its Popen: kept, it ends by itself when this process does (end of file on the pipe)
NATIVE = 3.0     # seconds without a heartbeat before the helper takes Qt's stack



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


def _watcher(stop):
    seen = None  # the heartbeat before the freeze written last
    wait = SLOW
    while not stop.wait(wait):
        last = _last
        wait = SLOW if last is None or last == seen else last + SLOW - time.monotonic()
        if wait <= 0:
            seen, wait = last, SLOW
            try:
                faulthandler.dump_traceback(file=_file, all_threads=True)
            except (AttributeError, OSError, ValueError, RuntimeError):  # the log is closed, or the disk is full
                pass


def _unwatch():
    global _watch
    if _watch is not None:
        _watch.set()
        _watch = None


def _beat():
    global _last, _watch
    now = time.monotonic()
    stalled = 0.0 if _last is None else now - _last  # the first beat only arms: nothing was watched before it
    _last = now
    f = _open()
    if stalled >= SLOW:  # the watcher wrote the stacks of this stall just above
        f.write(f"===== {time.strftime('%Y-%m-%d %H:%M:%S')}  pid {os.getpid()}  "
                f"the window did not answer for {stalled:.1f} s (stacks above)\n")
        f.flush()
    if _watch is None:
        _watch = threading.Event()
        threading.Thread(target=_watcher, args=(_watch,), name="freeze-watch", daemon=True).start()
    if _native is not None:
        try:
            os.write(_native, b".")
        except OSError:  # the helper is gone (or the pipe is full): carry on without it
            pass


def _start_native():
    """The native-stack helper (Linux with eu-stack only). Returns its Popen, or None."""
    global _native
    if not sys.platform.startswith("linux") or not shutil.which("eu-stack"):
        return None
    try:
        r, w = os.pipe()
        os.set_blocking(w, False)  # a beat never waits on the helper
        from .osinfo import python_argv
        helper = subprocess.Popen(python_argv("cornerplay.hangs", str(os.getpid()), str(path()), str(NATIVE)),
                                  stdin=r, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                  close_fds=True, start_new_session=True)
        os.close(r)
        import ctypes
        PR_SET_PTRACER = 0x59616d61  # Yama: let this one process (and its eu-stack) read our stack
        ctypes.CDLL(None, use_errno=True).prctl(PR_SET_PTRACER, helper.pid, 0, 0, 0)
        _native = w
        return helper
    except Exception:
        return None


def start(app):
    """Call once the QGuiApplication exists."""
    global _timer, _helper
    from PySide6.QtCore import QTimer
    if hasattr(signal, "SIGUSR1"):
        faulthandler.register(signal.SIGUSR1, file=_open(), all_threads=True)
    _timer = QTimer(app)
    _timer.setInterval(BEAT)
    _timer.timeout.connect(_beat)
    _timer.start()
    _open()
    _helper = _start_native()
    import atexit
    atexit.register(_stop)
    _beat()


def pause():
    """No window, nothing to freeze: stop the heartbeat (four wake-ups a second) and end the
    helper process (about 15 MB) while the interface is let go (ui.py). resume() starts them again."""
    global _native, _helper, _last
    if _timer is None or not _timer.isActive():
        return
    _timer.stop()
    _unwatch()
    _last = None
    if _native is not None:
        try:
            os.close(_native)  # end of file: the helper ends by itself
        except OSError:
            pass
        _native = None
    if _helper is not None:
        try:
            _helper.wait(1)
        except subprocess.TimeoutExpired:
            _helper.kill()
            _helper.wait()
        _helper = None


def resume():
    """Watch again (a no-op while already watching, or when start() was never called)."""
    global _helper
    if _timer is None or _timer.isActive():
        return
    _timer.start()
    _helper = _start_native()
    _beat()


def _stop():
    """At exit: no stack dump may fire on a closed file, the helper ends (end of file on its
    pipe; waited for, so nothing is left running) and the log file is closed."""
    global _native, _file
    _unwatch()
    if hasattr(signal, "SIGUSR1"):
        faulthandler.unregister(signal.SIGUSR1)
    if _native is not None:
        try:
            os.close(_native)
        except OSError:
            pass
        _native = None
    if _helper is not None:
        try:
            _helper.wait(3)
        except subprocess.TimeoutExpired:
            _helper.kill()
    if _file is not None:
        _file.close()
        _file = None


def _watch_native(pid, log, slow):
    """The helper process: a byte on stdin is a heartbeat, end of file (the app is gone) ends it.
    After `slow` seconds without one, the app's UI thread's native stack goes to `log`, once a freeze."""
    import select
    last, done = time.monotonic(), False
    while True:
        ready, _, _ = select.select([0], [], [], 0.5)
        if ready:
            if not os.read(0, 4096):
                return
            last, done = time.monotonic(), False
            continue
        stalled = time.monotonic() - last
        if stalled < slow or done:
            continue
        done = True
        try:
            out = subprocess.run(["eu-stack", "-p", str(pid), "-n", "60"], capture_output=True, text=True, timeout=30,
                                 env=dict(os.environ, DEBUGINFOD_URLS="")).stdout  # local symbols: no downloads mid-freeze
        except Exception as e:
            out = f"eu-stack failed: {e}"
        keep, mine = [], False
        for ln in out.splitlines():  # the UI thread only (its TID is the pid); the rest are Qt's helpers
            if ln.startswith("TID "):
                mine = ln.split()[1].rstrip(":") == str(pid)
            if mine:
                keep.append(ln)
        with open(log, "a", encoding="utf-8") as f:
            f.write(f"----- {time.strftime('%Y-%m-%d %H:%M:%S')}  pid {pid}  Qt's stack of the UI thread, "
                    f"{stalled:.0f} s into the freeze\n" + ("\n".join(keep) or out[-4000:]) + "\n")


if __name__ == "__main__":
    _watch_native(int(sys.argv[1]), sys.argv[2], float(sys.argv[3]))

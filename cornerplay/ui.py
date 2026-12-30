"""The interface, kept only while it is needed (Linux and Windows alike).

Everything that keeps working out of sight (downloads, installs, playtime, the tray, controller
shortcuts, update checks) lives in Python (app.py). The interface (Main.qml and every page in it)
is most of Cornerplay's memory: a few hundred MB once the covers are in. So when the window has been
out of sight for a while (in the tray, or while a game runs), it is let go, and the memory given
back to the system; opening Cornerplay, or a shortcut that needs a page of it (the game panel,
quick access, the launcher), builds it again in a second or two.

Settings > General > "Free memory while in the tray" (light_background, on by default).
"""
import ctypes
import gc
import linecache
import os
import sys

from PySide6.QtCore import QObject, QTimer, Signal

from . import hangs
from .config import settings

IDLE_MS = int(os.environ.get("CORNERPLAY_UI_IDLE_MS") or 60_000)  # hidden this long before the interface is let go

# --- the compiled interface, kept fresh -----------------------------------------------------------
# Qt keeps the interface compiled in the cache folder (qmlcache). Built from it, the window takes
# a quarter of a second; after an update (or an edit to a dev checkout) the QML is newer than
# that, and compiling it again holds the window up for a second and a half (threads.txt). So when
# the files changed while the window is not there, they are compiled in a process of their own,
# at low priority (`cornerplay --check` fills the same cache), and the next build is quick.
QML_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "qml")


def _stamp_path():
    from .config import CACHE_DIR
    return os.path.join(str(CACHE_DIR), "qml_compiled.stamp")


def qml_newest(qml_dir=QML_DIR) -> float:
    """When the newest QML or JS file of the interface last changed (0 when there are none)."""
    try:
        return max((e.stat().st_mtime for e in os.scandir(qml_dir) if e.name.endswith((".qml", ".js"))), default=0.0)
    except OSError:
        return 0.0


def qml_compiled_since(stamp=None, qml_dir=QML_DIR) -> bool:
    """True when the cache was filled after the interface's files last changed."""
    try:
        return os.path.getmtime(stamp or _stamp_path()) >= qml_newest(qml_dir)
    except OSError:
        return False


def note_compiled(stamp=None):
    """The interface was just compiled (built, or warmed): the cache matches the files."""
    path = stamp or _stamp_path()
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w"):
            pass
    except OSError:
        pass


_warming = None  # the warm-up process, while it runs


def warm_compiled(stamp=None):
    """Compile the interface in the background when the cache is behind its files. Returns the
    process started (None when nothing needed doing, or one already runs)."""
    global _warming
    if _warming is not None and _warming.poll() is None:
        return None
    if qml_compiled_since(stamp):
        return None
    import subprocess
    from .osinfo import python_argv
    started = qml_newest()
    try:
        _warming = subprocess.Popen(python_argv("cornerplay", "--check"), stdin=subprocess.DEVNULL,
                                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                    env=dict(os.environ, QT_QPA_PLATFORM="offscreen"))
    except OSError:
        _warming = None
        return None
    try:  # from here, not by code run in the new process: with other threads about, that can lock up
        os.setpriority(os.PRIO_PROCESS, _warming.pid, 15)
    except (OSError, AttributeError):  # it ended already; Windows
        pass

    def done():
        if _warming is None or _warming.poll() is None:
            QTimer.singleShot(2000, done)
            return
        if _warming.returncode == 0 and qml_newest() <= started:  # files changed meanwhile: not yet
            note_compiled(stamp)
    QTimer.singleShot(2000, done)
    return _warming


def limit_malloc_arenas():
    """glibc gives each thread that allocates its own memory pool (up to 8 per core), and memory
    freed in one stays there; Cornerplay's many short background jobs left a few hundred MB that
    way. Two pools are plenty for an app like this.

    Decoded covers are the other half: glibc raises the size from which a block is its own
    mapping (given back the moment it is freed) up to 32 MB as big blocks come and go, and from
    then on pictures land in the pools and leave holes there. Fixed at 64 KB, every picture goes
    straight back to the system: about 60 MB less with the library open. Call before the worker
    threads start."""
    if sys.platform.startswith("linux"):
        try:
            libc = ctypes.CDLL("libc.so.6")
            libc.mallopt(-8, 2)            # M_ARENA_MAX
            libc.mallopt(-3, 64 * 1024)    # M_MMAP_THRESHOLD (setting it also stops it growing)
            libc.mallopt(-1, 128 * 1024)   # M_TRIM_THRESHOLD
        except (OSError, AttributeError):
            pass


def drop_caches():
    """What only the window needs and is read again from disk when asked for: the games' details,
    and where every game keeps its saves."""
    for name in ("cornerplay.details", "cornerplay.savebackup"):
        mod = sys.modules.get(name)
        if mod is not None:
            mod.forget()


def give_back_memory():
    """Hand freed memory back to the system (glibc keeps it otherwise; Windows trims the working set)."""
    linecache.clearcache()  # Python keeps the source of every file it ever showed a line of (~11 MB)
    gc.collect()
    try:
        if sys.platform.startswith("linux"):
            ctypes.CDLL("libc.so.6").malloc_trim(0)
        elif os.name == "nt":
            k32 = ctypes.windll.kernel32
            k32.SetProcessWorkingSetSize(k32.GetCurrentProcess(), ctypes.c_size_t(-1), ctypes.c_size_t(-1))
    except (OSError, AttributeError):
        pass


class Ui(QObject):
    windowChanged = Signal(object)  # the new window (None once let go)

    def __init__(self, qapp, build):
        super().__init__(qapp)
        self.qapp, self._build = qapp, build
        self.engine = None
        self.window = None
        self.built_once = False
        self._idle = QTimer(self)
        self._idle.setSingleShot(True)
        self._idle.setInterval(IDLE_MS)
        self._idle.timeout.connect(self._idle_unload)
        self.busy = lambda: False  # set by the tray: True while something needs the window kept
        self.warm = True  # compile changed QML in the background once let go (off for --demo and tests)

    # --- building -------------------------------------------------------------------------------
    def load(self, hidden=False) -> bool:
        if self.window is not None:
            return True
        hangs.resume()  # a window that can freeze: watched again
        engine = self._build(hidden)
        if not engine.rootObjects():
            return False
        self.engine = engine
        self.window = engine.rootObjects()[0]
        self.built_once = True
        note_compiled()  # building it filled the cache
        self.window.visibleChanged.connect(self._visible_changed)
        self.windowChanged.emit(self.window)
        if hidden:
            self._idle.start()
        return True

    def run(self, fn):
        """Do fn once the interface exists (right away when it does)."""
        if self.window is not None:
            fn()
            return
        if self.load(hidden=True):
            QTimer.singleShot(400, fn)  # its Connections and windows are ready by then
            self._idle.start()

    # --- letting go -----------------------------------------------------------------------------
    def _visible_changed(self, visible):
        if visible:
            self._idle.stop()
        else:
            self._idle.start()

    def _idle_unload(self):
        if self.window is None or self.window.isVisible():
            return
        if not settings.get("light_background", True) or self.busy():
            self._idle.start()  # look again later
            return
        if any(w.isVisible() for w in self.qapp.topLevelWindows()):
            self._idle.start()  # a panel or dialog of it is on screen
            return
        self.unload()

    def unload(self, now=False):
        if self.window is None:
            return
        engine, window = self.engine, self.window
        self.engine = self.window = None
        self.windowChanged.emit(None)
        try:
            window.visibleChanged.disconnect(self._visible_changed)
        except (RuntimeError, TypeError):
            pass
        if now:
            del window
            del engine
            return
        for obj in engine.rootObjects():
            obj.deleteLater()
        engine.deleteLater()
        del window, engine
        QTimer.singleShot(1500, self._settle)  # after Qt has really deleted it
        QTimer.singleShot(40_000, self._settle)  # Qt's idle worker threads are gone by then too
        if self.warm:
            QTimer.singleShot(5000, warm_compiled)  # quick to build again, even if the files changed meanwhile

    def _settle(self):
        """The window is gone: stop what only serves a window, and give the memory back."""
        if self.window is not None:
            return  # opened again meanwhile
        hangs.pause()
        drop_caches()
        give_back_memory()

"""Drive the demo window (off screen) and print what it shows, as JSON: the A to Z strip, the
Slate look and the Sidebar setting. tests/test_ui_probe.py runs it.

    QT_QPA_PLATFORM=offscreen python3 tools/ui_probe.py
"""
import json
import atexit
import os
import shutil
import sys
import tempfile
from pathlib import Path

os.environ["QT_QPA_PLATFORM"] = "offscreen"  # never on your screen, whatever the session sets (wayland;xcb)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
sys.argv = ["cornerplay", "--demo"]
# A throwaway config and data folder: the demo's settings changes never reach your own
# (~/.config/cornerplay). Removed when the tool ends.
_SANDBOX = tempfile.mkdtemp(prefix="cornerplay-tool-")
atexit.register(shutil.rmtree, _SANDBOX, True)
os.environ["XDG_CONFIG_HOME"] = os.path.join(_SANDBOX, "config")
os.environ["XDG_DATA_HOME"] = os.path.join(_SANDBOX, "data")

from PySide6.QtCore import Q_ARG, QMetaObject, QObject, QTimer  # noqa: E402
from PySide6.QtQml import QQmlEngine  # noqa: E402
from PySide6.QtWidgets import QApplication  # noqa: E402

import cornerplay.__main__ as cp_main  # noqa: E402

out = {}


def later(ms, fn):
    QTimer.singleShot(ms, fn)


def window():
    return next(w for w in QApplication.instance().topLevelWindows() if w.findChild(QObject, "libraryGrid"))


def app_object(win):
    return QQmlEngine.contextForObject(win).contextProperty("app")


def step1():
    win = window()
    app = app_object(win)
    app.setSetting("sort", "name")
    app.setSetting("desk_skin", "")
    win.setProperty("azMin", 5)
    later(1200, step2)


def step2():
    win = window()
    strip, grid = win.findChild(QObject, "azStrip"), win.findChild(QObject, "libraryGrid")
    ctx = QQmlEngine.contextForObject(win)
    app, lib = ctx.contextProperty("app"), ctx.contextProperty("library")
    out["available"] = strip.property("available")
    letters = strip.property("letters")
    out["letters"] = list(letters.toVariant() if hasattr(letters, "toVariant") else letters)
    out["room"] = grid.property("azRoom")
    QMetaObject.invokeMethod(strip, "jump", Q_ARG("QVariant", "H"))
    out["after_jump"] = strip.property("at")
    idx = grid.property("currentIndex")
    out["jumped_title"] = app.game(lib.keyAt(idx)).get("title") if idx >= 0 else ""
    win.setProperty("azMin", 60)
    later(400, step3)


def step3():
    win = window()
    out["hidden_small"] = not win.findChild(QObject, "azStrip").property("available")
    app = app_object(win)
    app.setSetting("desk_skin", "slate")
    later(800, step4)


def step4():
    win = window()
    out["slate"] = win.property("slate")
    out["rail"] = win.property("rail")
    # Settings > Appearance > Sidebar: the eye and the arrows send JS arrays, which must be saved
    from cornerplay.config import settings
    QMetaObject.invokeMethod(win, "toggleSide", Q_ARG("QVariant", "installed"))
    out["hidden"] = settings.get("sidebar_hidden")
    QMetaObject.invokeMethod(win, "moveStore", Q_ARG("QVariant", "gog"), Q_ARG("QVariant", -1))
    out["order"] = (settings.get("sidebar_order") or [])[:3]
    print(json.dumps(out))
    QApplication.instance().quit()


real_exec = QApplication.exec
QApplication.exec = staticmethod(lambda *a, **k: (later(3000, step1), real_exec(*a, **k))[1])
sys.exit(cp_main.main())

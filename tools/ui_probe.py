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

from PySide6.QtCore import Q_ARG, QMetaObject, QObject, Qt, QTimer, qInstallMessageHandler  # noqa: E402
from PySide6.QtQml import QQmlEngine  # noqa: E402
from PySide6.QtTest import QTest  # noqa: E402
from PySide6.QtWidgets import QApplication  # noqa: E402

import cornerplay.__main__ as cp_main  # noqa: E402

out = {}
# Every QML warning while the probe runs (a page that names something it cannot see, a binding
# loop...): the test wants none.
warnings = []


def _messages(kind, ctx, msg):
    if "Error transferring" in (msg or ""):
        return  # art a store no longer has (404): the cover falls back, nothing is wrong here
    if "qml" in (msg or "").lower() or (ctx and ctx.file and ctx.file.endswith(".qml")):
        warnings.append(f"{ctx.file}:{ctx.line}: {msg}" if ctx and ctx.file else msg)


qInstallMessageHandler(_messages)


def later(ms, fn):
    QTimer.singleShot(ms, fn)


def _fail(kind, value, tb):  # a step that breaks ends the probe at once instead of hanging the test
    sys.__excepthook__(kind, value, tb)
    os._exit(1)


sys.excepthook = _fail


def window():
    return next(w for w in QApplication.instance().topLevelWindows() if w.findChild(QObject, "libraryGrid"))


def app_object(win):
    return QQmlEngine.contextForObject(win).contextProperty("app")


def step1():
    win = window()
    app = app_object(win)
    app.setSetting("sort", "name")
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
    later(800, step4)


def step4():
    win = window()
    out["rail"] = win.property("rail")
    # Settings > Appearance > Sidebar: the eye and the arrows send JS arrays, which must be saved
    from cornerplay.config import settings
    QMetaObject.invokeMethod(win, "toggleSide", Q_ARG("QVariant", "installed"))
    out["hidden"] = settings.get("sidebar_hidden")
    QMetaObject.invokeMethod(win, "moveStore", Q_ARG("QVariant", "gog"), Q_ARG("QVariant", -1))
    out["order"] = (settings.get("sidebar_order") or [])[:3]
    QMetaObject.invokeMethod(win, "togglePin", Q_ARG("QVariant", "steam"))
    out["pinned"] = [settings.get("sidebar_pinned"), win.findChild(QObject, "placesMenu").property("visible")]
    win.requestActivate()
    QMetaObject.invokeMethod(win.findChild(QObject, "placesMenu"), "open")
    later(400, step4b)


def step4b():
    """Escape closes a small menu."""
    win = window()
    menu = win.findChild(QObject, "placesMenu")
    opened = menu.property("visible")
    QTest.keyClick(win, Qt.Key_Escape)
    later(400, lambda: (out.update(escape=[opened, menu.property("visible")]), step5()))


def step5():
    """The pages built on first use (GamePage, the store, mods): none exists before it is opened."""
    win = window()
    ctx = QQmlEngine.contextForObject(win)
    lib = ctx.contextProperty("library")
    out["lazy_before"] = [n for n in ("detail", "storePage", "modsPage") if win.findChild(QObject, n) is not None]
    key = lib.keyAt(0)
    out["game_key"] = key
    QMetaObject.invokeMethod(win, "select", Q_ARG("QVariant", key))
    later(900, step6)


def step6():
    win = window()
    out["detail_open"] = bool(win.property("detailOpen"))
    page = win.property("detail")
    out["detail_title"] = page.property("heading") if page is not None else None
    # another game picked while the page is up: a half-typed note stays with its own game
    ctx = QQmlEngine.contextForObject(win)
    app = ctx.contextProperty("app")
    first, other = "steam:1245620", "epic:504230"
    QMetaObject.invokeMethod(win, "select", Q_ARG("QVariant", first))
    note = next(o for o in page.findChildren(QObject) + win.findChildren(QObject) if o.property("forKey") is not None)
    out["note_for"] = note.property("forKey")
    note.setProperty("text", "at the bridge")
    note.setProperty("typed", True)
    QMetaObject.invokeMethod(win, "select", Q_ARG("QVariant", other))
    out["notes"] = [app.game(first).get("note"), app.game(other).get("note") or "", note.property("text")]
    # Play on the page: the launch shows over it
    app.launching.emit(other, "start")
    card = win.findChild(QObject, "launchCard")
    layer = card.parentItem().childItems() if card.parentItem() else []
    pages = [i for i, o in enumerate(layer) if "PopupItem" in o.metaObject().className()]
    out["launch_over_page"] = [card.property("key") == other, bool(pages) and card in layer and layer.index(card) > max(pages)]
    app.launching.emit(other, "cancel")
    page.close()
    # a game that is hidden leaves the banner and its place in the grid
    grid = win.findChild(QObject, "libraryGrid")
    app.setHidden(other, True)
    QApplication.processEvents()
    QApplication.processEvents()
    lib = ctx.contextProperty("library")
    out["cards"] = [grid.property("count"), other in [lib.keyAt(i) for i in range(grid.property("count"))]]
    hero = win.property("heroInfo")
    out["hero_hidden"] = (hero.toVariant() if hasattr(hero, "toVariant") else hero).get("key") == other
    QMetaObject.invokeMethod(win, "openStore")
    later(700, step7)


def step7():
    win = window()
    out["store_open"] = bool(win.property("storeOpen"))
    win.property("storePage").close()
    QMetaObject.invokeMethod(win, "openMods", Q_ARG("QVariant", out["game_key"]))
    later(700, step8)


def step8(tries=[0]):
    win = window()
    mods = win.property("modsPage")
    out["mods_open"] = bool(mods and mods.property("opened"))
    if not out["mods_open"] and tries[0] < 12:  # built on first use: on a busy PC 700 ms was sometimes not enough
        tries[0] += 1
        later(200, step8)
        return
    if mods:
        mods.close()
    out["prefs_before"] = win.property("prefs") is not None
    QMetaObject.invokeMethod(win, "needPrefs")
    prefs = win.property("prefs")
    prefs.setProperty("tab", 0)
    QMetaObject.invokeMethod(prefs, "open")
    later(500, lambda: step9(0))


def step9(tab):
    """Every Settings tab, then its search (Row2 and Toggle light up through win.prefsQuery)."""
    win = window()
    prefs = win.property("prefs")
    if tab < 5:
        prefs.setProperty("tab", tab)
        later(350, lambda: step9(tab + 1))
        return
    out["prefs_open"] = bool(prefs.property("opened"))
    prefs.setProperty("query", "controller")
    later(300, step10)


def step10():
    win = window()
    out["prefs_query"] = win.property("prefsQuery")
    folds = [f for f in win.findChildren(QObject, "settingsFold")]
    out["folds_found"] = sorted(f.property("title") for f in folds if f.property("shown"))
    win.property("prefs").setProperty("query", "")
    out["folds_open"] = sorted(f.property("title") for f in folds if f.property("shown"))
    win.property("prefs").close()
    out["warnings"] = warnings[:20]
    print(json.dumps(out))
    QApplication.instance().quit()


real_exec = QApplication.exec
QApplication.exec = staticmethod(lambda *a, **k: (later(3000, step1), real_exec(*a, **k))[1])
sys.exit(cp_main.main())

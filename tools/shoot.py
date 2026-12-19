"""Screenshots of Cornerplay's demo library, with no window on screen (for docs and design checks).

    python3 tools/shoot.py OUTDIR [actions...]

Actions run one after another, 0.6 s apart after a 2.5 s start:
    wait:MS       wait longer          shot:NAME     save OUTDIR/NAME.png
    key:Name      a key (Qt.Key_Name)  ctrl:X        Ctrl+X (ctrl:Comma for Ctrl+,)
    type:text     type text            click:x,y     a click         hover:x,y   move the pointer there      wheel:x,y,dy  scroll there (dy < 0: down)
    rclick:x,y    a right click        mods:KEY      a game's mods page
    call:obj:method:arg   call a QML function with one argument
    crash:KEY:text the 'closed right away' window, as if KEY's log said text
    open:NAME     call show() on the object with that objectName
    opts:KEY      open a game's Options (opts:custom:abc123)
    panel:NAME    save the in-game panel   quick:NAME    save quick access over a game (cshift:A opens it)
    size:WxH      resize the window    recap:KEY     show the after-session card for a demo game
    unlocks:KEY   sample achievements on that card
    tv            start in TV mode     js:EXPR       run QML in the main window (js:win.need(statsBoxLoader).show())
Environment: SHOT_CFG='{"view": "list"}' runs with these settings in a throwaway copy of your
config; SHOT_SEEN=key1,key2 marks demo games as bought an hour ago (the NEW ribbon);
SHOT_SESSIONS='epic:504230=95,40,130' gives a demo game play sessions (minutes, newest first)
in a throwaway data folder; SHOT_BACKEND=software renders without a GPU.
"""
import os, sys
os.environ["QT_QPA_PLATFORM"] = "offscreen"  # never on your screen, whatever the session sets (wayland;xcb)
os.environ.setdefault("QT_QUICK_BACKEND", os.environ.get("SHOT_BACKEND", ""))
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
out = sys.argv[1]; acts = sys.argv[2:]
import json, tempfile, shutil
cfg = os.environ.get("SHOT_CFG", "{}")  # always a throwaway copy: your own settings are never written
if cfg is not None:
    d = tempfile.mkdtemp(prefix="cpcfg")
    src = os.path.expanduser("~/.config/cornerplay")
    if os.path.isdir(src):
        shutil.copytree(src, d + "/cornerplay", ignore=shutil.ignore_patterns("*.lock"))
    os.makedirs(d + "/cornerplay", exist_ok=True)
    try:
        st = json.load(open(d + "/cornerplay/settings.json"))
    except (OSError, ValueError):
        st = {}
    st.update(json.loads(cfg or "{}"))
    json.dump(st, open(d + "/cornerplay/settings.json", "w"))
    os.environ["XDG_CONFIG_HOME"] = d
    if os.environ.get("SHOT_SESSIONS"):
        import time
        dd = tempfile.mkdtemp(prefix="cpdata")
        real = os.path.expanduser("~/.local/share/cornerplay/people")
        names = os.listdir(real) if os.path.isdir(real) else []
        log, t = [], time.time() - 3600
        for spec in os.environ["SHOT_SESSIONS"].split(";"):
            key, _, mins = spec.partition("=")
            for i, m in enumerate(int(x) for x in mins.split(",")):
                end = t - i * 2 * 86400
                log.append([key, int(end - m * 60), int(end)])
        for n in set(names + ["me"]):
            os.makedirs(f"{dd}/cornerplay/people/{n}", exist_ok=True)
            json.dump(log, open(f"{dd}/cornerplay/people/{n}/sessions-shot.json", "w"))
        os.environ["XDG_DATA_HOME"] = dd
    if os.environ.get("SHOT_SEEN"):
        import time
        seen = {"stores": ["steam", "epic", "gog", "amazon", "battlenet"], "keys": {k: int(time.time()) - 3600 for k in os.environ["SHOT_SEEN"].split(",")}}
        json.dump(seen, open(d + "/cornerplay/first_seen.json", "w"))
sys.argv = ["cornerplay"] + ([] if os.environ.get("SHOT_REAL") else ["--demo"]) + (["--tv"] if "tv" in acts else [])  # SHOT_REAL=1: your own library (settings still a throwaway copy)
from PySide6.QtWidgets import QApplication
from PySide6.QtCore import QTimer, Qt, QPointF, QEvent
from PySide6.QtGui import QGuiApplication, QKeyEvent, QMouseEvent
import cornerplay.__main__ as m
import cornerplay.app as A
_oi = A.AioLaunch.__init__
def _ni(self, *a, **k):
    _oi(self, *a, **k); A._shot_instance = self
A.AioLaunch.__init__ = _ni
orig = QApplication.exec
def run(*_):
    win = [w for w in QGuiApplication.topLevelWindows() if w.isVisible() or True][0]
    W, H = map(int, os.environ.get("SHOT_SIZE", "1600x960").split("x")); win.resize(W, H); win.show()
    QTimer.singleShot(300, lambda: (win.setMinimumSize(win.minimumSize().boundedTo(__import__("PySide6.QtCore", fromlist=["QSize"]).QSize(W, H))), win.resize(W, H)))
    t = 2500
    for a in acts:
        if a == "tv": continue
        k, _, v = a.partition(":")
        if k == "wait": t += int(v); continue
        def do(k=k, v=v):
            w = [x for x in QGuiApplication.topLevelWindows() if x.isVisible()][0]
            if k in ("key", "type"):  # keys go where the focus is (the in-game panel, when open)
                w = QGuiApplication.focusWindow() or w
            if k == "shot":
                w.grabWindow().save(f"{out}/{v}.png"); print("saved", v, flush=True)
            elif k == "win":  # win:TITLE:NAME saves another window of Cornerplay's (win:launcher:ql)
                part, name = v.split(":", 1)
                p = [x for x in QGuiApplication.topLevelWindows() if x.isVisible() and part.lower() in x.title().lower()]
                if p:
                    p[0].grabWindow().save(f"{out}/{name}.png"); print("saved", name, flush=True)
            elif k in ("panel", "quick"):  # the in-game panel or quick access, windows of their own
                p = [x for x in QGuiApplication.topLevelWindows() if x.isVisible() and ("panel" if k == "panel" else "quick access") in x.title()]
                if p:
                    p[0].grabWindow().save(f"{out}/{v}.png"); print("saved", v, flush=True)
            elif k == "key":
                code = getattr(Qt, "Key_" + v)
                for typ in (QEvent.KeyPress, QEvent.KeyRelease):
                    QGuiApplication.sendEvent(w, QKeyEvent(typ, code, Qt.NoModifier))
            elif k == "type":
                for ch in v:
                    for typ in (QEvent.KeyPress, QEvent.KeyRelease):
                        QGuiApplication.sendEvent(w, QKeyEvent(typ, 0, Qt.NoModifier, ch))
            elif k == "cshift":
                for typ in (QEvent.KeyPress, QEvent.KeyRelease):
                    QGuiApplication.sendEvent(w, QKeyEvent(typ, ord(v.upper()), Qt.ControlModifier | Qt.ShiftModifier))
            elif k == "ctrl":
                code = getattr(Qt, "Key_" + v) if len(v) > 1 else ord(v.upper())
                for typ in (QEvent.KeyPress, QEvent.KeyRelease):
                    QGuiApplication.sendEvent(w, QKeyEvent(typ, code, Qt.ControlModifier))
            elif k == "open":  # open:objectName calls that object's show() (a dialog, a page)
                from PySide6.QtCore import QMetaObject, QObject as _QO
                obj = w.findChild(_QO, v) if hasattr(w, "findChild") else None
                if obj is None:
                    for x in QGuiApplication.topLevelWindows():
                        obj = x.findChild(_QO, v) if hasattr(x, "findChild") else None
                        if obj is not None:
                            break
                if obj is not None:
                    QMetaObject.invokeMethod(obj, "show")
            elif k == "opts":  # opts:KEY opens that game's Options
                from PySide6.QtCore import QMetaObject, QObject as _QO, Q_ARG
                for x in QGuiApplication.topLevelWindows():
                    obj = x.findChild(_QO, "gameOpts") if hasattr(x, "findChild") else None
                    if obj is not None:
                        QMetaObject.invokeMethod(obj, "show", Q_ARG("QVariant", v))
                        break
            elif k == "js":  # js:EXPR evaluated in the main window's QML scope: js:win.need(statsBoxLoader).show()
                from PySide6.QtCore import QObject as _QO
                from PySide6.QtQml import QQmlEngine, QQmlExpression
                for x in QGuiApplication.topLevelWindows():
                    if hasattr(x, "findChild") and x.findChild(_QO, "libraryGrid") is not None:
                        ex = QQmlExpression(QQmlEngine.contextForObject(x), x, v)
                        ex.evaluate()
                        if ex.hasError():
                            print("js error:", ex.error().toString(), flush=True)
                        break
            elif k == "crash":  # crash:KEY:log text  -> the "closed right away" window for that game
                import cornerplay.app as A
                import tempfile as _tf
                key2, txt = v.split(":", 2)[0] + ":" + v.split(":", 2)[1], v.split(":", 2)[2]
                f = _tf.NamedTemporaryFile("w", suffix=".log", delete=False); f.write("info: starting\n" + txt + "\nwine: exiting\n"); f.close()
                inst = A._shot_instance
                inst._after_session({"key": key2, "title": inst.model.find(key2).title, "started": 100, "since": 104, "log": f.name, "exit": 1})
            elif k == "recap":
                import cornerplay.app as A
                inst = A._shot_instance
                inst._recap(v, 4380)
            elif k == "unlocks":  # unlocks:KEY  the session's achievements on the after-session card (recap:KEY first)
                import cornerplay.app as A
                inst = A._shot_instance
                inst.achievementsUnlocked.emit(v, [dict(x, told=True) for x in inst._ach_demo(v)[:2]])
            elif k == "size":
                W, H = map(int, v.split("x")); w.setMinimumSize(w.minimumSize().boundedTo(__import__("PySide6.QtCore", fromlist=["QSize"]).QSize(W, H))); w.resize(W, H)
            elif k == "rclick":
                x, y = map(float, v.split(","))
                for typ in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
                    QGuiApplication.sendEvent(w, QMouseEvent(typ, QPointF(x, y), QPointF(x, y), Qt.RightButton, Qt.RightButton if typ == QEvent.MouseButtonPress else Qt.NoButton, Qt.NoModifier))
            elif k == "call":  # call:objectName:method:arg  (e.g. call:installBox:ask:gog:1174180)
                from PySide6.QtCore import QMetaObject, QObject as _QO, Q_ARG
                name, meth, arg = v.split(":", 2)
                for x in QGuiApplication.topLevelWindows():
                    obj = x if name == "root" else x.findChild(_QO, name) if hasattr(x, "findChild") else None
                    if obj is not None:  # call:root:select:steam:220 opens a game's page
                        QMetaObject.invokeMethod(obj, meth, Q_ARG("QVariant", arg))
                        break
            elif k == "problem":  # problem:KEY  a sample "closed right away" (the problem dialog or TV sheet)
                ap = sys.modules["cornerplay.app"]._shot_instance
                ap.launchProblem.emit(v, {"title": (ap.model.find(v).title if ap.model.find(v) else "The game"),
                                          "cause": "The game crashed inside Proton", "fix": "proton",
                                          "detail": "It stopped before its window showed. Another Proton version often helps."})
            elif k == "mods":  # mods:KEY opens that game's mods page
                from PySide6.QtCore import QMetaObject, QObject as _QO, Q_ARG
                for x in QGuiApplication.topLevelWindows():
                    if hasattr(x, "findChild") and x.findChild(_QO, "libraryGrid") is not None:
                        QMetaObject.invokeMethod(x, "openMods", Q_ARG("QVariant", v))  # built on first use
                        break
            elif k == "hover":
                x, y = map(float, v.split(","))
                QGuiApplication.sendEvent(w, QMouseEvent(QEvent.MouseMove, QPointF(x, y), QPointF(x, y), Qt.NoButton, Qt.NoButton, Qt.NoModifier))
            elif k == "wheel":
                from PySide6.QtGui import QWheelEvent
                from PySide6.QtCore import QPoint
                x, y, dy = map(float, v.split(","))
                for _ in range(int(abs(dy) // 120) or 1):
                    QGuiApplication.sendEvent(w, QWheelEvent(QPointF(x, y), QPointF(x, y), QPoint(0, 0), QPoint(0, 120 if dy > 0 else -120),
                                                             Qt.NoButton, Qt.NoModifier, Qt.NoScrollPhase, False))
            elif k == "click":
                x, y = map(float, v.split(","))
                for typ in (QEvent.MouseButtonPress, QEvent.MouseButtonRelease):
                    QGuiApplication.sendEvent(w, QMouseEvent(typ, QPointF(x, y), QPointF(x, y), Qt.LeftButton, Qt.LeftButton if typ == QEvent.MouseButtonPress else Qt.NoButton, Qt.NoModifier))
        QTimer.singleShot(t, do); t += 600
    QTimer.singleShot(t + 500, QApplication.quit)
    return orig()
QApplication.exec = run
m.main()

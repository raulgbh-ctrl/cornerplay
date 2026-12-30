"""TV mode's on-screen keyboard, driven with the arrows as a controller does (TvTextPrompt.qml)."""
import os
import subprocess
import sys
from pathlib import Path

import cornerplay

RUN = """
import sys
from PySide6.QtCore import QObject, Property, Qt, QUrl, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest
gui = QGuiApplication([])
class App(QObject):
    still = Property(bool, lambda s: True, constant=True)
    light = Property(bool, lambda s: True, constant=True)
    dpr = Property(float, lambda s: 1.0, constant=True)
    @Slot(str)
    def uiSound(self, name): pass
    @Slot(str, result=str)
    def uiIcon(self, name): return ""
fake = App(); view = QQuickView(); view.rootContext().setContextProperty("app", fake); view.rootContext().setContextProperty("pad", {"connected": False, "style": "xbox"}); view.resize(1280, 720)
view.setResizeMode(QQuickView.SizeRootObjectToView)
view.engine().warnings.connect(lambda ws: [print("WARNING", w.toString()) for w in ws])
c = {k: "gray" for k in ("primary", "onPrimary", "surfaceContainer", "surfaceContainerHighest", "onSurface", "onSurfaceVariant", "outline", "outlineVariant", "error", "secondary", "tertiary")}
view.setInitialProperties({"theme": c, "tint": c})
view.setSource(QUrl.fromLocalFile(sys.argv[1] + "/TvTextPrompt.qml")); view.show()
kb = view.rootObject()
def press(*names):
    for n in names: QTest.keyClick(view, getattr(Qt, "Key_" + n))
def keys(item=None):
    for i in (item or kb).childItems():
        if i.property("k"): yield i
        yield from keys(i)
from PySide6.QtQml import QQmlExpression, QQmlEngine
QQmlExpression(QQmlEngine.contextForObject(kb), kb, 'ask("Name", "", false)').evaluate()
for step in (["Return"], ["Right", "Return"], ["Down", "Return"], ["Up", "Left", "Left", "Return"]):
    press(*step); print(kb.property("text"))
for page in ("letters", "symbols"):
    for _ in range(5):          # at each row's last key: to the other page and back
        press("Down")
        for _ in range(12):
            lit = [k for k in keys() if k.property("lit")]
            assert len(lit) == 1, (page, len(lit))
            if lit[0].property("index") == max(k.property("index") for k in keys() if k.y() == 0 and k.parentItem() is lit[0].parentItem()): break
            press("Right")
        press("PageDown"); assert len([k for k in keys() if k.property("lit")]) == 1, page
        press("PageUp")
    print(page, "fits", all(k.x() + k.width() <= k.parentItem().width() for k in keys()))
    press("PageDown")
import os; sys.stdout.flush(); os._exit(0)     # taking the window apart at exit warns on Windows
"""


def test_the_arrows_choose_a_key_on_both_pages():
    qml = Path(cornerplay.__file__).parent / "qml"
    out = subprocess.run([sys.executable, "-c", RUN, str(qml)], capture_output=True, text=True, timeout=60,
                         env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"))
    assert out.stdout.splitlines() == ["q", "qw", "qws", "qwsp", "letters fits True", "symbols fits True"], out.stdout + out.stderr[-2000:]

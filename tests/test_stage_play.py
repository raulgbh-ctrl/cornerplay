"""The Play button while something is done to the game: what it says and how far it is filled (StagePlay.qml)."""
import os
import subprocess
import sys
from pathlib import Path

import cornerplay

RUN = """
import sys
from PySide6.QtCore import QObject, Property, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
gui = QGuiApplication([])
class App(QObject):
    still = Property(bool, lambda s: True, constant=True)
    titleFamily = Property(str, lambda s: "Sans", constant=True)
    theme = Property("QVariantMap", lambda s: {"primary": "#ff2a24"}, constant=True)
fake = App(); view = QQuickView(); view.rootContext().setContextProperty("app", fake)
view.setInitialProperties({"text": "Play", "colour": "#e83e8c", "own": {"family": "Cinzel", "weight": 600}})
view.setSource(QUrl.fromLocalFile(sys.argv[1] + "/StagePlay.qml")); view.show()
b = view.rootObject(); widths = set()
for job, progress in (("", -1), ("install", -1), ("install", 0), ("install", 42.7), ("install", 100), ("paused", 42), ("paused", -1), ("queued", -1), ("uninstall", 50), ("", -1)):
    b.setProperty("job", job); b.setProperty("progress", progress)
    print(job, progress, "|", b.property("says"), "|", round(b.property("filled"), 3))
    if job == "install" and progress >= 0: widths.add(round(b.property("implicitWidth")))
print("widths", len(widths)); print("set in", b.property("lettered").family())
"""


def test_the_button_says_what_is_done_and_fills_as_far_as_it_has_come():
    qml = Path(cornerplay.__file__).parent / "qml"
    out = subprocess.run([sys.executable, "-c", RUN, str(qml)], capture_output=True, text=True, timeout=60,
                         env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"))
    lines = out.stdout.splitlines()
    assert lines == [" -1 | Play | 1.0", "install -1 | Starting… | 0.0", "install 0 | Installing 0% | 0.0", "install 42.7 | Installing 42% | 0.427",
                     "install 100 | Installing 100% | 1.0", "paused 42 | Paused 42% | 0.42", "paused -1 | Paused | 0.0", "queued -1 | Queued | 0.0",
                     "uninstall 50 | Removing | 0.0", " -1 | Play | 1.0", "widths 1", "set in Cinzel"], out.stdout + out.stderr[-2000:]

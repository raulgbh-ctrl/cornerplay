"""Living stage: what is seen in a game's wide art (stage.py), and the room around it (theme.py)."""
import os
import re
import subprocess
import sys
from pathlib import Path

import pytest
from PySide6.QtCore import QRect, QUrl
from PySide6.QtGui import QColor, QImage, QPainter

from cornerplay import stage, theme


@pytest.fixture
def art(tmp_path, monkeypatch):
    """A flat dark picture with one bright, detailed figure on its right."""
    monkeypatch.setattr(stage, "DIR", tmp_path / "stage")
    img = QImage(960, 440, QImage.Format_RGB32)
    img.fill(QColor("#10131a"))
    p = QPainter(img)
    for i in range(12):
        p.fillRect(QRect(640 + i * 14, 90 + i % 3 * 12, 9, 300), QColor("#e0452f" if i % 2 else "#ffd9a0"))
    p.end()
    path = tmp_path / "hero.png"
    assert img.save(str(path))
    return QUrl.fromLocalFile(str(path)).toString()


def test_the_words_go_where_the_picture_is_quiet(art):
    facts = stage.compute(art)
    assert facts["side"] == "left"
    assert facts["cx"] > .55
    assert facts["style"] in ("slash", "hush", "monolith", "poster")
    assert QColor(facts["key"]).isValid()


def test_a_picture_is_looked_at_once(art, monkeypatch):
    first = stage.compute(art)
    monkeypatch.setattr(stage, "study", lambda _img: pytest.fail("looked at again"))
    assert stage.compute(art) == first == stage.cached(art)
    monkeypatch.setattr(stage, "VERSION", stage.VERSION + 1)
    assert stage.cached(art) is None


def test_no_picture_is_no_stage(art, tmp_path):
    assert stage.compute(QUrl.fromLocalFile(str(tmp_path / "none.png")).toString()) is None


@pytest.mark.parametrize("name", theme.PRESETS)
def test_the_room_is_dark_and_reads_with_every_theme(name):
    room = theme.dark_room(theme.preset(name))
    assert room["dark"] and room["background"] == theme.ROOM["background"]
    for ink, least in (("onSurface", 7), ("onSurfaceVariant", 4.5), ("outline", 4.5), ("primary", 3)):
        assert theme.contrast(room[ink], room["surfaceContainerHigh"]) >= least, ink


def test_the_banner_keeps_its_picture_when_the_list_is_reordered(tmp_path):
    """Better art found in the background reorders a game's list: the picture that is up stays up.
    A stand-in (the last of the list) gives way, and so does another game's picture."""
    code = r"""
import sys
from pathlib import Path
from PySide6.QtCore import QObject, Property, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QColor, QGuiApplication, QImage
from PySide6.QtQuick import QQuickView
d, qml = Path(sys.argv[1]), sys.argv[2]
for n in "abc":
    img = QImage(64, 36, QImage.Format_RGB32); img.fill(QColor(200, 60, 40)); img.save(str(d / (n + ".png")))
a, b, c = (QUrl.fromLocalFile(str(d / (n + ".png"))).toString() for n in "abc")
class App(QObject):
    stageReady = Signal(str, "QVariantMap")
    light = Property(bool, lambda s: True, constant=True)
    still = Property(bool, lambda s: True, constant=True)
    dpr = Property(float, lambda s: 1.0, constant=True)
    theme = Property("QVariantMap", lambda s: {"primary": "#ff0000", "background": "#000000", "surfaceContainerHigh": "#111111"}, constant=True)
    @Slot(str, result="QVariantMap")
    def stageFacts(self, url): return {"style": "poster"}
    @Slot(str)
    def artFailed(self, url): pass
gui = QGuiApplication([])
app = App(); view = QQuickView(); view.rootContext().setContextProperty("app", app)
view.setSource(QUrl.fromLocalFile(qml + "/LiveStage.qml")); view.resize(640, 360); view.show()
stage = view.rootObject(); stage.setProperty("width", 640); stage.setProperty("height", 360)
steps = [("Hades", [a, c]), ("Hades", [b, a, c]), ("Celeste", [c]), ("Celeste", [b, c]), ("Celeste", [])]
def step(i=0):
    if i: print("shown", Path(stage.property("shown")).stem or "-", stage.property("staged"), flush=True)
    if i == len(steps): return gui.quit()
    stage.setProperty("title", steps[i][0]); stage.setProperty("sources", steps[i][1])
    QTimer.singleShot(500, lambda: step(i + 1))
step(); gui.exec()
"""
    qml = Path(stage.__file__).parent / "qml"
    r = subprocess.run([sys.executable, "-c", code, str(tmp_path), str(qml)], capture_output=True, text=True, timeout=40,
                       env=dict(os.environ, QT_QPA_PLATFORM="offscreen"))
    assert re.findall(r"^shown (\S) (\w+)$", r.stdout, re.M) == [
        ("a", "True"), ("a", "True"), ("c", "True"), ("b", "True"), ("-", "True")], r.stdout + r.stderr[-2000:]


def test_the_picture_going_out_does_not_take_the_new_one_with_it():
    """A page closed and another opened at once: the first one's entrance ends late, and it emptied the
    layer the second had just been given (the page came up with no picture, name or button)."""
    qml = (Path(stage.__file__).parent / "qml" / "LiveStage.qml").read_text()
    assert re.search(r"onArrived: if \(slot\.on\)", qml)


def test_epics_own_art_comes_after_banners_without_a_title(monkeypatch):
    from cornerplay import covers, steamappinfo
    from cornerplay.stores.base import Game
    monkeypatch.setattr(covers, "steam_assets", lambda ids: {"1": {"hero": "https://s/library_hero.jpg", "header": "https://s/header.jpg"}})
    monkeypatch.setattr(steamappinfo, "known", dict)
    monkeypatch.setattr(covers, "hi_res", lambda: False)
    games = [Game(store=s, id=s, title="A", extra={"steam_appid": "1", "store_heroes": ["https://own/wide.jpg"]}) for s in ("epic", "gog")]
    covers.add_backup_art(games)
    epic, gog = (g.extra["heroes"] for g in games)
    assert epic[:2] == ["https://s/library_hero.jpg", "https://own/wide.jpg"] and epic[-1] == "https://s/header.jpg"
    assert gog[0] == "https://own/wide.jpg"


def test_a_slow_picture_does_not_keep_the_words_or_the_game_before():
    qml = Path(stage.__file__).parent / "qml"
    assert "if (!ls.staged) ls.late = true" in (qml / "LiveStage.qml").read_text()
    assert "stage.staged || stage.late" in (qml / "StageWords.qml").read_text()

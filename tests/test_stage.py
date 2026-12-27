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


def _qml(name):
    return (Path(stage.__file__).parent / "qml" / name).read_text()


def test_the_banner_changes_only_under_the_page():
    """It changed as the page began to open, and left a black hole behind the animation."""
    body = re.search(r"function select\(key\) \{.*?\n    \}", _qml("Main.qml"), re.S).group()
    assert "nextStage" in body and "stageKey = key" not in body
    main = _qml("Main.qml")
    assert "if (!page.early) win.bannerNow()" in main and "page.closed.connect(win.bannerNow)" in main


def test_a_closed_page_leaves_nothing_on_its_stage():
    """Its title stayed without its art: a plain dark ground, which covered the banner at once as the next page opened."""
    assert "title: detail.visible ? win.selected.title" in _qml("GamePage.qml")


def test_with_the_banner_scrolled_away_the_page_fades():
    """It shrank towards a banner that was not there, and was gone at once."""
    page = _qml("GamePage.qml")
    assert "landing = win.bannerUp()" in page and "&& !early && landing" in page


def test_only_the_cover_flies_not_the_lines_under_it():
    """It flew as big as the card with its title, and landed doubled over the cover."""
    assert "alias coverItem: frame" in _qml("GameCard.qml")
    assert "card.coverItem || card" in _qml("CoverFlight.qml")


def test_pointing_at_a_cover_moves_the_cover_alone():
    """Its title jumped up with it, out of line with the others, and the whole page took on its colour."""
    card = _qml("GameCard.qml")
    assert "id: rise" in card.split("id: frame", 1)[1] and "tips[1], rise]" in card, "the tilt keeps the rise"
    assert "hoverAccent" not in _qml("Main.qml") + _qml("LibraryArea.qml")


LOGO = """
import sys, tempfile
from PySide6.QtCore import QObject, Property, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QColor, QGuiApplication, QImage
from PySide6.QtQml import QQmlComponent
from PySide6.QtQuick import QQuickView
qml, d = sys.argv[1], tempfile.mkdtemp()
gui = QGuiApplication([])
urls = []
for n in "ab":
    im = QImage(200, 100, QImage.Format_ARGB32); im.fill(QColor("white")); im.save(f"{d}/{n}.png")
    urls.append(QUrl.fromLocalFile(f"{d}/{n}.png").toString())
class App(QObject):
    letteringReady = Signal(str, str, "QVariantMap")
    still = Property(bool, lambda s: True, constant=True)
    titleFamily = Property(str, lambda s: "Nunito", constant=True)
    @Slot(str, str, result="QVariantMap")
    def lettering(self, url, title): return {"box": [0, 0, 1, 1]} if url == urls[0] else {}   # b cannot be read
    @Slot(str, result="QVariantMap")
    def titleFace(self, kind): return {}
    @Slot(str)
    def artFailed(self, url): pass
fake = App(); view = QQuickView(); view.rootContext().setContextProperty("app", fake)
view.setInitialProperties({"study": True, "logos": [urls[0]], "title": "A"})
view.setSource(QUrl.fromLocalFile(qml + "/LogoTitle.qml")); view.show()
banner = view.rootObject()
c = QQmlComponent(view.engine(), QUrl.fromLocalFile(qml + "/LogoTitle.qml"))
page = c.createWithInitialProperties({"study": True, "logos": [urls[1]], "title": "B"}, view.rootContext()); page.setParentItem(view.contentItem())   # b is loaded already
def change(): banner.setProperty("title", "B"); banner.setProperty("logos", [urls[1]])
QTimer.singleShot(1900, change)   # the first one has long settled
def say(): print("shown", banner.property("measured"), flush=True); gui.quit()
QTimer.singleShot(3900, say)
gui.exec()
"""


def test_a_logo_that_cannot_be_read_still_shows_in_the_banner():
    """Its game's page had it loaded already: it was there at once, the wait for its facts never began, and it stayed hidden."""
    qml = Path(stage.__file__).parent / "qml"
    out = subprocess.run([sys.executable, "-c", LOGO, str(qml)], capture_output=True, text=True, timeout=60,
                         env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"))
    assert "shown True" in out.stdout, out.stdout + out.stderr[-2000:]


def test_tv_mode_loads_each_picture_once():
    tv = _qml("TvView.qml")
    assert "if (tv.living) { live = list;" in tv
    assert "sources: tv.living && tv.visible && !stage.none ? stage.live : []" in tv


def test_reduce_motion_stops_everything_that_travels():
    """Sizes and places move only when Reduce motion is off (app.still); fades are fine."""
    travels = re.compile(r"Behavior on (x|y|scale|width|height|rotation|anchors\.\w+|Layout\.\w+) \{ (?!enabled:)")
    # LibraryArea's and TV's progress bars show progress; a card's lift is not set when still
    fine = {"GameCard.qml", "LaunchCard.qml", "TvGameNight.qml"}
    bad = [f"{p.name}: {line.strip()[:80]}" for p in sorted((Path(stage.__file__).parent / "qml").glob("*.qml"))
           if p.name not in fine for line in p.read_text().splitlines() if travels.search(line)]
    assert not bad, bad
    assert "on: !app.still" in _qml("CoverFlight.qml")


def _figure(w, h, x0, x1, y0=0, y1=None):
    """A map with one near thing in it."""
    return [1.0 if x0 <= x < x1 and y0 <= y < (y1 or h) else 0.0 for y in range(h) for x in range(w)]


def test_words_leave_the_middle_when_a_face_is_there():
    """BioShock, Scorn, Castlevania: the title stood on the very thing the picture shows."""
    w, h = 240, 80
    face = _figure(w, h, 80, 160)
    assert stage.place(face, face, w, 3, .5, .5, 1)[2]
    away = _figure(w, h, 190, 235)
    side, _rise, aside, _cost = stage.place(away, away, w, 3, .88, .5, 1)
    assert side == "left" and not aside


def test_words_move_up_or_down_only_for_a_calmer_place():
    w, h = 240, 80
    empty = [0.0] * (w * h)
    assert stage.place(empty, empty, w, 3, .5, .5, 1)[1] == .56
    low = _figure(w, h, 0, w, 44)
    assert stage.place(low, low, w, 3, .5, .5, 1)[1] == .30


def test_a_title_is_not_put_behind_what_would_hide_its_letters():
    w, h = 240, 80
    assert stage.covered(_figure(w, h, 100, 160), w) == pytest.approx(.25)
    just = [.54 if v else 0.0 for v in _figure(w, h, 100, 160)]   # Brotato: only just in front, and its letters are gone all the same
    assert stage.covered(just, w) == pytest.approx(.25)
    assert stage.covered([.44 if v else 0.0 for v in just], w) == 0
    f = {"diagonal": .1, "energy": .1, "light": .05, "sat": .1, "band": .1}
    assert stage.style(dict(f, covered=0)) == "monolith" != stage.style(dict(f, covered=.25))


def test_only_a_pale_picture_gets_its_contrast_back():
    assert stage.washed([.60] * 50 + [.80] * 50)[1] > 3
    assert stage.washed([.02] * 50 + [.25] * 50) == (0, 1)     # dark on purpose
    assert stage.washed([.0] * 10 + [1.0] * 90) == (0, 1)


def test_a_small_picture_blown_up_is_told_from_a_sharp_one(art):
    from PySide6.QtCore import Qt
    sharp = QImage(QUrl(art).toLocalFile())
    assert not stage.blurry(sharp)
    assert stage.blurry(sharp.scaledToWidth(60, Qt.SmoothTransformation).scaledToWidth(1920, Qt.SmoothTransformation))


ONE_LEFT = """
import os, sys, tempfile
from pathlib import Path
from PySide6.QtCore import QObject, Property, QTimer, QUrl, Signal, Slot
from PySide6.QtGui import QColor, QGuiApplication, QImage
from PySide6.QtQuick import QQuickView
qml, d = sys.argv[1], tempfile.mkdtemp()
app = QGuiApplication([])
urls = []
for n, c in enumerate(("red", "blue")):
    im = QImage(320, 160, QImage.Format_RGB32); im.fill(QColor(c)); im.save(f"{d}/{n}.png")
    urls.append(QUrl.fromLocalFile(f"{d}/{n}.png").toString())
class App(QObject):
    stageReady = Signal(str, "QVariantMap")
    light = Property(bool, lambda s: True, constant=True)
    still = Property(bool, lambda s: False, constant=True)
    dpr = Property(float, lambda s: 1.0, constant=True)
    theme = Property("QVariantMap", lambda s: {"background": "#000000", "surfaceContainerHigh": "#222222", "primary": "#ff0000"}, constant=True)
    @Slot(str, result="QVariantMap")
    def stageFacts(self, url): return {"style": "poster", "base": "poster"}
    @Slot(str, result=str)
    def stageInstead(self, url): return ""
    @Slot(str)
    def artFailed(self, url): pass
fake = App()
view = QQuickView(); view.rootContext().setContextProperty("app", fake)
view.setInitialProperties({"sources": [urls[0]], "title": "One", "entrance": False})
view.setSource(QUrl.fromLocalFile(qml + "/LiveStage.qml")); view.resize(640, 360); view.show()
root = view.rootObject()
def show(n, title): root.setProperty("title", title); root.setProperty("sources", [urls[n]])
def loaded(): return sum(1 for c in root.childItems() if c.property("item") is not None)
def said(): print(root.property("front").property("title"), loaded(), flush=True)
# back to a picture that is loaded already, with no entrance: as the banner does under a game's page
at = 500
for step in (lambda: show(1, "Two"), said, lambda: show(0, "One"), said, lambda: show(1, "Two"), said):
    QTimer.singleShot(at, step); at += 500
QTimer.singleShot(at, app.quit)
app.exec()
"""


def test_only_the_game_that_shows_stays_loaded():
    qml = Path(stage.__file__).parent / "qml"
    out = subprocess.run([sys.executable, "-c", ONE_LEFT, str(qml)], capture_output=True, text=True, timeout=60,
                         env=dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software"))
    assert out.stdout.split("\n")[:3] == ["Two 1", "One 1", "Two 1"], out.stdout + out.stderr[-2000:]

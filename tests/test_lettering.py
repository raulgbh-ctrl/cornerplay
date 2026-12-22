"""The Play button follows the game's logo: its typeface, lean and colour (lettering.py)."""
import json

import pytest
from PySide6.QtCore import QUrl
from PySide6.QtGui import QColor, QFont, QFontDatabase, QFontMetrics, QImage, QPainter

from cornerplay import lettering


@pytest.fixture
def logo(tmp_path, monkeypatch, qapp):
    monkeypatch.setattr(lettering, "DIR", tmp_path / "lettering")

    def make(family, text, colour="#ffffff", lean=0.0):
        name = lettering.FACES[family][0]
        if name:
            QFontDatabase.addApplicationFont(str(lettering.FONTS / name))
        else:
            for f in lettering.FONTS.parent.glob("*.ttf"):
                QFontDatabase.addApplicationFont(str(f))
        font = QFont(family)
        font.setPixelSize(90)
        font.setWeight(QFont.Weight(700))
        if family in ("Cinzel", "Grenze Gotisch", "Pixelify Sans", "Outfit"):
            font.setVariableAxis(QFont.Tag("wght"), 700)
        fm = QFontMetrics(font)
        img = QImage(fm.horizontalAdvance(text) + 120, fm.height() + 40, QImage.Format_RGBA8888)
        img.fill(0)
        p = QPainter(img)
        p.translate(60, 0)
        p.shear(-lean, 0)
        p.setFont(font)
        p.setPen(QColor(colour))
        p.drawText(20, 20 + fm.ascent(), text)
        p.end()
        path = tmp_path / f"{family}{lean}.png"
        assert img.save(str(path))
        return QUrl.fromLocalFile(str(path)).toString()
    return make


@pytest.fixture(scope="session")
def qapp():
    from PySide6.QtWidgets import QApplication
    return QApplication.instance() or QApplication([])


@pytest.mark.parametrize("family, shapes", [("Cinzel", {"engraved"}), ("Anton", {"slab"}), ("Pixelify Sans", {"pixel", "cut"}),
                                            ("Grenze Gotisch", {"blade"}), ("Outfit", {"pill", "candy"})])
def test_a_logo_finds_its_kind_of_typeface(logo, family, shapes):
    got = lettering.compute(logo(family, "DARK HOLLOW"), "Dark Hollow")
    assert got["shape"] in shapes, got


def test_the_logos_own_colour(logo):
    c = QColor(lettering.compute(logo("Anton", "RED STORM", "#e01818"), "Red Storm")["colour"])
    assert c.red() > 180 and c.green() < 90
    assert lettering.compute(logo("Cinzel", "NIGHT", "#181818"), "Night")["colour"] == "", "too dark for a button"


def test_a_leaning_logo_leans(logo):
    assert lettering.compute(logo("Anton", "HILL RUN"), "Hill Run")["lean"] == 0
    assert 8 <= lettering.compute(logo("Anton", "HILL RUN", lean=.25), "Hill Run")["lean"] <= 20


def test_a_logo_is_read_once_and_a_missing_one_is_nothing(logo, monkeypatch, tmp_path):
    url = logo("Anton", "ONCE")
    first = lettering.compute(url, "Once")
    monkeypatch.setattr(lettering, "study", lambda *_: pytest.fail("read again"))
    assert lettering.compute(url, "Once") == first
    assert lettering.compute(QUrl.fromLocalFile(str(tmp_path / "none.png")).toString(), "None") is None


def test_every_face_is_here_with_its_licence():
    table = lettering._table()
    json.dumps(table)
    for family, (file, _shape, small, _far) in lettering.FACES.items():
        assert set(map(str.lower, table[family][next(iter(table[family]))])) == set("abcdefghijklmnopqrstuvwxyz"), family
        assert small in lettering.FACES
        if file:
            assert (lettering.FONTS / file).is_file() and (lettering.FONTS / f"OFL-{file[:-4]}.txt").is_file()

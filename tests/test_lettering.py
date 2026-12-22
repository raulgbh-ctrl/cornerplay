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


def test_dark_logos_are_lit_and_readable_ones_left_alone():
    """Half-Life 2 (black), Civilization VI (dark grey, orange VI) could not be seen on the dark stage."""
    assert lettering.shown([0] * 100) == (True, 1.0)
    assert lettering.shown([40] * 85 + [90] * 15) == (True, 1.0)
    assert lettering.shown([255] * 100) == (False, 1.0)
    assert lettering.shown([10] * 92 + [240] * 8) == (False, 1.0)      # white letters on a dark glow (Hellpoint)
    assert lettering.shown([10] * 92 + [240] * 8, lone=.6) == (True, 1.0)   # black words beside a white 2 (Counter-Strike 2)
    lift, gain = lettering.shown([90] * 100)                           # dim all over: brighter
    assert not lift and 1.5 < gain < 1.8
    assert lettering.shown([]) == (False, 1.0)


def test_a_small_logo_in_a_wide_empty_picture_is_measured():
    """GOG's logos fill a third of their picture: shown whole, A Plague Tale could not be read."""
    w, h = 100, 50
    alpha = bytearray(w * h)
    for y in range(20, 30):
        alpha[y * w + 40:y * w + 60] = b"\xff" * 20
    left, top, right, bottom = lettering.edges(alpha, w)
    assert .38 <= left <= .40 and .60 <= right <= .62 and .36 <= top <= .40 and .60 <= bottom <= .64
    assert lettering.edges(bytes(w * h), w) == [0, 0, 1, 1]
    assert lettering.edges(b"\xff" * (w * h), w) == [0, 0, 1, 1]


def test_black_words_beside_a_white_figure_are_told_from_a_black_edge():
    w, h = 120, 60
    lum, alpha = [0.0] * (w * h), bytearray(w * h)
    def box(x0, y0, x1, y1, v):
        for y in range(y0, y1):
            for x in range(x0, x1):
                lum[y * w + x], alpha[y * w + x] = v, 255
    box(5, 25, 80, 35, 20.0)
    box(95, 20, 115, 40, 255.0)
    assert lettering.alone(lum, alpha, w) > .5
    lum, alpha = [0.0] * (w * h), bytearray(w * h)
    box(5, 15, 115, 45, 0.0)
    box(8, 18, 112, 42, 230.0)
    assert lettering.alone(lum, alpha, w) == 0


def test_every_stage_has_a_typeface_for_a_game_without_a_logo():
    from cornerplay import themes
    for kind in themes.STYLES:
        assert kind in lettering.KINDS, kind
        facts = lettering.of_kind(kind)
        assert facts["family"] in lettering.FACES and facts["shape"]
    assert lettering.of_kind("unheard of") == lettering.of_kind("poster")

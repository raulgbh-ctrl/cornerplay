"""Make the typefaces the Play button borrows (cornerplay/fonts/logo) and the table lettering.py compares logos
with. Needs fonttools and the families' files from Google Fonts (SIL Open Font Licence):

    python3 tools/lettering_fonts.py FOLDER      # FOLDER/cinzel__Cinzel[wght].ttf, FOLDER/cinzel__OFL.txt ...
"""
import glob
import gzip
import json
import os
import shutil
import string
import sys
from pathlib import Path

os.environ["QT_QPA_PLATFORM"] = "offscreen"
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from fontTools import subset  # noqa: E402
from PySide6.QtGui import QColor, QFont, QFontDatabase, QFontMetrics, QGuiApplication, QImage, QPainter  # noqa: E402

from cornerplay import lettering  # noqa: E402

SOURCES = {"Cinzel": "cinzel", "Grenze Gotisch": "grenzegotisch", "Sancreek": "sancreek", "Alfa Slab One": "alfaslabone",
           "Oxanium": "oxanium", "Michroma": "michroma", "Black Ops One": "blackopsone", "Anton": "anton", "Bangers": "bangers",
           "Caveat Brush": "caveatbrush", "Pixelify Sans": "pixelifysans", "Bungee": "bungee", "Baloo 2": "baloo2"}
WEIGHTS = {"Cinzel": (400, 600, 800), "Lora": (400, 600), "Grenze Gotisch": (400, 700), "Oxanium": (400, 600, 800),
           "Barlow Condensed": (600, 700), "Pixelify Sans": (400, 700), "Baloo 2": (600, 800), "Outfit": (300, 500, 800)}
KEEP = "".join(map(chr, range(32, 127))) + "".join(map(chr, range(160, 384))) + "ȘșȚț–—‘’“”…·"


def glyph(font, ch):
    fm = QFontMetrics(font)
    img = QImage(fm.horizontalAdvance(ch) + 80, fm.height() + 60, QImage.Format_RGBA8888)
    img.fill(0)
    p = QPainter(img)
    p.setFont(font)
    p.setPen(QColor("white"))
    p.drawText(40, 30 + fm.ascent(), ch)
    p.end()
    raw, w = bytes(img.constBits()), img.width()
    found, high = lettering._letters([a > 128 for a in raw[3::4]], w)
    return found, high


def main(src):
    out = lettering.FONTS
    app = QGuiApplication([])  # noqa: F841 - fonts need it
    for family, name in SOURCES.items():
        file = lettering.FACES[family][0]
        ttf = next(f for f in glob.glob(glob.escape(src) + f"/{name}__*.ttf"))
        licence = Path(src, f"{name}__OFL.txt")
        if "with Reserved Font Name" in licence.read_text():
            shutil.copy(ttf, out / file)   # a reserved name: only the untouched font may carry it
        else:
            font = subset.load_font(ttf, subset.Options())
            opts = subset.Options(layout_features=["kern", "liga", "mark", "ccmp", "locl"], notdef_outline=True, name_IDs=["*"])
            s = subset.Subsetter(opts)
            s.populate(text=KEEP)
            s.subset(font)
            font.save(out / file)
        shutil.copy(licence, out / f"OFL-{Path(file).stem}.txt")
    for f in (*out.glob("*.ttf"), *out.parent.glob("*.ttf")):
        QFontDatabase.addApplicationFont(str(f))
    table = {}
    for family in lettering.FACES:
        for weight in WEIGHTS.get(family, (400,)):
            font = QFont(family)
            assert QFontDatabase.hasFamily(family), family
            font.setPixelSize(64)
            font.setWeight(QFont.Weight(weight))
            if family in WEIGHTS and family != "Barlow Condensed":
                font.setVariableAxis(QFont.Tag("wght"), weight)
            _, caps = glyph(font, "H")
            _, small = glyph(font, "x")
            rows = {}
            for ch in string.ascii_letters:
                found, _ = glyph(font, ch)
                high = caps if ch.isupper() or ch in "bdfhklt" else small
                got = lettering._sum(lettering.measure(m, w, high) for m, w in found)
                n = got[-1]
                rows[ch] = [round(v / (n if i >= len(got) - 3 else 1), 3) for i, v in enumerate(got)]
            table.setdefault(family, {})[str(weight)] = rows
    with open(out / "lettering.json.gz", "wb") as f, gzip.GzipFile(filename="", fileobj=f, mode="wb", mtime=0) as z:
        z.write(json.dumps(table, separators=(",", ":")).encode())


if __name__ == "__main__":
    main(sys.argv[1])

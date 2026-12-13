"""Every per-game option the window can set is one GameOptions keeps: GameOptions.set drops names
it does not know, so a name missing from GameOptions.KEYS looks set in Options and is gone the
moment the page is read again (that happened to HDR while playing, Wine Wayland, NTSYNC and more)."""
import re
from pathlib import Path

from cornerplay.config import GameOptions

PKG = Path(__file__).resolve().parent.parent / "cornerplay"

# app.setGameOption(key, "name", ...) anywhere in QML or Python
DIRECT = re.compile(r'setGameOption\([^,()]+,\s*"([a-z_0-9]+)"')
# TV mode's option sheet: choice(group, label, icon, "name", ...), flag(...), set("name")
SHEET = re.compile(r'\b(?:choice|flag)\(\s*[^,]+,\s*qsTr\("[^"]*"\),\s*"[^"]*",\s*"([a-z_0-9]+)"')
SET = re.compile(r'\bset\("([a-z_0-9]+)"\)')


def _names():
    names = set()
    for path in [*PKG.rglob("*.qml"), *(PKG / "appparts").rglob("*.py")]:
        text = path.read_text(encoding="utf-8")
        names.update(DIRECT.findall(text))
        if path.name == "TvView.qml":
            names.update(SHEET.findall(text))
            names.update(SET.findall(text))
    return names


def test_the_scan_finds_options():
    names = _names()
    assert {"fps_cap", "proton", "hdr_desktop", "wayland"} <= names, sorted(names)


def test_every_option_the_window_sets_is_kept():
    missing = sorted(_names() - set(GameOptions.KEYS))
    assert not missing, f"set from the window but dropped by GameOptions.set: {missing}"

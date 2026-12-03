"""Theme packs (Settings > Appearance > Theme pack): a pick, its Undo, light and dark that follow the
desktop, and Slate's accent from the wallpaper."""
import json

from cornerplay import app as A
from cornerplay import theme
from cornerplay.config import settings


class _Stub:
    """Just enough of the app object for applyPack, undoPack and setSetting."""
    TITLE_FONTS = A.AioLaunch.TITLE_FONTS
    _auto_pair = staticmethod(A.AioLaunch._auto_pair)
    _pack_colours = staticmethod(A.AioLaunch._pack_colours)

    def __init__(self):
        self.reloads = 0

    class settingsChanged:
        @staticmethod
        def emit():
            pass

    def setSetting(self, key, value):
        A.AioLaunch.setSetting(self, key, value)

    def _load_theme(self):
        self.reloads += 1

    def __getattr__(self, name):
        return lambda *a, **k: None


def _keys():
    keys = {"theme_pack", "theme_dark", "theme_light"}
    for pack in theme.PACKS.values():
        keys |= set(pack)
    return keys


def _snapshot():
    return {k: settings.get(k) for k in _keys()}


def _reset():
    settings.set("pack_undo", {})
    settings.set("theme_auto", "")
    settings.set("theme_mode", "Cornerplay")
    settings.set("theme_dark", "Cornerplay")
    settings.set("theme_light", "Paper")


def test_undo_goes_all_the_way_back_and_reloads_the_colours():
    _reset()
    settings.set("card_size", 150)
    before = _snapshot()
    app = _Stub()
    A.AioLaunch.applyPack(app, "Slate")
    A.AioLaunch.applyPack(app, "Cozy")  # a second pick keeps the first snapshot
    assert settings.get("theme_pack") == "Cozy"
    app.reloads = 0
    A.AioLaunch.undoPack(app)
    assert _snapshot() == before
    assert settings.get("pack_undo") == {}
    assert app.reloads > 0, "undo must reload the theme, not wait for a restart"


def test_pack_shows_through_light_and_dark_that_follow_the_desktop():
    _reset()
    settings.set("theme_auto", "system")
    A.AioLaunch.applyPack(_Stub(), "Slate")
    assert theme.auto_mode(True) == "Slate"
    assert theme.auto_mode(False) == "Slate Light"
    A.AioLaunch.undoPack(_Stub())
    assert settings.get("theme_dark") == "Cornerplay" and settings.get("theme_light") == "Paper"


def test_slate_takes_the_wallpaper_accent_and_falls_back(tmp_path, monkeypatch):
    palette = tmp_path / "colors.json"
    monkeypatch.setattr(theme, "RYOKU_PALETTE", palette)
    monkeypatch.setattr(theme, "from_wallpaper", lambda: None)
    _reset()
    settings.set("theme_mode", "Slate")
    palette.write_text(json.dumps({"primary": "#ffb3b1"}))
    t = theme.current()
    assert t["background"] == theme.PRESETS["Slate"][0]
    assert t["primary"] == "#ffb3b1"
    assert theme.contrast(t["primary"], t["background"]) >= 4.5
    palette.unlink()
    assert theme.current()["primary"] == theme.build(*theme.PRESETS["Slate"])["primary"]
    assert theme.follows_wallpaper()


def test_pack_tiles_get_their_colours_as_a_list():
    """QML reads a Python tuple as undefined: the tiles were plain white."""
    packs = A.AioLaunch.themePacks.fget(_Stub())
    assert packs and all(isinstance(p["colours"], list) and len(p["colours"]) == 2 for p in packs)


def test_a_skin_pick_shows_through_light_and_dark_too():
    _reset()
    settings.set("theme_auto", "sunset")
    A.AioLaunch.pickTheme(_Stub(), "Slate")
    assert settings.get("theme_mode") == "Slate"
    assert theme.auto_mode(True) == "Slate" and theme.auto_mode(False) == "Slate Light"

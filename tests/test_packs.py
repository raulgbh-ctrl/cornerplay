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
    _look_keys = staticmethod(A.AioLaunch._look_keys)  # already bound to the class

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
    palette.write_text(json.dumps({"primary": "#ffb3b1", "tertiary": "#e4c18d"}))
    assert theme.current()["primary"] == "#e4c18d", "the palette's tertiary colour, not the pastel primary"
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


def test_a_saved_look_loads_back_and_undo_returns(tmp_path):
    """Save look / Load look: the look in one file, nothing tied to this PC, and Undo after a load."""
    _reset()
    settings.set("card_radius", 8)
    settings.set("sidebar_order", ["gog", "steam"])
    settings.set("bg_mode", "picture")
    toasts = []
    app = _Stub()
    app.toast = type("T", (), {"emit": staticmethod(toasts.append)})
    f = tmp_path / "look.json"
    A.AioLaunch.exportLook(app, str(f))
    saved = json.loads(f.read_text())["settings"]
    assert saved["card_radius"] == 8 and saved["sidebar_order"] == ["gog", "steam"]
    assert saved["bg_mode"] == "" and "bg_picture" not in saved and "ui_scale" not in saved
    settings.set("card_radius", 18)
    settings.set("sidebar_order", [])
    A.AioLaunch.importLook(app, f.as_uri())
    assert settings.get("card_radius") == 8 and settings.get("sidebar_order") == ["gog", "steam"]
    A.AioLaunch.undoPack(app)
    assert settings.get("card_radius") == 18 and settings.get("sidebar_order") == []


def test_a_file_that_is_not_a_look_changes_nothing(tmp_path):
    _reset()
    settings.set("card_radius", 12)
    toasts = []
    app = _Stub()
    app.toast = type("T", (), {"emit": staticmethod(toasts.append)})
    bad = tmp_path / "bad.json"
    bad.write_text(json.dumps({"card_radius": 2}))
    A.AioLaunch.importLook(app, str(bad))
    assert settings.get("card_radius") == 12 and toasts and "Could not load" in toasts[0]
    bad.write_text(json.dumps({"cornerplay_look": 1, "settings": {"card_radius": "huge", "api_key": "x"}}))
    A.AioLaunch.importLook(app, str(bad))
    assert settings.get("card_radius") == 12 and settings.get("api_key") is None


def test_a_look_file_holds_only_the_look():
    keys = set(A.AioLaunch._look_keys())
    assert {"slate_game_accent", "desk_skin", "tv_skin", "sidebar_order", "theme_mode"} <= keys
    assert not keys & {"bg_picture", "ui_scale", "pack_undo"}, "nothing tied to this PC, nor Undo's own record"
    assert all(k.startswith(("look_", "theme_", "card_")) or k in A.AioLaunch.LOOK_KEYS for k in keys)

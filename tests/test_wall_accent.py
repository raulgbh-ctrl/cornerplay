"""An accent that comes from the desktop wallpaper."""
import json

from cornerplay import theme
from cornerplay.config import settings


def test_slate_takes_the_wallpaper_accent_and_falls_back(tmp_path, monkeypatch):
    palette = tmp_path / "colors.json"
    monkeypatch.setattr(theme, "RYOKU_PALETTE", palette)
    monkeypatch.setattr(theme, "from_wallpaper", lambda: None)
    monkeypatch.setitem(settings.data, "theme_mode", "Slate")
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

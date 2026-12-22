"""Every preset keeps its text readable (WCAG 4.5:1) on the surfaces it sits on."""
import pytest

from cornerplay import theme


@pytest.mark.parametrize("name", sorted(theme.PRESETS))
def test_preset_text_reads(name):
    t = theme.preset(name)
    assert theme.contrast(t["outline"], t["surfaceContainerHigh"]) >= 4.5
    assert theme.contrast(t["onSurfaceVariant"], t["surfaceContainer"]) >= 4.5
    assert theme.contrast(t["primary"], t["background"]) >= 4.5
    assert theme.contrast(t["onPrimary"], t["primary"]) >= 4.5


def test_contrast_known_values():
    assert round(theme.contrast("#000000", "#ffffff"), 1) == 21.0
    assert theme.contrast("#777777", "#777777") == 1.0


def test_settings_in_use_exist():
    """Every setting the interface reads or saves is a real one (a retired one would read as undefined)."""
    import re
    from pathlib import Path

    from cornerplay.config import DEFAULTS
    qml = Path(theme.__file__).parent / "qml"
    for f in qml.glob("*.qml"):
        text = f.read_text()
        for key in re.findall(r'settingsMap\.(\w+)|settingKey: "(\w+)"|setSetting\("(\w+)"', text):
            key = next(k for k in key if k)
            assert key in DEFAULTS, (f.name, key)


def test_the_accent_that_showed_in_the_dark_stays(tmp_path, monkeypatch):
    from cornerplay import config
    monkeypatch.setattr(config, "CONFIG_DIR", tmp_path)
    (tmp_path / "settings.json").write_text('{"theme_auto": "system", "theme_dark": "Crimson", "theme_mode": "Slate"}')
    assert config.Settings().get("theme_mode") == "Crimson"


def test_preview_picks_360p_stream():
    from cornerplay.details import pick_variant
    master = """#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=2600000,RESOLUTION=1280x720,AUDIO="audio"
hls_264_0_video.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1400000,RESOLUTION=854x480,AUDIO="audio"
hls_264_1_video.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=640x360,AUDIO="audio"
hls_264_2_video.m3u8
"""
    base = "https://cdn.example/t/1/hls_264_master.m3u8"
    assert pick_variant(master, base) == "https://cdn.example/t/1/hls_264_2_video.m3u8"
    assert pick_variant(master, base, 480) == "https://cdn.example/t/1/hls_264_1_video.m3u8"
    assert pick_variant("#EXTM3U\n", base) == ""

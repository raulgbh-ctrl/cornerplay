"""Animated covers and banners from SteamGridDB (TV mode, and the library's covers when pointed at)."""
from cornerplay import covers


class _R:
    def __init__(self, code, data):
        self.status_code, self._data = code, data

    def json(self):
        return self._data


def _fake(monkeypatch, grid_code=200):
    asked = []

    def get(url, headers=None, timeout=None, params=None):
        asked.append((url, params or {}))
        if "/games/steam/" in url:
            return _R(200, {"data": {"id": 7}})
        if "/grids/" in url:
            return _R(grid_code, {"data": [{"url": "https://cdn/x.webp"}]} if grid_code == 200 else {"errors": ["Invalid mime type"]})
        return _R(200, {"data": [{"url": "https://cdn/h.webp"}]})
    monkeypatch.setattr(covers.requests, "get", get)
    return asked


def test_asks_only_for_what_steamgriddb_serves_and_qt_plays(tmp_path, monkeypatch):
    monkeypatch.setattr(covers, "ANIMATED_FILE", tmp_path / "a.json")
    asked = _fake(monkeypatch)
    out = covers.animated("steam:1", "Game", "1", "k")
    assert out == {"grid": "https://cdn/x.webp", "hero": "https://cdn/h.webp"}
    for url, params in asked:
        if "types" in params:
            assert params["mimes"] == "image/webp", "SteamGridDB refuses image/gif (400): nothing was ever found"
    assert covers.animated_cached("steam:1")["grid"] == "https://cdn/x.webp"


def test_a_refused_lookup_is_not_remembered_as_none(tmp_path, monkeypatch):
    monkeypatch.setattr(covers, "ANIMATED_FILE", tmp_path / "a.json")
    _fake(monkeypatch, grid_code=400)
    assert covers.animated("steam:2", "Game", "2", "k") is None
    assert covers.animated_cached("steam:2") is None


def test_entries_from_before_the_fix_are_looked_up_again(tmp_path, monkeypatch):
    import json
    import time
    f = tmp_path / "a.json"
    f.write_text(json.dumps({"steam:3": {"grid": "", "hero": "", "t": time.time()}}))
    monkeypatch.setattr(covers, "ANIMATED_FILE", f)
    assert covers.animated_cached("steam:3") is None


def _anim_webp(path, frames=30, ms=20):
    """A small animated WebP, each frame a different grey."""
    PIL = __import__("pytest").importorskip("PIL.Image")
    imgs = [PIL.new("RGB", (60, 90), (i * 8, i * 8, i * 8)) for i in range(frames)]
    imgs[0].save(path, save_all=True, append_images=imgs[1:], duration=ms, loop=0)


def test_animated_art_becomes_a_sheet_of_small_frames(tmp_path):
    """A screen of 15-50 MB animated WebPs, decoded as they played, froze the window: each one is
    made once into one picture of small frames, one every 1/SHEET_FPS s."""
    from PySide6.QtGui import QGuiApplication, QImage
    QGuiApplication.instance() or QGuiApplication([])
    src = tmp_path / "a.webp"
    _anim_webp(src, frames=30, ms=20)  # 0.6 s of animation
    meta = covers.build_sheet(src, tmp_path / "s.jpg")
    assert 6 <= meta["n"] <= 8, meta  # 0.6 s at 12 frames a second, not all 30
    img = QImage(str(tmp_path / "s.jpg"))
    assert (img.width(), img.height()) == (covers.SHEET_W * covers.SHEET_COLS, covers.SHEET_H)


def test_a_sheet_is_made_once_and_kept(tmp_path, monkeypatch):
    from PySide6.QtGui import QGuiApplication
    QGuiApplication.instance() or QGuiApplication([])
    monkeypatch.setattr(covers, "ANIMATED_DIR", tmp_path / "animated")
    src = tmp_path / "a.webp"
    _anim_webp(src)
    got = []

    class _Stream:
        status_code = 200

        def iter_content(self, n):
            got.append(1)
            yield src.read_bytes()
    monkeypatch.setattr(covers.requests, "get", lambda url, **k: _Stream())
    first = covers.animated_sheet("https://cdn/x.webp")
    assert first and first["src"].startswith("file://") and first["n"] > 1
    assert covers.animated_sheet("https://cdn/x.webp") == first and len(got) == 1, "downloaded once"
    assert not list((tmp_path / "animated").glob("*.part")), "the download is not left behind"


def test_art_that_is_not_animated_is_not_tried_again(tmp_path, monkeypatch):
    monkeypatch.setattr(covers, "ANIMATED_DIR", tmp_path / "animated")
    monkeypatch.setattr(covers, "SHEET_FAILED", set())

    class _Stream:
        status_code = 200

        def iter_content(self, n):
            yield b"not a picture"
    monkeypatch.setattr(covers.requests, "get", lambda url, **k: _Stream())
    assert covers.animated_sheet("https://cdn/bad.webp") is None
    assert "https://cdn/bad.webp" in covers.SHEET_FAILED

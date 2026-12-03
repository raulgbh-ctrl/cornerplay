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

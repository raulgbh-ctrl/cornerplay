"""Quitting does not wait on long rounds of lookups: what is left is skipped, and nothing is cached
for it (it is looked up again next time)."""
from cornerplay import covers, protondb
from cornerplay.net import QUITTING


def test_lookups_stop_when_quitting(tmp_path, monkeypatch):
    monkeypatch.setattr(covers, "CACHE_FILE", tmp_path / "lookups.json")
    asked = []
    QUITTING.set()
    try:
        got = covers._cached_lookups("appid", ["Hades", "Celeste"], lambda t: asked.append(t) or "1")
        assert asked == [] and got == {"Hades": None, "Celeste": None}
        assert not (tmp_path / "lookups.json").exists()  # nothing cached: asked again next time
        monkeypatch.setattr(protondb.requests, "get", lambda *a, **k: asked.append("protondb"))
        assert protondb._fetch("1145360") == ("1145360", None) and asked == []
    finally:
        QUITTING.clear()
    assert covers._cached_lookups("appid", ["Hades"], lambda t: "1") == {"Hades": "1"}

"""A game's look reaches every picture of it (appparts/gameinfo.py)."""
from types import SimpleNamespace

import pytest

from cornerplay import details, identity
from cornerplay.appparts import gameinfo


@pytest.fixture
def app(tmp_path, monkeypatch):
    monkeypatch.setattr(identity, "KEPT", tmp_path / "identities.json")
    monkeypatch.setattr(identity, "_kept", None)
    monkeypatch.setattr(gameinfo, "_heroes", lambda g: ["wide.jpg"])
    monkeypatch.setattr(details, "cached", lambda key: {"screenshots": [{"full": "shot.jpg"}]})
    game = SimpleNamespace(key="steam:1", title="Someone", extra={})
    cls = next(c for c in vars(gameinfo).values() if isinstance(c, type) and "stageInstead" in vars(c))
    it = SimpleNamespace(model=SimpleNamespace(groups=[game], rep=lambda g: g, find=lambda k: game), told=[], _about={"wide.jpg": ("Someone", "sea")}, _stage_known={"shot.jpg": {"style": "poster"}})
    it.stageReady = SimpleNamespace(emit=lambda url, f: it.told.append((url, f)))
    it._kind_of = lambda url: ("sea", False, False)
    for name in ("stageInstead", "_dressed", "_titles", "lookChanged"):
        setattr(it, name, getattr(cls, name).__get__(it))
    return it


def test_a_screenshot_that_stands_in_wears_the_games_look(app):
    assert app.stageInstead("wide.jpg") == "shot.jpg"
    own = app._dressed("wide.jpg", {"style": "poster"})
    assert own["emblem"] and app._dressed("shot.jpg", {"style": "poster"})["emblemName"] == own["emblemName"]


def test_another_look_reaches_the_screenshot_too(app):
    app.stageInstead("wide.jpg")
    app.lookChanged("steam:1")
    assert [url for url, _f in app.told] == ["shot.jpg"]

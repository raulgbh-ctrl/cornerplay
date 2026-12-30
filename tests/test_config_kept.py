"""What cannot be fetched again (settings, notes, playtime) survives a file damaged by a power cut."""
import json
import os
import time

import pytest

from cornerplay import config


@pytest.fixture
def folder(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "CONFIG_DIR", tmp_path)
    monkeypatch.setattr(config, "DATA_DIR", tmp_path / "data")
    return tmp_path


def _old(path):
    os.utime(path, (time.time() - 600,) * 2)


@pytest.mark.parametrize("damage", ["", '{"a": ', "\0" * 40, "null"])
def test_a_damaged_file_gives_the_copy_before_it(folder, damage):
    p = folder / "settings.json"
    config.write_json(p, {"key": "old"})
    _old(p)
    config.write_json(p, {"key": "new"})
    config.write_json(p, {"key": "newer"})   # a moment later: the copy known to be on the disk stays
    assert config.read_json(p) == {"key": "newer"}
    p.write_text(damage)
    assert config.Settings().get("key") == "old"
    config.write_json(p, {"key": "next"})    # a damaged file never becomes the copy
    assert json.loads((folder / "settings.json.bak").read_text()) == {"key": "old"}


def test_only_what_cannot_be_fetched_again_is_kept(folder, tmp_path_factory):
    for p in (folder / "gog_auth.json", folder / "library.json", tmp_path_factory.mktemp("synced") / "personal.json"):
        config.write_json(p, {"a": 1})
        _old(p)
        config.write_json(p, {"a": 2})
        assert [f.name for f in p.parent.iterdir() if f.name.endswith(".bak")] == []
    p = folder / "settings.json"
    config.write_json(p, {"a": 1})
    p.unlink()
    assert config.read_json(p, {}) == {}     # taken away on purpose: it stays away


@pytest.mark.parametrize("text", ["null", "5", "[]"])
def test_settings_of_the_wrong_kind_do_not_stop_the_start(folder, text):
    (folder / "settings.json").write_text(text)
    (folder / "games.json").write_text(text)
    assert config.Settings().get("battlenet_warm") is False and config.GameOptions().get("x") == {}

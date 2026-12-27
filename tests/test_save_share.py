import os
import time

import pytest

from cornerplay import personal, savebackup
from cornerplay.runner import StoreError
from cornerplay.stores.base import Game


def test_share_between_two_pcs(tmp_path, monkeypatch):
    sync = tmp_path / "sync"
    game = Game(store="humble", id="celeste", title="Celeste")
    home_a, home_b = tmp_path / "a", tmp_path / "b"
    save_rel = ".local/share/Celeste/Saves/0.celeste"

    def be(pc, home):
        monkeypatch.setattr(savebackup, "HOME", home)
        monkeypatch.setattr(savebackup, "BACKUPS", tmp_path / f"backups-{pc}")
        monkeypatch.setattr(savebackup, "prefix_for", lambda g, appid=None: "")
        monkeypatch.setattr(savebackup, "paths_for", lambda g, appid=None: [str(home / ".local/share/Celeste/Saves")])
        monkeypatch.setattr(personal, "machine", lambda: pc)
        monkeypatch.setattr(personal, "sync_root", lambda: sync)

    # PC A plays and shares its save
    be("pc-a", home_a)
    f = home_a / save_rel
    f.parent.mkdir(parents=True)
    f.write_text("chapter 7")
    assert savebackup.share(game)
    assert (sync / "saves" / "humble_celeste" / "pc-a.zip").is_file()

    # PC B has an older save of its own: A's is newer, and taking it puts it in B's home
    be("pc-b", home_b)
    g = home_b / save_rel
    g.parent.mkdir(parents=True)
    g.write_text("chapter 2")
    old = time.time() - 3600
    os.utime(g, (old, old))
    newer = savebackup.newer_elsewhere(game)
    assert newer and newer["machine"] == "pc-a"
    assert savebackup.take(game, newer["path"]) == 1
    assert g.read_text() == "chapter 7"
    assert savebackup.newer_elsewhere(game) is None     # in step now
    assert any("before restoring" in b["reason"] for b in savebackup.backups(game))  # B's old save kept


def test_a_save_in_the_games_own_folder_follows_the_game(tmp_path, monkeypatch):
    """Each PC (and a moved game) has that folder somewhere else."""
    monkeypatch.setattr(savebackup, "HOME", tmp_path / "home")
    monkeypatch.setattr(savebackup, "BACKUPS", tmp_path / "backups")
    monkeypatch.setattr(savebackup, "prefix_for", lambda g, appid=None: str(tmp_path / "pfx"))
    monkeypatch.setattr(savebackup, "paths_for", lambda g, appid=None: [g.install_path + "/saves"] if g.install_path else [])
    there, here = tmp_path / "home/Games/Demo", tmp_path / "disk/Demo"
    for folder, text in ((there, "level 9"), (here, "level 1")):
        (folder / "saves").mkdir(parents=True)
        (folder / "saves/slot1.sav").write_text(text)
    game = lambda path: Game(store="gog", id="9", title="Demo", install_path=str(path) if path else "")
    out = tmp_path / "pc-a.zip"
    name = savebackup.backup(game(there))
    (savebackup._folder(game(there)) / name).rename(out)
    (there / "saves/slot1.sav").unlink()

    with pytest.raises(StoreError):  # not installed here: said, and nothing written in the other PC's folder
        savebackup.take(game(None), out)
    assert not (there / "saves/slot1.sav").exists() and not list(savebackup._folder(game(None)).glob("*-from-*"))
    assert savebackup.take(game(here), out) == 1
    assert (here / "saves/slot1.sav").read_text() == "level 9"
    assert not (there / "saves/slot1.sav").exists()

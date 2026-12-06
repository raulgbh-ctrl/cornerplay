"""Storage > Leftover game folders: what an uninstall left behind, and deleting it keeps the saves."""
import os
import zipfile

from cornerplay import storage


def _touch(path, data=b"x" * 100):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def test_only_folders_no_installed_game_uses(tmp_path):
    root = tmp_path / "Games"
    _touch(str(root / "epic/SaintsRow/sr5/_cloudfolder/saves/slot1.dat"))
    _touch(str(root / "epic/SaintsRow/sr5/display.ini"))
    _touch(str(root / "epic/Hades/Hades.exe"))                     # installed
    _touch(str(root / "gog/Witcher/bin/x64/witcher3.exe"))          # installed, one level deeper
    _touch(str(root / "prefixes/epic_x/system.reg"))                # prefixes: listed elsewhere
    os.makedirs(root / "epic/.tmp")                                  # hidden: never
    rows = storage.leftover_game_dirs(root, [str(root / "epic/Hades"), str(root / "gog/Witcher/bin")])
    assert [r["name"] for r in rows] == ["epic/SaintsRow"]
    assert rows[0]["saves"] == 1 and rows[0]["bytes"] > 0


def test_deleting_keeps_the_saves_in_a_zip(tmp_path):
    folder = tmp_path / "Games/epic/SaintsRow"
    _touch(str(folder / "sr5/_cloudfolder/saves/slot1.dat"), b"progress")
    _touch(str(folder / "profile.sav"), b"me")
    _touch(str(folder / "sr5/temp/cache.bin"))
    kept, freed = storage.keep_saves_and_delete(str(folder), tmp_path / "backups")
    assert not folder.exists() and freed > 0
    with zipfile.ZipFile(kept) as z:
        assert sorted(z.namelist()) == ["profile.sav", "sr5/_cloudfolder/saves/slot1.dat"]
        assert z.read("sr5/_cloudfolder/saves/slot1.dat") == b"progress"


def test_no_saves_no_zip(tmp_path):
    folder = tmp_path / "Games/gog/Old"
    _touch(str(folder / "log.txt"))
    kept, _ = storage.keep_saves_and_delete(str(folder), tmp_path / "backups")
    assert kept == "" and not folder.exists() and not (tmp_path / "backups").exists()

"""Steam downloads: the manifest's byte counts sit still while Steam downloads, so the live
progress comes from the files it writes in steamapps/downloading/<appid>."""
import os

import pytest

from cornerplay import steamshortcut
from cornerplay.stores import steam as S


@pytest.fixture(autouse=True)
def _steam_open(monkeypatch):
    monkeypatch.setattr(steamshortcut, "steam_running", lambda: True)  # the client is up


def _manifest(lib, appid, downloaded, to_download, staged, to_stage):
    apps = lib / "steamapps"
    apps.mkdir(parents=True, exist_ok=True)
    (apps / f"appmanifest_{appid}.acf").write_text(
        '"AppState"\n{\n'
        f'\t"appid"\t\t"{appid}"\n\t"name"\t\t"Test Game"\n\t"StateFlags"\t\t"1026"\n\t"buildid"\t\t"0"\n'
        f'\t"BytesToDownload"\t\t"{to_download}"\n\t"BytesDownloaded"\t\t"{downloaded}"\n'
        f'\t"BytesToStage"\t\t"{to_stage}"\n\t"BytesStaged"\t\t"{staged}"\n}}\n')


def test_staged_files_beat_a_stale_manifest(tmp_path, monkeypatch):
    lib = tmp_path / "Steam"
    _manifest(lib, "502500", 1, 700, 1, 1000)  # what Steam wrote when the download began
    dl = lib / "steamapps" / "downloading" / "502500" / "Game"
    dl.mkdir(parents=True)
    with open(dl / "big.pak", "wb") as f:  # full-size but mostly not written yet (sparse)
        f.truncate(10 * 1024 * 1024)
    with open(dl / "small.bin", "wb") as f:
        f.write(os.urandom(4096))
    s = S.Steam()
    monkeypatch.setattr(s, "library_dirs", lambda: [str(lib)])
    clock = [100.0]
    monkeypatch.setattr(S.time, "monotonic", lambda: clock[0])
    written = S.staged_bytes(str(lib / "steamapps" / "downloading" / "502500"))
    assert 4096 <= written < 10 * 1024 * 1024  # blocks on disk, not the 10 MB the file claims
    total = 4 * written
    _manifest(lib, "502500", 1, total * 7 // 10, 1, total)
    row = s.busy()["502500"]
    assert row["progress"] == 25.0 and "speed" not in row  # one sample: no speed yet
    with open(dl / "more.bin", "wb") as f:
        f.write(os.urandom(written))
    clock[0] += 2
    row = s.busy()["502500"]
    grown = S.staged_bytes(str(lib / "steamapps" / "downloading" / "502500"))
    assert row["progress"] == round(100 * grown / total, 1)
    raw = (grown - written) / 2
    assert abs(row["speed"] - raw * 0.7) < 1  # shown as downloaded bytes, like Steam
    assert row["eta"] == int((total - grown) / raw)


def test_no_staging_folder_keeps_the_manifest_figure(tmp_path, monkeypatch):
    lib = tmp_path / "Steam"
    _manifest(lib, "10", 50, 100, 0, 0)
    s = S.Steam()
    monkeypatch.setattr(s, "library_dirs", lambda: [str(lib)])
    assert s.busy()["10"]["progress"] == 50.0


def test_a_closed_steam_downloads_nothing(tmp_path, monkeypatch):
    # Steam closed mid-download leaves the manifest saying "downloading" (StateFlags 1026):
    # that game must not stay in Downloads while Steam is not even running.
    lib = tmp_path / "Steam"
    _manifest(lib, "502500", 50, 100, 0, 0)
    s = S.Steam()
    monkeypatch.setattr(s, "library_dirs", lambda: [str(lib)])
    monkeypatch.setattr(S, "WINDOWS", False)
    monkeypatch.setattr(steamshortcut, "steam_running", lambda: False)
    assert s.busy() == {}
    monkeypatch.setattr(steamshortcut, "steam_running", lambda: True)
    assert s.busy()["502500"]["progress"] == 50.0

import time

from cornerplay import savebackup

DAY = 86400


def test_history_keeps_recent_then_daily_then_weekly():
    now = 1_800_000_000
    made = {f"b{i}": now - i * 3600 * 6 for i in range(0, 4 * 60)}  # every 6 hours for 60 days
    kept = savebackup.keepers(made, 5, now)
    ages = sorted((now - made[n]) / DAY for n in kept)
    assert {"b0", "b1", "b2", "b3", "b4"} <= kept
    assert sum(1 for a in ages if a < 7) <= 5 + 7
    weekly = [a for a in ages if 7 <= a < 63]
    assert 7 <= len(weekly) <= 8                      # one a week for two months
    assert not [a for a in ages if a >= 63]           # older ones go
    assert len(kept) < len(made) / 10


def test_pruning_spares_pinned_backups(tmp_path, monkeypatch):
    import types
    monkeypatch.setattr(savebackup, "BACKUPS", tmp_path)
    g = types.SimpleNamespace(key="epic:x")
    folder = savebackup._folder(g)
    folder.mkdir(parents=True)
    old = time.strftime("%Y-%m-%d_%H-%M-%S", time.localtime(time.time() - 200 * DAY)) + ".zip"
    (folder / old).write_bytes(b"")
    for i in range(6):  # newer ones, so the old one is not among the last few
        (folder / (time.strftime("%Y-%m-%d_%H-%M-%S", time.localtime(time.time() - i * 60)) + ".zip")).write_bytes(b"")
    savebackup.pin(g, old)
    savebackup.prune(folder)
    assert (folder / old).exists()
    savebackup.pin(g, old, False)
    savebackup.prune(folder)
    assert not (folder / old).exists()

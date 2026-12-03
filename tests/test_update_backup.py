"""Before Cornerplay updates itself, the settings are backed up (the last 5 kept), and Settings can
put back the newest one."""
import json
import os
import time

from cornerplay import backup
from cornerplay.config import CONFIG_DIR, settings


def test_backups_before_updates_keep_the_last_five(tmp_path):
    settings.set("card_size", 150)
    made = []
    for i in range(7):
        made.append(backup.before_update(f"0.{30 + i}.0", tmp_path))
        os.utime(made[-1], (time.time() - 100 + i, time.time() - 100 + i))  # a clear order, in the past
    kept = sorted(p.name for p in tmp_path.glob("*.zip"))
    assert len(kept) == 5 and all("-before-0.3" in k for k in kept)
    assert backup.last_update_backup(tmp_path) == made[-1]


def test_restore_copies_are_neither_counted_nor_pruned(tmp_path):
    (tmp_path / "Cornerplay-backup-2026-12-03-1200-before-restore.zip").write_bytes(b"x")
    assert backup.last_update_backup(tmp_path) == ""
    for i in range(6):
        backup.before_update(f"1.{i}.0", tmp_path)
    assert (tmp_path / "Cornerplay-backup-2026-12-03-1200-before-restore.zip").exists()


def test_undo_the_last_update_puts_the_settings_back(tmp_path):
    settings.set("card_size", 150)
    path = backup.before_update("0.31.0", tmp_path)
    settings.set("card_size", 260)
    backup.restore(path)
    assert json.loads((CONFIG_DIR / "settings.json").read_text())["card_size"] == 150

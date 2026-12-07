"""An uninstall that leaves the game's folder behind says where, instead of a plain 'Removed'."""
from cornerplay.appcore import _left_behind


def test_folder_the_store_tool_could_not_delete(tmp_path):
    lines = ['[LFS Utils] ERROR: Failed removing directory "sr5" with OSError(39, \'Directory not empty\')',
             f'[Core] ERROR: Deleting "{tmp_path}" failed, please remove manually.']
    assert _left_behind(lines) == str(tmp_path)


def test_nothing_left_or_already_gone(tmp_path):
    assert _left_behind(["[Core] INFO: Game has been uninstalled."]) == ""
    assert _left_behind([f'[Core] ERROR: Deleting "{tmp_path / "gone"}" failed, please remove manually.']) == ""

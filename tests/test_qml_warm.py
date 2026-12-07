"""The compiled interface kept fresh (ui.py): after an update or an edit, the QML is compiled in
the background while the window is not there, so building it again does not stall for 1.5 s."""
import os
import time

from cornerplay import ui


def _qml(d, name, age):
    p = d / name
    p.write_text("import QtQuick\nItem {}\n")
    t = time.time() - age
    os.utime(p, (t, t))
    return p


def test_stamp_follows_the_files(tmp_path):
    qml, stamp = tmp_path / "qml", tmp_path / "stamp"
    qml.mkdir()
    _qml(qml, "Main.qml", 100)
    assert not ui.qml_compiled_since(str(stamp), str(qml)), "never compiled"
    ui.note_compiled(str(stamp))
    assert ui.qml_compiled_since(str(stamp), str(qml))
    _qml(qml, "GamePage.qml", -5)  # edited after the last compile
    assert not ui.qml_compiled_since(str(stamp), str(qml))


def test_warm_does_nothing_when_fresh(tmp_path, monkeypatch):
    stamp = tmp_path / "stamp"
    monkeypatch.setattr(ui, "qml_newest", lambda *a: 0.0)
    ui.note_compiled(str(stamp))
    started = []
    monkeypatch.setattr("subprocess.Popen", lambda *a, **k: started.append(a))
    assert ui.warm_compiled(str(stamp)) is None and not started


def test_warm_compiles_with_check_when_behind(tmp_path, monkeypatch):
    started = []

    class P:
        returncode = 0

        def poll(self):
            return 0
    monkeypatch.setattr(ui, "_warming", None)
    monkeypatch.setattr(ui, "qml_newest", lambda *a: time.time() + 60)
    monkeypatch.setattr("subprocess.Popen", lambda argv, **k: started.append((argv, k)) or P())
    assert ui.warm_compiled(str(tmp_path / "stamp")) is not None
    argv, kw = started[0]
    assert argv[-2:] == ["cornerplay", "--check"] and kw["env"]["QT_QPA_PLATFORM"] == "offscreen"

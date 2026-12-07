import hashlib
import io
import zipfile

import pytest

from cornerplay import plugins, pluginstore


def _zip(files):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        for n, t in files.items():
            z.writestr(n, t)
    return buf.getvalue()


def _entry(data, name="short", version="1.0", url="https://x/short.zip"):
    return {"name": name, "title": "Short", "version": version, "url": url, "sha256": hashlib.sha256(data).hexdigest()}


def _serve(monkeypatch, data):
    monkeypatch.setattr(pluginstore, "_download", lambda url: data)


def test_install_update_and_remove(monkeypatch):
    v1 = _zip({"short/plugin.py": "NAME = 'Short'\n", "short/data.txt": "1"})
    _serve(monkeypatch, v1)
    pluginstore.install(_entry(v1))
    assert (plugins.FOLDER / "short" / "plugin.py").is_file()
    assert not next(p for p in plugins.available() if p["name"] == "short")["on"]  # starts off
    rows = pluginstore.entries({"plugins": [_entry(v1, version="1.2")]})
    assert rows[0]["update"] and rows[0]["fromStore"]
    v2 = _zip({"plugin.py": "NAME = 'Short 2'\n"})
    _serve(monkeypatch, v2)
    pluginstore.install(_entry(v2, version="1.2"))
    assert not (plugins.FOLDER / "short" / "data.txt").exists()  # old files replaced
    assert not pluginstore.entries({"plugins": [_entry(v2, version="1.2")]})[0]["update"]
    pluginstore.remove("short")
    assert not (plugins.FOLDER / "short").exists()


def test_refuses_bad_downloads_and_leaves_nothing(monkeypatch):
    good = _zip({"plugin.py": "x"})
    _serve(monkeypatch, good)
    with pytest.raises(pluginstore.StoreError, match="sha256"):
        pluginstore.install(dict(_entry(good), sha256="0" * 64))
    evil = _zip({"plugin.py": "x", "../../escape.py": "x"})
    _serve(monkeypatch, evil)
    with pytest.raises(pluginstore.StoreError):
        pluginstore.install(_entry(evil))
    assert not (plugins.FOLDER / "short").exists() and not (plugins.FOLDER.parent / "escape.py").exists()
    assert not [p for p in plugins.FOLDER.iterdir() if p.name.startswith(".")]  # no temp folders left


def test_own_plugin_of_the_same_name_is_left_alone(monkeypatch):
    (plugins.FOLDER / "short").mkdir(parents=True)
    (plugins.FOLDER / "short" / "plugin.py").write_text("mine")
    data = _zip({"plugin.py": "theirs"})
    _serve(monkeypatch, data)
    with pytest.raises(pluginstore.StoreError, match="of your own"):
        pluginstore.install(_entry(data))
    assert (plugins.FOLDER / "short" / "plugin.py").read_text() == "mine"


def test_index_entries_must_be_well_formed():
    ok = {"name": "a", "url": "https://x/a.py", "sha256": "a" * 64}
    bad = [{"name": "../x", "url": "https://x", "sha256": "a" * 64}, {"name": "b", "url": "http://x", "sha256": "a" * 64},
           {"name": "c", "url": "https://x", "sha256": "nope"}, "junk"]
    assert [e["name"] for e in pluginstore.entries({"plugins": [ok] + bad})] == ["a"]

"""The plugin store: plugins other people wrote, listed in an index on GitHub and installed into
the plugins folder (plugins.py) from Settings > Advanced > Plugins.

The index (INDEX_URL) is JSON:
    {"plugins": [{"name": "short-games", "title": "Short games", "description": "...",
                  "author": "...", "version": "1.2", "url": "https://.../short-games.zip",
                  "sha256": "<of the download>", "homepage": "https://..."}]}
url is a .zip (plugin.py at its top, or in one folder) or a plain plugin.py. The download must
match its sha256, or nothing is installed. A plugin installed from here starts switched off,
like any new plugin folder: it runs with your own rights once you switch it on.
"""
import hashlib
import io
import re
import shutil
import tempfile
import zipfile
from pathlib import Path

from . import plugins
from .config import read_json, write_json
from .net import requests

INDEX_URL = "https://raw.githubusercontent.com/raulgbh-ctrl/cornerplay/main/plugins/index.json"
MAX_BYTES = 5 * 1024 * 1024
NAME = re.compile(r"[a-z0-9][a-z0-9_-]{0,40}")
UA = {"User-Agent": "Cornerplay (Linux game launcher)"}


class StoreError(Exception):
    pass


def _versions():
    return (read_json(plugins.STATE) or {}).get("store") or {}


def _vkey(v):
    return [int(x) if x.isdigit() else x for x in re.split(r"[.-]", str(v or "0"))]


def _newer(a, b):
    try:
        return _vkey(a) > _vkey(b)
    except TypeError:  # "1.a" against "1.2": compare as text
        return str(a) > str(b)


def entries(index):
    """The index's plugins that are well formed, with what this PC has of each."""
    have = {p["name"] for p in plugins.available()}
    versions = _versions()
    out = []
    for p in (index or {}).get("plugins") or []:
        if not isinstance(p, dict) or not NAME.fullmatch(str(p.get("name", ""))):
            continue
        if not str(p.get("url", "")).startswith("https://") or not re.fullmatch(r"[0-9a-f]{64}", str(p.get("sha256", "")).lower()):
            continue
        name = p["name"]
        mine = versions.get(name, "")
        out.append({"name": name, "title": str(p.get("title") or name)[:60], "description": str(p.get("description") or "")[:200],
                    "author": str(p.get("author") or "")[:60], "version": str(p.get("version") or "")[:20],
                    "homepage": str(p.get("homepage") or "") if str(p.get("homepage") or "").startswith("https://") else "",
                    "url": p["url"], "sha256": p["sha256"].lower(),
                    "installed": name in have, "mine": mine, "fromStore": name in versions,
                    "update": name in have and bool(mine) and _newer(p.get("version"), mine)})
    return out


def fetch_index(url=INDEX_URL):
    r = requests.get(url, headers=UA, timeout=20)
    if r.status_code == 404:
        return {"plugins": []}  # no index published yet
    r.raise_for_status()
    data = r.json()
    return data if isinstance(data, dict) else {"plugins": []}


def _download(url):
    r = requests.get(url, headers=UA, timeout=60, stream=True)
    r.raise_for_status()
    buf = io.BytesIO()
    for chunk in r.iter_content(64 * 1024):
        buf.write(chunk)
        if buf.tell() > MAX_BYTES:
            raise StoreError("The plugin is too big (over 5 MB)")
    return buf.getvalue()


def _unpack(data, url, dest):
    """The plugin's files into dest: a lone plugin.py, or a zip's contents (one top folder unwrapped)."""
    if not url.lower().split("?")[0].endswith(".zip"):
        (dest / "plugin.py").write_bytes(data)
        return
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile:
        raise StoreError("The download is not a zip file")
    names = [n for n in z.namelist() if not n.endswith("/")]
    tops = {n.split("/", 1)[0] for n in names}
    strip = (tops.pop() + "/") if len(tops) == 1 and all("/" in n for n in names) else ""
    for n in names:
        rel = n[len(strip):] if strip and n.startswith(strip) else n
        target = (dest / rel).resolve()
        if not str(target).startswith(str(dest.resolve()) + "/") or z.getinfo(n).file_size > MAX_BYTES:
            raise StoreError("The zip has a file outside its folder")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(z.read(n))
    if not (dest / "plugin.py").is_file():
        raise StoreError("The zip has no plugin.py")


def install(entry):
    """Download, check and put a plugin in place (an update replaces the old files). Returns its title."""
    name = entry["name"]
    if not NAME.fullmatch(name):
        raise StoreError("Not a plugin name")
    if (plugins.FOLDER / name).exists() and name not in _versions():
        raise StoreError(f"You already have a plugin of your own called {name}: it was left as it is")
    data = _download(entry["url"])
    if hashlib.sha256(data).hexdigest() != entry["sha256"]:
        raise StoreError("The download does not match the index (sha256): not installed")
    plugins.FOLDER.mkdir(parents=True, exist_ok=True)
    tmp = Path(tempfile.mkdtemp(prefix=f".{name}.", dir=plugins.FOLDER))
    try:
        _unpack(data, entry["url"], tmp)
        final = plugins.FOLDER / name
        if final.exists():
            shutil.rmtree(final)
        tmp.rename(final)
    finally:
        if tmp.exists():
            shutil.rmtree(tmp, ignore_errors=True)
    st = read_json(plugins.STATE) or {}
    st.setdefault("store", {})[name] = entry.get("version", "")
    write_json(plugins.STATE, st)
    return entry.get("title") or name


def remove(name):
    if not NAME.fullmatch(name or ""):
        return
    shutil.rmtree(plugins.FOLDER / name, ignore_errors=True)
    plugins.set_on(name, False)
    st = read_json(plugins.STATE) or {}
    (st.get("store") or {}).pop(name, None)
    write_json(plugins.STATE, st)

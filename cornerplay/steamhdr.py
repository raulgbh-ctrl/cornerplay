"""HDR while playing, for Steam's own games: Steam starts them, so the switches that let a
Windows game draw in HDR (runner.hdr_env: Wine's Wayland driver and Proton's HDR) have to be in
the game's launch options in Steam (Properties > General > Launch options).

Steam keeps those per account in userdata/<account>/config/localconfig.vdf, under
UserLocalConfigStore > Software > Valve > Steam > apps > <appid> > LaunchOptions. The switches
go in front ("NAME=1 ... %command%" also works before wrappers and `bash -c`), and only the ones
the game did not have already are added. Which ones Cornerplay added is remembered
(steam_hdr.json), so turning HDR off takes away just those and never a switch you typed
yourself. Steam rewrites the file when it exits, so it is only changed while Steam is closed. A
copy of the file is kept as localconfig.vdf.cornerplay-backup before each change.
"""
import os
import re
import shutil

from . import vdf

SWITCHES = ["PROTON_ENABLE_WAYLAND=1", "PROTON_ENABLE_HDR=1", "DXVK_HDR=1"]
PATH = ("UserLocalConfigStore", "Software", "Valve", "Steam", "apps")


def _node(d, key, create=False):
    """Child dict by key, matching case like Steam does (it writes "valve" and "Valve")."""
    for k, v in d.items():
        if k.lower() == key.lower() and isinstance(v, dict):
            return v
    if create:
        d[key] = {}
        return d[key]
    return None


def _app(conf, appid, create=False):
    node = conf
    for key in PATH:
        node = _node(node, key, create)
        if node is None:
            return None
    return _node(node, str(appid), create)


def _has(options: str, switch: str) -> bool:
    return re.search(r"(?:^|\s)" + re.escape(switch) + r"(?=\s|$)", options or "") is not None


def add(options: str) -> tuple:
    """(new launch options, the switches added)."""
    options = (options or "").strip()
    missing = [s for s in SWITCHES if not _has(options, s)]
    if not missing:
        return options, []
    if "%command%" not in options:  # empty, or only arguments for the game
        options = ("%command% " + options).strip()
    return " ".join(missing) + " " + options, missing


def remove(options: str, added) -> str:
    """The launch options without the switches Cornerplay added; "" when nothing else is left."""
    out = options or ""
    for s in added or []:
        out = re.sub(r"(?:^|\s)" + re.escape(s) + r"(?=\s|$)", " ", out, count=1)
    out = re.sub(r"\s+", " ", out).strip()
    return "" if out == "%command%" else out


def current(path, appid) -> bool:
    """The game's launch options in Steam have every HDR switch."""
    app = _app(vdf.load(path), appid) or {}
    opts = str(app.get("LaunchOptions", ""))
    return all(_has(opts, s) for s in SWITCHES)


def set_hdr(path, appid, on: bool, added=None) -> list:
    """Put the HDR switches in the game's launch options (on), or take out the ones Cornerplay
    added (off; `added` from the earlier call). Returns what is Cornerplay's now. Steam must be closed."""
    if not os.path.isfile(path):
        raise RuntimeError("Steam has not been set up on this PC yet (start it and sign in once)")
    conf = vdf.load(path)
    if not conf:
        raise RuntimeError("Could not read Steam's localconfig.vdf")
    app = _app(conf, appid, create=on)
    before = str((app or {}).get("LaunchOptions", ""))
    if on:
        after, new = add(before)
        ours = list(dict.fromkeys(list(added or []) + new))
    else:
        after, ours = remove(before, added), []
    if after == before.strip() and (app is None or after == before):
        return ours
    if after:
        app["LaunchOptions"] = after
    elif app is not None:
        app.pop("LaunchOptions", None)
    shutil.copy2(path, path + ".cornerplay-backup")
    tmp = path + ".cornerplay-tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(vdf.dumps(conf))
    os.replace(tmp, path)
    return ours

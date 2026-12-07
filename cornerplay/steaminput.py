"""Whether Steam Input steers a Steam game: Steam's own per-game setting (the game's
Properties → Controller → "Override for <game>").

Steam keeps it per account in userdata/<account>/config/localconfig.vdf, under
UserLocalConfigStore > apps > <appid> > UseSteamControllerConfig: "0" turns Steam Input off
(the game reads the controller itself), "2" turns it on (Steam hands the game a virtual
Xbox pad), and no value leaves it to Steam's default. Steam rewrites the file when it exits,
so it is only changed while Steam is closed (Cornerplay closes and reopens Steam around the
change). A copy of the file is kept as localconfig.vdf.cornerplay-backup before each change.
"""
import os
import shutil

from . import vdf

KEY = "UseSteamControllerConfig"
MODES = {"on": "2", "off": "0"}  # "" (Steam's default) removes the value


def _node(d, key, create=False):
    """Child dict by key, matching case like Steam does."""
    for k, v in d.items():
        if k.lower() == key.lower() and isinstance(v, dict):
            return v
    if create:
        d[key] = {}
        return d[key]
    return None


def _app(conf, appid, create=False):
    node = _node(conf, "UserLocalConfigStore", create)
    node = node is not None and _node(node, "apps", create)
    return _node(node, str(appid), create) if node else None


def choices():
    return [{"label": "Steam's choice (set in Steam)", "value": ""},
            {"label": "On: Steam turns the pad into an Xbox controller", "value": "on"},
            {"label": "Off: the game reads the controller itself", "value": "off"}]


def current(path, appid):
    """"on", "off" or "" (Steam's default) for this game in this localconfig.vdf."""
    app = _app(vdf.load(path), appid) or {}
    value = str(app.get(KEY, ""))
    return next((mode for mode, v in MODES.items() if v == value), "")


def set_mode(path, appid, mode):
    """Set the game's Steam Input to "on", "off" or "" (Steam's default). Steam must be closed."""
    if mode and mode not in MODES:
        raise ValueError(f"Unknown Steam Input mode: {mode}")
    if not os.path.isfile(path):
        raise RuntimeError("Steam has not been set up on this PC yet (start it and sign in once)")
    conf = vdf.load(path)
    if not conf:
        raise RuntimeError("Could not read Steam's localconfig.vdf")
    app = _app(conf, appid, create=bool(mode))
    if mode:
        app[KEY] = MODES[mode]
    elif app is not None:
        app.pop(KEY, None)
    shutil.copy2(path, path + ".cornerplay-backup")
    tmp = path + ".cornerplay-tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(vdf.dumps(conf))
    os.replace(tmp, path)

"""Cornerplay's options for Steam's own games: Steam starts them, so Cornerplay goes into the
game's launch options in Steam as a wrapper, `<cornerplay> --wrap steam:<appid> -- %command%`
(__main__.wrap). Then the game's frame cap, MangoHud and performance log, GameMode, gamescope,
HDR, graphics card and sound output apply, and Cornerplay sees the session (the performance
coach, after-session card and Do not disturb work for it).

The wrapper goes after any NAME=value switches at the front (they are for the whole command)
and before everything else, wrappers and `bash -c` included. `--wrap steam:<appid> --` marks it
as Cornerplay's, so taking it out never touches the rest. Launch options live in
userdata/<account>/config/localconfig.vdf (steamhdr.py has the details); Steam must be closed.
"""
import os
import re
import shlex
import shutil

from . import steamhdr, vdf

ENV_WORD = re.compile(r"[A-Za-z_][A-Za-z0-9_]*=\S*$")


def command() -> str:
    """How Steam should start Cornerplay: the installed `cornerplay` command."""
    exe = shutil.which("cornerplay")
    if not exe:
        raise RuntimeError("The cornerplay command was not found on this PC's PATH, so Steam could not start it")
    return os.path.abspath(exe)  # absolute: Steam's own PATH may not have ~/.local/bin


def _marker(appid) -> str:
    return f"--wrap steam:{appid} --"


def wrapped(options: str, appid) -> bool:
    return _marker(appid) in (options or "")


def add(options: str, appid, exe: str) -> str:
    options = (options or "").strip()
    if wrapped(options, appid):
        return options
    if "%command%" not in options:  # empty, or only arguments for the game
        options = ("%command% " + options).strip()
    words = options.split(" ")
    i = 0
    while i < len(words) and (words[i] == "" or ENV_WORD.match(words[i])):
        i += 1
    ours = f"{shlex.quote(exe)} {_marker(appid)}"
    return " ".join([w for w in words[:i] if w] + [ours] + words[i:]).strip()


def remove(options: str, appid) -> str:
    out = re.sub(r"(?:'[^']*'|\S+) " + re.escape(_marker(appid)) + r"(?: |$)", "", options or "", count=1)
    out = re.sub(r"\s+", " ", out).strip()
    return "" if out == "%command%" else out


def current(path, appid) -> bool:
    app = steamhdr._app(vdf.load(path), appid) or {}
    return wrapped(str(app.get("LaunchOptions", "")), appid)


def set_wrap(path, appid, on: bool, exe: str = "") -> None:
    """Put Cornerplay in the game's launch options (on) or take it out (off). Steam must be closed."""
    if not os.path.isfile(path):
        raise RuntimeError("Steam has not been set up on this PC yet (start it and sign in once)")
    conf = vdf.load(path)
    if not conf:
        raise RuntimeError("Could not read Steam's localconfig.vdf")
    app = steamhdr._app(conf, appid, create=on)
    before = str((app or {}).get("LaunchOptions", ""))
    after = add(before, appid, exe or command()) if on else remove(before, appid)
    if after == before:
        return
    if after:
        app["LaunchOptions"] = after
    elif app is not None:
        app.pop("LaunchOptions", None)
    shutil.copy2(path, path + ".cornerplay-backup")
    tmp = path + ".cornerplay-tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(vdf.dumps(conf))
    os.replace(tmp, path)

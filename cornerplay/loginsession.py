"""A "Cornerplay (TV)" session at the login screen, like the Steam Deck's Game Mode.

Picking it at login starts gamescope with Cornerplay in TV mode, full screen; leaving TV mode ends
the session (back to the login screen). Installing it writes two files, which needs the
administrator's password once (pkexec):
  /usr/share/wayland-sessions/cornerplay.desktop   what the login screen lists
  /usr/local/bin/cornerplay-session                 starts gamescope + Cornerplay
Removing it deletes both.
"""
import os
import shlex
import shutil
import subprocess
import sys

from . import host

DESKTOP = "/usr/share/wayland-sessions/cornerplay.desktop"
SCRIPT = "/usr/local/bin/cornerplay-session"


PACKAGED = "/usr/share/wayland-sessions/cornerplay-tv.desktop"   # the one the package / install.sh brings


def installed() -> bool:
    return os.path.isfile(DESKTOP) and os.path.isfile(SCRIPT)


def packaged() -> bool:
    """Cornerplay's package (or install.sh --session) put "Cornerplay (TV)" at the login screen."""
    return os.path.isfile(PACKAGED)


def session_name() -> str:
    """The session's .desktop name, for autologin: the package's if it is there."""
    return "cornerplay-tv" if packaged() else "cornerplay" if installed() else ""


# --- straight into TV mode when the PC starts: the login screen's autologin, in a file of its own
AUTOLOGIN = {"sddm": "/etc/sddm.conf.d/zz-cornerplay-autologin.conf",
             "lightdm": "/etc/lightdm/lightdm.conf.d/90-cornerplay-autologin.conf"}


def display_manager() -> str:
    """"sddm", "lightdm", "gdm", ... from systemd's display-manager.service, or ""."""
    try:
        target = os.path.realpath("/etc/systemd/system/display-manager.service")
    except OSError:
        return ""
    name = os.path.basename(target).removesuffix(".service")
    return name if target != "/etc/systemd/system/display-manager.service" else ""


def _autologin_text(dm, user, session):
    if dm == "sddm":  # Relogin=false: leaving the session shows the login screen, not TV mode again
        return f"# Written by Cornerplay (Settings > TV & sound); remove it there.\n[Autologin]\nUser={user}\nSession={session}.desktop\nRelogin=false\n"
    return f"# Written by Cornerplay (Settings > TV & sound); remove it there.\n[Seat:*]\nautologin-user={user}\nautologin-session={session}\n"


def autologin_on() -> bool:
    path = AUTOLOGIN.get(display_manager())
    return bool(path) and os.path.isfile(path)


def autologin_supported() -> str:
    """"" when the PC can start straight into the session, else why not."""
    dm = display_manager()
    if dm not in AUTOLOGIN:
        return f"Your login screen ({dm or 'unknown'}) is not supported yet: SDDM and LightDM are"
    if not session_name():
        return "Add Cornerplay (TV) to the login screen first"
    return ""


def set_autologin(on: bool) -> str:
    """Start (or stop starting) straight into Cornerplay (TV). "" when done, else why not."""
    import getpass
    import re
    dm = display_manager()
    path = AUTOLOGIN.get(dm)
    if not path:
        return autologin_supported()
    if not on:
        cmd = ["pkexec", "rm", "-f", path]
    else:
        why = autologin_supported()
        user = getpass.getuser()
        if why:
            return why
        if not re.fullmatch(r"[a-z_][a-z0-9_.-]*\$?", user):
            return "Your user name has characters the login screen's file cannot take"
        text = _autologin_text(dm, user, session_name())
        cmd = ["pkexec", "sh", "-c", f"mkdir -p {shlex.quote(os.path.dirname(path))} && "
                                     f"printf %s {shlex.quote(text)} > {shlex.quote(path)} && chmod 644 {shlex.quote(path)}"]
    try:
        r = subprocess.run(host.argv(cmd), capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as e:
        return type(e).__name__
    return "" if r.returncode == 0 else ((r.stderr or "").strip().splitlines() or ["not allowed"])[-1][-160:]


def available() -> bool:
    return bool(shutil.which("gamescope")) and bool(shutil.which("pkexec"))


def launcher() -> str:
    """How this Cornerplay is started: its launcher, else Python on the package folder."""
    found = shutil.which("cornerplay")
    if found:
        return shlex.quote(found)
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    return f"env PYTHONPATH={shlex.quote(root)} {shlex.quote(sys.executable)} -m cornerplay"


def _script() -> str:
    return f"""#!/bin/sh
# Cornerplay (TV): a console-style session. Written by Cornerplay; remove it from Settings.
export XDG_CURRENT_DESKTOP=gamescope
export CORNERPLAY_SESSION=1
LOG="${{XDG_STATE_HOME:-$HOME/.local/state}}/cornerplay/session.log"
if [ "$1" != "--inside" ]; then
    mkdir -p "$(dirname "$LOG")"
    [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 1000000 ] && mv -f "$LOG" "$LOG.old"
    echo "--- $(date '+%F %T') session starts" >> "$LOG"
    # full screen at the display's own resolution, adaptive sync where the screen has it
    exec gamescope -e -f --adaptive-sync -- "$0" --inside >> "$LOG" 2>&1
fi
# Inside gamescope: Cornerplay again after a crash (3 times in a minute at most), so a crash
# is not the login screen. Leaving TV mode (exit 0) or logging out ends the session.
tries=0
while :; do
    start=$(date +%s)
    {launcher()} --tv --session
    code=$?
    case $code in 0|130|143) exit 0 ;; esac
    [ $(( $(date +%s) - start )) -gt 60 ] && tries=0
    tries=$((tries + 1))
    echo "$(date '+%F %T') Cornerplay stopped (exit $code), starting it again ($tries)"
    [ $tries -ge 3 ] && exit "$code"
    sleep 1
done
"""


def outdated() -> bool:
    """Installed, but by an older Cornerplay (or Cornerplay moved): Settings offers to update it."""
    try:
        with open(SCRIPT) as f:
            return installed() and f.read() != _script()
    except OSError:
        return False


def log_path() -> str:
    return os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "cornerplay", "session.log")


DESKTOP_TEXT = """[Desktop Entry]
Name=Cornerplay (TV)
Comment=Your games, full screen, for the controller
Exec=/usr/local/bin/cornerplay-session
Type=Application
DesktopNames=gamescope
"""


def install() -> str:
    """"" when done, else why not. Asks for the administrator's password once."""
    if not available():
        return "Needs gamescope" if not shutil.which("gamescope") else "Needs pkexec"
    script = (f"mkdir -p /usr/share/wayland-sessions /usr/local/bin && "
              f"printf %s {shlex.quote(_script())} > {SCRIPT} && chmod 755 {SCRIPT} && "
              f"printf %s {shlex.quote(DESKTOP_TEXT)} > {DESKTOP} && chmod 644 {DESKTOP}")
    try:
        r = subprocess.run(host.argv(["pkexec", "sh", "-c", script]), capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as e:
        return type(e).__name__
    return "" if r.returncode == 0 else ((r.stderr or "").strip().splitlines() or ["not allowed"])[-1][-160:]


def remove() -> str:
    try:
        r = subprocess.run(host.argv(["pkexec", "rm", "-f", DESKTOP, SCRIPT]), capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as e:
        return type(e).__name__
    return "" if r.returncode == 0 else ((r.stderr or "").strip().splitlines() or ["not allowed"])[-1][-160:]


def restarted() -> int:
    """How many times this session started Cornerplay again after a crash (from its log)."""
    try:
        with open(log_path(), errors="replace") as f:
            tail = f.read()[-20000:]
    except OSError:
        return 0
    return tail.rsplit("session starts", 1)[-1].count("starting it again")

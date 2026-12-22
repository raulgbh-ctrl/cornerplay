"""Runs one game and uploads its cloud saves when it closes.

Cornerplay starts this as a detached process (python3 -m cornerplay.session <file>), so the
upload still happens if Cornerplay itself was closed while you played. The file holds
the game, its command, environment and working folder as JSON. Progress goes to
~/.cache/cornerplay/sessions/<key>.json, which Cornerplay watches to show what happened.
"""
import json
import os
import shutil
import subprocess
import sys
import time

from . import playtime
from .config import CACHE_DIR, write_json
from .stores.base import Game

SESSIONS = CACHE_DIR / "sessions"
ASK_WAIT = 10  # seconds Battle.net's sign-in window may show before it counts as waiting for you
LET_GO_AFTER = 20  # seconds after a Battle.net game starts that its windows stop being hidden


def status_file(key):
    return SESSIONS / (key.replace(":", "_").replace("/", "_") + ".json")


def notify(title, body):
    if shutil.which("notify-send"):
        subprocess.run(["notify-send", "-a", "Cornerplay", "-i", "cornerplay", title, body], check=False)


def run(game, argv, env_extra, cwd, log_path, sync, hide_launcher=True):
    """Run the game, wait for it, then upload saves. Returns the game's exit code.
    hide_launcher=False when the store app started it itself (a Steam game through --wrap):
    then that app is what you are looking at, so it is left in sight."""
    out = status_file(game.key)
    write_json(out, {"key": game.key, "state": "playing", "since": time.time(), "title": game.title})
    env = dict(os.environ)
    env.update(env_extra or {})
    if cwd and not os.path.isdir(cwd):
        cwd = None
    started = time.time()
    ended = None
    presence = None
    try:
        from . import discord
        presence = discord.start(game, started)
    except Exception:
        presence = None  # Discord is a nicety; never in the way of playing
    # Before the game starts: which of its store app's windows were already on screen (they stay).
    pid = {"pid": 0}
    hider = _hider(game, out, started, pid) if hide_launcher else None
    galaxy = _comet_start(game, env, log_path) if game.store == "gog" else None
    with open(log_path, "w", encoding="utf-8") as log:
        try:
            # Its own process group, so Quit / Force close in Cornerplay reach Wine's helpers too.
            proc = subprocess.Popen(argv, env=env, cwd=cwd or None, stdout=log, stderr=subprocess.STDOUT,
                                    start_new_session=True)
            write_json(out, {"key": game.key, "state": "playing", "since": started, "title": game.title,
                             "pid": proc.pid})
            pid["pid"] = proc.pid
            if game.store == "battlenet":
                code, started, ended = _battlenet(game, proc, out, started)
            elif game.store == "xbox" and game.install_path:
                code, started, ended = _follow_folder(game, proc, out, started)
            elif game.store == "prism" and game.install_path and os.name != "nt":
                code, started, ended = _follow_folder(game, proc, out, started, by_args=True)
            else:
                code = proc.wait()
        except OSError as e:
            log.write(f"Could not start: {e}\n")
            code = -1
    if hider:
        hider.finish()  # Steam: once its game is up; the others: now the game has closed
    _comet_stop(galaxy)
    if presence:
        presence.clear()
    if game.store in playtime.TIMED and started:
        try:
            playtime.record(game.key, started, ended)
        except OSError:
            pass  # never lose the save upload over a playtime file
    result = {"status": "skipped", "message": ""}
    if sync:
        write_json(out, {"key": game.key, "state": "uploading", "since": time.time(), "title": game.title})
        from . import saves
        result = saves.sync(game, "upload")
        if result["status"] == "conflict":
            notify(f"{game.title}: saves not uploaded",
                   "The cloud has newer saves from another PC. Open Cornerplay to choose which to keep.")
        elif result["status"] == "error":
            notify(f"{game.title}: cloud save upload failed", result["message"])
    write_json(out, {"key": game.key, "state": "done", "exit": code, "sync": result,
                     "title": game.title, "since": time.time(), "started": started, "log": log_path})
    return code


def _comet_start(game, env, log_path):
    """GOG: comet beside the game (comet.py), so it can unlock achievements and keep stats.
    Registers comet's stand-in Galaxy service in the game's prefix the first time. None when
    it is off, missing or you are not signed in to GOG; never in the way of the game."""
    from . import comet
    from .config import CACHE_DIR, read_json, settings
    if not settings.get("gog_comet") or not comet.supported():
        return None
    try:
        from .stores.gog import AUTH_FILE, Gog
        store = Gog()
        if not store.logged_in():
            return None
        if not comet.ready():
            comet.fetch()  # once (about 15 MB); Cornerplay usually fetched it already
        log = open(log_path + ".comet", "w", encoding="utf-8")
        prefix = env.get("WINEPREFIX", "")
        if prefix and not comet.service_installed(prefix):
            from . import runner
            kind, run = runner.compat()
            if kind in ("umu", "wine"):
                log.write("Registering comet's Galaxy service in the prefix\n")
                log.flush()
                subprocess.run(comet.install_service_argv(run), env=env, stdout=log, stderr=subprocess.STDOUT,
                               stdin=subprocess.DEVNULL, timeout=300, check=False)
        try:
            store._token()  # a fresh access token for comet to start with (renewed and saved when old)
        except Exception:
            pass
        user = (read_json(CACHE_DIR / "gog_user.json") or {}).get("username") or ""
        cenv = dict(os.environ, XDG_CONFIG_PATH=comet.auth_view(AUTH_FILE), COMET_IDLE_WAIT="30")
        proc = subprocess.Popen(comet.command(user), env=cenv, stdout=log, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, start_new_session=True)
        log.close()  # the child keeps its own copy
        return proc
    except Exception as e:  # comet is a nicety: the game starts either way
        try:
            with open(log_path + ".comet", "a", encoding="utf-8") as log:
                log.write(f"comet did not start: {type(e).__name__}: {e}\n")
        except OSError:
            pass
        return None


def _comet_stop(proc):
    """The game closed: comet goes too (it would on its own once the game disconnects)."""
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=10)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def _hider(game, out, started, pid):
    """Keeps the game's store app (Steam, Nexus, Prism) out of sight while it starts
    (launcherhide.py; Battle.net has its own watch in _battlenet). None when not wanted."""
    from . import launcherhide
    from .config import settings
    from .osinfo import WINDOWS
    spec = launcherhide.get(game.store)
    if not spec or game.store == "battlenet" or not settings.get("launchers_hide") or not launcherhide.available():
        return None
    started_fn = shown_fn = None
    if game.store == "steam":
        if not game.id.isdigit():
            return None
        from . import steamrun
        started_fn = lambda: game.id in steamrun.running()
        if not WINDOWS:  # Steam raises its own window about when the game's comes up: hide until then
            shown_fn = lambda: launcherhide.has_window(f"steam_app_{game.id}")
    elif game.store == "xbox":
        from .stores.xbox import NEXUS_ID
        if game.id == NEXUS_ID or game.id.startswith("xb-"):
            return None  # Nexus's own window was asked for / Cornerplay starts the game itself

    def need(title):
        write_json(out, {"key": game.key, "state": "playing", "since": started, "title": game.title,
                         "pid": pid["pid"], "needs": title, "needs_app": spec.name})
    return launcherhide.Hider(spec, started=started_fn, on_need=need, shown=shown_fn).start()


def _norm(path):
    r"""A program path to compare folders by: / between parts, lower case, and Wine's Z:\ (the
    Linux root) taken off, so a game seen as Z:\home\... matches /home/..."""
    p = (path or "").replace("\\", "/").rstrip("/").lower()
    return p[2:] if p.startswith("z:/") else p


def _command_lines() -> list:
    """Linux: [(pid, whole command line)] for every process this user can see."""
    me, out = os.getpid(), []
    for d in os.listdir("/proc"):
        if not d.isdigit() or int(d) == me:
            continue
        try:
            with open(f"/proc/{d}/cmdline", "rb") as f:
                line = f.read().replace(b"\0", b" ").decode("utf-8", "replace")
        except OSError:
            continue
        if line:
            out.append((int(d), line))
    return out


def _follow_folder(game, proc, out, started, wait_start=600, poll=2.0, grace=8.0, by_args=False):
    """Xbox games are started by someone else (explorer.exe on Windows, Nexus Launcher on Linux,
    which may hand the game to its window that is already open and return at once): follow the
    processes whose program is in the game's folder. Returns (exit code, started, ended);
    started is 0 when the game never showed up.
    by_args (Minecraft through Prism Launcher): follow the processes whose command line names the
    folder (Java, with the instance's natives on it), as Prism hands the game to its window that
    is already open, and stays open itself after the game closes."""
    from .osinfo import process_programs
    root = _norm(game.install_path) + "/"
    t0, seen, gone_since, code = time.time(), None, None, None
    while True:
        if code is None:
            code = proc.poll()
        if by_args:
            pids = [pid for pid, line in _command_lines() if root in line.replace("\\", "/").lower()]
        else:
            pids = [pid for pid, prog in process_programs() if _norm(prog).startswith(root)]
        if pids:
            if seen is None:
                seen = time.time()
            gone_since = None
            write_json(out, {"key": game.key, "state": "playing", "since": started, "title": game.title,
                             "pid": os.getpid(), "pids": pids})
        elif seen is not None:
            gone_since = gone_since or time.time()
            if time.time() - gone_since >= grace:  # gone for a while, not just restarting itself
                return (code or 0), seen, gone_since
        elif code is not None and time.time() - t0 > wait_start:
            return code, 0, 0  # it never started
        elif code not in (None, 0) and time.time() - t0 > 30:
            return code, 0, 0  # the launcher failed and nothing came up
        time.sleep(poll)


def _battlenet(game, proc, out, started):
    """Battle.net hands the game over and stays open (or quits): follow the game's own
    processes instead. This process stands for the session meanwhile (its pid is alive until
    the game closes); the game's pids go in the status file so Quit reaches the game itself.
    Returns (exit code, started, ended); started is 0 when the game never ran."""
    from . import bnethide
    from .config import settings
    from .stores.battlenet import BattleNet, close_launcher, launcher_running, watch
    store = BattleNet()
    state = {"pids": [], "needs": "", "was_open": launcher_running(store) or settings.get("battlenet_warm")}
    hide = bool(settings.get("launchers_hide")) and bnethide.available()

    def status():
        write_json(out, {"key": game.key, "state": "playing", "since": started, "title": game.title,
                         "pid": os.getpid(), "pids": state["pids"], "needs": state["needs"],
                         "needs_app": "Battle.net"})

    from .config import game_options
    own = game_options.get(game.key)
    fast = own["fast_cores"] if "fast_cores" in own else settings.get("fast_cores")

    def changed(pids):
        state["pids"] = pids
        if fast:  # Battle.net starts the game, so taskset at our start does not reach it
            from . import cores
            for pid in pids:
                cores.pin(pid)
        status()

    def tick(running):
        if not hide or state.get("let_go"):
            return
        if running:
            # Hidden while the game starts (Battle.net may still open or restore windows then);
            # after that a Battle.net window is one you asked for (its tray icon): it stays.
            if time.time() - state.setdefault("run_since", time.time()) > LET_GO_AFTER:
                state["let_go"] = True
                if not settings.get("battlenet_warm"):
                    bnethide.rule(False)
                return
        bnethide.park()  # classic Hyprland has no rule: windows are moved as they appear
        ask = bnethide.asking() if not running else {}
        # Its sign-in window shows for a few seconds even when it signs in by itself: only one
        # that is still there after ASK_WAIT really waits for you.
        if not ask:
            state.pop("ask_since", None)
        elif time.time() - state.setdefault("ask_since", time.time()) < ASK_WAIT and not state["needs"]:
            ask = {}
        need = (ask.get("title") or "Battle.net") if ask else ""
        if need != state["needs"]:
            state["needs"] = need
            if ask:
                bnethide.show(ask)  # the sign-in or error window, where you are
            status()
    if hide:
        bnethide.rule(True)
    status()
    try:
        seen, gone = watch(store, game, proc, changed, on_tick=tick)
    finally:
        if hide and not settings.get("battlenet_warm"):
            bnethide.rule(False)
    if not state["was_open"] and seen:
        close_launcher(store)  # opened only for this game: closed with it (not mid-download)
    elif hide and not settings.get("battlenet_warm"):
        bnethide.show()  # it was open before: back where you can see it
    code = proc.poll()
    return (0 if code is None else code), seen, (gone or None)


def main(path):
    with open(path, encoding="utf-8") as f:
        job = json.load(f)
    os.remove(path)
    game = Game.from_dict(job["game"])
    run(game, job["argv"], job.get("env"), job.get("cwd"), job["log"], job.get("sync"))


if __name__ == "__main__":
    main(sys.argv[1])

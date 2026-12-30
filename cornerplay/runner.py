"""Running Windows games: Proton through umu-launcher, plain Wine as fallback. On Windows
itself they simply run: no wrapper, no prefix, only the environment the user set."""
import os
import re
import shlex
import shutil

from contextlib import contextmanager
from contextvars import ContextVar
from pathlib import Path

from .config import CACHE_DIR, find_tool, settings
from .osinfo import WINDOWS

# One game's options, per thread: two games started at once each see only their own.
_overrides: ContextVar[dict] = ContextVar("overrides", default={})


@contextmanager
def using(overrides: dict):
    """Apply one game's overrides to everything built inside the block."""
    before = _overrides.set(overrides or {})
    try:
        yield
    finally:
        _overrides.reset(before)


def opt(name):
    """A setting, unless the current game overrides it."""
    own = _overrides.get()
    return own[name] if name in own else settings.get(name)


def split_args(text: str) -> list:
    """A game's launch options as separate words; a quote left open is said in plain words."""
    try:
        return shlex.split(text or "")
    except ValueError:
        raise StoreError("its launch options have a quote that is not closed") from None


def parse_env(text: str) -> dict:
    out = {}
    try:
        parts = shlex.split(text or "")
    except ValueError:
        parts = (text or "").split()
    for part in parts:
        k, sep, v = part.partition("=")
        if sep and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", k):
            out[k] = v
    return out


def user_env() -> dict:
    """The controller layout (padlayout.py), the global extra environment, then the current
    game's on top (so a hand-set SDL_GAMECONTROLLERCONFIG still wins)."""
    from . import padlayout, standin
    env = standin.env()  # a stand-in controller is in: look past the real pads (standin.py)
    env.update(padlayout.env(opt("pad_layout") or ""))
    from . import gpu  # which graphics card (gpu.py): the fast one by default on two-card PCs
    card = opt("gpu") or "auto"
    if card == "default":  # the game follows Settings
        card = settings.get("gpu") or "auto"
    env.update(gpu.env(card))
    sink = opt("audio_out") or ""
    if sink and sink != "default":  # this game's sound output (audioout.py)
        from . import audioout
        env.update(audioout.env(sink))
    env.update(parse_env(settings.get("env")))
    env.update(parse_env(_overrides.get().get("env", "")))
    return env


def steam_env(appid: str) -> dict:
    """A Steam game's environment when Steam starts it through `cornerplay --wrap` (steamwrap.py):
    the frame cap and performance log, Proton's switches (HDR, Wayland, NTSYNC, DLL overrides),
    the graphics card, the sound output and your extra variables. Not the controller ones: Steam
    Input hands Steam's games their pad, and the stand-in pad is for games Cornerplay starts."""
    env = perf_env("steam", appid)
    env.update(proton_extras())
    from . import gpu
    card = opt("gpu") or "auto"
    if card == "default":
        card = settings.get("gpu") or "auto"
    env.update(gpu.env(card))
    sink = opt("audio_out") or ""
    if sink and sink != "default":
        from . import audioout
        env.update(audioout.env(sink))
    env.update(parse_env(settings.get("env")))
    env.update(parse_env(_overrides.get().get("env", "")))
    return env


def proton_versions() -> list:
    """Every Proton build umu can use: [{"label", "value"}], value is a PROTONPATH.
    The builds come from protons.find(): Steam, Heroic, Lutris, umu, system, wherever they are."""
    from . import protons
    out = [{"label": "GE-Proton, always the latest (updates itself)", "value": "GE-Proton"},
           {"label": "UMU-Proton (umu-launcher's own build)", "value": ""}]
    out += [{"label": f"{p['label']}  ·  {p['source']}", "value": p["path"]} for p in protons.find()]
    return out


class StoreError(Exception):
    """A user-facing problem (missing tool, not signed in, ...)."""


def compat():
    """Return ("umu", path) or ("wine", path); raise if neither exists. ("native", "") on
    Windows, where Windows games need nothing in between."""
    if WINDOWS:
        return "native", ""
    umu = find_tool("umu-run")
    if umu:
        return "umu", umu
    wine = shutil.which("wine")
    if wine:
        return "wine", wine
    from . import pkgs
    raise StoreError(f"umu-launcher is not installed ({pkgs.hint('umu-launcher')})")


def prefix_path(store: str, game_id: str, create: bool = False) -> str:
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", f"{store}-{game_id}")
    p = settings.games_dir / "prefixes" / safe
    if create:
        p.mkdir(parents=True, exist_ok=True)
    return str(p)


# Anti-cheat for Proton: Steam's free "Proton EasyAntiCheat Runtime" and "Proton BattlEye
# Runtime" tools. Steam points Proton at them for its own games; for the others Cornerplay does
# the same (Proton adds /v2/lib64 and /v1/lib64/wine to these folders itself). A game still only
# runs when its developer turned on anti-cheat support for Linux.
ANTICHEAT_RUNTIMES = {"PROTON_EAC_RUNTIME": ("Proton EasyAntiCheat Runtime", "1826330"),
                      "PROTON_BATTLEYE_RUNTIME": ("Proton BattlEye Runtime", "1161040")}


def anticheat_runtimes() -> dict:
    """{"PROTON_EAC_RUNTIME": folder, ...} for the runtimes installed in any Steam library."""
    from . import protons
    found = {}
    for root in protons.steam_roots():
        try:
            libs = protons._steam_libraries(root)
        except Exception:
            libs = [root]
        for lib in libs:
            for var, (folder, _appid) in ANTICHEAT_RUNTIMES.items():
                d = os.path.join(lib, "steamapps", "common", folder)
                if var not in found and os.path.isdir(d):
                    found[var] = d
    return found


UMU_STORES = {"epic": "egs", "gog": "gog", "amazon": "amazon", "battlenet": "battlenet", "humble": "humble"}


def fixes_id(store: str, game_id: str) -> str:
    """The id GE-Proton and UMU-Proton know a game by ("umu-397540" for Epic's Borderlands 3),
    which turns on the fixes they carry for it. From the list inside the Proton build the game
    uses, or the newest one here when umu picks the build; "umu-default" when it is not listed."""
    import csv
    from . import protons
    chosen = os.path.expanduser((opt("proton") or "").strip())
    builds = [chosen] if os.path.isdir(chosen) else [p["path"] for p in protons.find()]
    lists = [f for f in (os.path.join(b, "protonfixes", "umu-database.csv") for b in builds) if os.path.isfile(f)]
    try:
        with open(max(lists, key=os.path.getmtime), newline="", encoding="utf-8") as f:
            for row in csv.reader(f):  # title, store, the store's id, umu id, ...
                if (len(row) > 3 and row[1] == UMU_STORES.get(store) and row[2].lower() == str(game_id).lower()
                        and re.fullmatch(r"umu-\w+", row[3])):
                    return row[3]
    except (OSError, ValueError, csv.Error):
        pass  # no such list on this PC: the game starts without them, as any unlisted one does
    return "umu-default"


def wine_env(store: str, game_id: str, umu_id: str = "") -> dict:
    """Environment for umu-run / wine for one game. On Windows: only what the user set."""
    if WINDOWS:
        env = parse_env(settings.get("env"))
        env.update(parse_env(_overrides.get().get("env", "")))
        return env
    env = {"WINEPREFIX": prefix_path(store, game_id, create=True)}
    env.update(anticheat_runtimes())
    kind, _ = compat()
    if kind == "umu":
        env["GAMEID"] = umu_id or fixes_id(store, game_id)
        env["STORE"] = UMU_STORES.get(store, "none")
        proton = (opt("proton") or "").strip()
        if proton:
            env["PROTONPATH"] = os.path.expanduser(proton)
    env.update(perf_env(store, game_id))
    env.update(proton_extras())
    env.update(user_env())
    return env


def wrapper_flags() -> list:
    """legendary's and nile's launch flags: run through our wrapper instead of their own Wine
    (Linux); nothing on Windows, where they start the game themselves."""
    return [] if WINDOWS else ["--no-wine", "--wrapper", wrapper_string()]


def ntsync_ok() -> bool:
    """The kernel's NT synchronisation driver (Linux 6.14+): Windows games' waiting and locking
    done in the kernel, smoother than esync/fsync. Proton uses it when told it may."""
    return os.access("/dev/ntsync", os.R_OK | os.W_OK)


def proton_extras() -> dict:
    """Proton switches from Settings and the game's Options: NTSYNC (on when the kernel has it),
    Wine's own Wayland driver (off unless asked), and DLL overrides (mods that load as a DLL)."""
    env = {}
    nt = opt("ntsync")
    if nt in (None, True, "default", "on") and settings.get("ntsync", True) and ntsync_ok():
        env["PROTON_USE_NTSYNC"] = "1"
    elif nt in (False, "off"):
        env["PROTON_NO_NTSYNC"] = "1"
    if opt("wayland") in (True, "on"):
        env["PROTON_ENABLE_WAYLAND"] = "1"
    env.update(hdr_env())
    dlls = (opt("dll_overrides") or "").strip()
    if dlls and re.fullmatch(r"[A-Za-z0-9_.,;=\- ]+", dlls):
        env["WINEDLLOVERRIDES"] = dlls.replace(" ", "")
    return env


def hdr_env() -> dict:
    """HDR while playing (a game's Options, Hyprland): playtweaks.hdr_begin puts the screen in HDR,
    and this lets the game itself draw in HDR. Under XWayland a Windows game never sees an HDR
    screen, so it runs on Wine's own Wayland driver, where DXVK and VKD3D-Proton find HDR the
    compositor offers (GE-Proton detects it from there; PROTON_ENABLE_HDR is its switch, and
    DXVK_HDR is for builds whose script leaves HDR alone, like Proton-CachyOS). Not under gamescope
    (it has its own HDR option), not when Wayland is turned off for the game, and only on a screen
    whose EDID says it can show HDR."""
    if WINDOWS or opt("hdr_desktop") is not True or opt("gamescope") is True or opt("wayland") in (False, "off"):
        return {}
    if not _hdr_screen():
        return {}
    return {"PROTON_ENABLE_WAYLAND": "1", "PROTON_ENABLE_HDR": "1", "DXVK_HDR": "1"}


def _hdr_screen() -> bool:
    from . import hypr
    try:
        if not hypr.running():
            return False
        m = next((x for x in hypr.monitors() if x.get("focused")), None)
        return bool(m) and ((m.get("colorManagementPreset") or "") == "hdr" or hypr.edid_hdr(m["name"]))
    except Exception:  # noqa: BLE001 - never stop a game from starting over this
        return False


# Performance profiles: a frame cap (DXVK and VKD3D-Proton cap it themselves; MangoHud too when
# it runs) and AMD FSR upscaling when a game runs full screen below the screen's resolution.
PROFILES = {
    "battery": {"fps": 30, "fsr": True},
    "balanced": {"fps": 60, "fsr": True},
    "quality": {"fps": 0, "fsr": False},
}


def perf_env(store: str, game_id: str) -> dict:
    env = {}
    prof = PROFILES.get(opt("perf") or "")  # "none" (a game set to No change) matches nothing
    cap = _fps_cap()
    if cap:  # the game's own frame cap wins over the profile's
        prof = dict(prof or {"fsr": False}, fps=cap)
    if prof:
        if prof["fps"]:
            env["DXVK_FRAME_RATE"] = str(prof["fps"])
            env["VKD3D_FRAME_RATE"] = str(prof["fps"])
        if prof["fsr"]:
            env["WINE_FULLSCREEN_FSR"] = "1"
    hud = []
    if opt("show_fps"):
        hud += ["fps_only=1"]
    if prof and prof["fps"]:
        hud += [f"fps_limit={prof['fps']}"]
    if opt("perf_log") and shutil.which("mangohud"):
        from . import perf
        hud += perf.hud_options(store, game_id, visible=bool(opt("mangohud") or opt("show_fps")))
    if hud:
        env["MANGOHUD_CONFIG"] = ",".join(hud)
    elif settings.get("hud_levels"):  # levels switched from quick access (hudlevels.py)
        from . import hudlevels
        env.update(hudlevels.env())
    if settings.get("shader_cache"):
        # One lasting cache folder per game: shaders compiled once stay compiled, also after a
        # reinstall or an update, so only the very first run stutters. (Steam ships ready-made
        # caches for its own games; for other stores this is the next best thing.)
        cache = os.path.join(str(CACHE_DIR / "shaders"), f"{store}_{game_id}")
        os.makedirs(cache, exist_ok=True)
        env.update({"DXVK_STATE_CACHE_PATH": cache, "VKD3D_SHADER_CACHE_PATH": cache,
                    "MESA_SHADER_CACHE_MAX_SIZE": "10G", "__GL_SHADER_DISK_CACHE_SIZE": "10737418240",
                    "__GL_SHADER_DISK_CACHE_SKIP_CLEANUP": "1"})
    if settings.get("shader_warmup"):
        from . import shaders
        env.update(shaders.record_env(store, game_id))
    return env


# Vulkan: DXVK and VKD3D (how Proton draws Windows games) need the GPU's Vulkan driver.
_VENDORS = {"0x8086": ("Intel", "intel", "vulkan-intel"),   # (name, ICD file word, pkgs.NAMES key)
            "0x1002": ("AMD", "radeon", "vulkan-amd"),
            "0x10de": ("NVIDIA", "nvidia", "vulkan-nvidia")}


def _vulkan_gpus() -> int:
    """How many GPUs Vulkan can use right now (-1: Vulkan itself is missing). Asked in a process
    of its own: asking loads the GPU's whole driver (with LLVM on AMD), which then never leaves
    Cornerplay's memory, and a driver that crashes would take Cornerplay with it."""
    import subprocess
    from .osinfo import python_argv
    try:
        out = subprocess.run(python_argv("cornerplay.vkcheck"), capture_output=True, text=True, timeout=15,
                             stdin=subprocess.DEVNULL).stdout
        return int(out.split()[-1])
    except (OSError, subprocess.SubprocessError, ValueError, IndexError):
        return 1  # could not ask: no warning about a driver that may well be fine


_vulkan_cache = None


def vulkan_problem() -> str:
    """"" when Vulkan has a GPU to draw with, else what is wrong and what to install."""
    global _vulkan_cache
    if WINDOWS:
        return ""  # games run natively on the driver; nothing to install, health.py reports the GPU
    if _vulkan_cache is not None:
        return _vulkan_cache
    import glob
    msg = ""
    if _vulkan_gpus() <= 0:
        # Name the driver for a GPU whose Vulkan driver is not installed (the one that is on).
        icds = " ".join(os.path.basename(p).lower() for d in ("/usr/share/vulkan/icd.d", "/etc/vulkan/icd.d",
                                                                 os.path.expanduser("~/.local/share/vulkan/icd.d"))
                        for p in glob.glob(os.path.join(d, "*.json"))
                        if not any(a in os.path.basename(p) for a in (".i686.", ".i386.")))  # 32-bit alone is not enough
        vendors = set()
        for f in glob.glob("/sys/class/drm/card*/device/vendor"):
            try:
                vendors.add(Path(f).read_text().strip())
            except OSError:
                pass
        missing = [_VENDORS[v] for v in sorted(vendors) if v in _VENDORS and _VENDORS[v][1] not in icds]
        from . import pkgs
        cmd = pkgs.install_command(missing[0][2]) if missing else ""
        fix = (f"Install the {missing[0][0]} Vulkan driver: {cmd}" if cmd
               else f"Install the {missing[0][0]} Vulkan driver." if missing
               else "Check that your GPU's Vulkan driver is installed and the GPU is switched on.")
        msg = "Vulkan has no GPU to draw with, so Windows games and the Battle.net app will crash. " + fix
    _vulkan_cache = msg
    return msg


def forget_vulkan_check():
    global _vulkan_cache
    _vulkan_cache = None


GAMESCOPE_MODES = ("fullscreen", "fsr")
FSR_SCALE = 2 / 3  # FSR "Quality": the game draws at two thirds of the screen's size


def _in_gamescope() -> bool:
    """Already inside gamescope (Steam Deck Game Mode, a gamescope session): no need to nest it."""
    return os.environ.get("XDG_CURRENT_DESKTOP", "").lower() == "gamescope" or bool(os.environ.get("GAMESCOPE_WAYLAND_DISPLAY"))


def gamescope_argv(mangoapp: bool = False) -> list:
    """`gamescope ... --` for the current game, or [] when it is off, missing, or already around us.
    fullscreen: the game gets a full-screen window at the screen's resolution (fixes games that
    pick the wrong size or fight the desktop over full screen); fsr: it draws at two thirds of
    that and gamescope upscales with AMD FSR."""
    mode = opt("gamescope") or ""
    if mode not in GAMESCOPE_MODES or _in_gamescope():
        return []
    exe = shutil.which("gamescope")
    if not exe:
        return []
    argv = [exe, "-f"]
    size = settings.get("screen_size") or []
    if len(size) == 2 and all(isinstance(v, int) and v > 0 for v in size):
        w, h = size
        argv += ["-W", str(w), "-H", str(h)]
        if mode == "fsr":
            argv += ["-w", str(int(w * FSR_SCALE) // 2 * 2), "-h", str(int(h * FSR_SCALE) // 2 * 2)]
        else:
            argv += ["-w", str(w), "-h", str(h)]
    if mode == "fsr":
        argv += ["-F", "fsr"]
    if opt("gamescope_hdr"):
        argv.append("--hdr-enabled")
    if mangoapp:
        argv.append("--mangoapp")
    return [*argv, "--"]


def _fps_cap() -> int:
    try:
        return max(0, int(opt("fps_cap") or 0))
    except (TypeError, ValueError):
        return 0


def _wants_hud() -> bool:
    return bool(opt("mangohud") or opt("show_fps") or (opt("perf_log") and shutil.which("mangohud"))
                or (settings.get("hud_levels") and shutil.which("mangohud"))
                or (PROFILES.get(opt("perf") or "") or {}).get("fps") or _fps_cap())


def extras(gamescope: bool = True) -> list:
    """Optional wrappers the user switched on in Settings, outermost first. Under gamescope the
    overlay is gamescope's own --mangoapp (MangoHud inside gamescope draws in the wrong place).
    gamescope=False for launchers that stay open (the Battle.net app). None on Windows: these
    are Linux tools."""
    if WINDOWS:
        return []
    out = gamescope_argv(mangoapp=_wants_hud() and bool(shutil.which("mangoapp"))) if gamescope else []
    if opt("gamemode") and shutil.which("gamemoderun"):
        out.append("gamemoderun")
    if _wants_hud() and "--mangoapp" not in out and shutil.which("mangohud"):
        out.append("mangohud")
    if opt("fast_cores"):  # Intel P-cores / AMD X3D V-Cache cores, inherited by all it starts (cores.py)
        from . import cores
        out = cores.argv() + out
    return out


def wrapper_argv(gamescope: bool = True) -> list:
    """argv prefix that runs a Windows executable ([] on Windows: it runs as it is)."""
    kind, path = compat()
    if kind == "native":
        return []
    if kind == "umu":
        from . import userns
        if userns.blocked() and not userns.allow():  # Ubuntu: asks for the password once
            raise StoreError("Ubuntu blocks Proton's game container, so Windows games would crash at start. "
                             "Allow it once in Tools > Health check (Allow), or in a terminal: " + userns.manual_command())
    return [*extras(gamescope), path]


def wrapper_string() -> str:
    """Same as wrapper_argv, as one shell-quoted string for --wrapper flags."""
    return shlex.join(wrapper_argv())

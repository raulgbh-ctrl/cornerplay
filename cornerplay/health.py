"""Health check: is everything a game needs in place? One row per check, with a fix.

Each row: {"id", "name", "ok": True/False/None (None = not needed here), "detail", "fix": {...}}
fix kinds: {"kind": "command", "command": "sudo apt-get install ..."}  (shown, copied; never run as root)
           {"kind": "action", "action": "<app slot name>", "arg": "...", "label": "..."}
"""
import os
import platform
import re
import sys
from pathlib import Path

from . import host, osinfo, pkgs, runner, storage
from .config import find_tool, settings
from .runner import StoreError


def _install(thing):
    """A fix that installs `thing` the way this distribution does it (pkgs.py), or none."""
    cmd = pkgs.install_command(thing)
    if osinfo.WINDOWS and cmd.startswith(("sudo", "flatpak")):
        cmd = ""  # a Linux package manager's command is no fix on Windows (its build brings WebEngine, PyYAML and SDL2 along)
    return {"kind": "command", "command": cmd} if cmd else {}


LAYER_DIRS = ("/usr/share/vulkan/implicit_layer.d", "/etc/vulkan/implicit_layer.d")


def mangohud_32bit_missing(layer_dirs=LAYER_DIRS) -> bool:
    """MangoHud is installed for 64-bit games but not for 32-bit ones (its x86 Vulkan layer)."""
    names = set()
    for d in layer_dirs:
        try:
            names.update(n.lower() for n in os.listdir(d))
        except OSError:
            pass
    return "mangohud.x86_64.json" in names and "mangohud.x86.json" not in names


# Controller makers whose pads need udev rules for raw access (Sony, Nintendo, 8BitDo, Valve,
# Microsoft over USB, Logitech, PowerA, Hori, Razer)
PAD_VENDORS = {"054C", "057E", "2DC8", "28DE", "045E", "046D", "20D6", "0F0D", "1532"}


def _controller_hidraws():
    """[(name, readable)] for the raw HID devices of plugged-in controllers."""
    out = []
    try:
        names = sorted(os.listdir("/sys/class/hidraw"))
    except OSError:
        return out
    for n in names:
        try:
            uevent = Path(f"/sys/class/hidraw/{n}/device/uevent").read_text()
        except OSError:
            continue
        hid_id = next((l.split("=", 1)[1] for l in uevent.splitlines() if l.startswith("HID_ID=")), "")
        parts = hid_id.split(":")
        vendor = parts[1][-4:].upper() if len(parts) > 2 else ""
        if vendor in PAD_VENDORS:
            name = next((l.split("=", 1)[1] for l in uevent.splitlines() if l.startswith("HID_NAME=")), n)
            out.append((name, os.access(f"/dev/{n}", os.R_OK | os.W_OK)))
    return out


# USB interfaces that only a gamepad driver (xpad) can read: Xbox 360 style (vendor class,
# subclass 0x5D, protocol 1) and Xbox One style (subclass 0x47, protocol 0xD0). 8BitDo's and
# many other makers' pads take this shape in their XInput mode.
XINPUT_IFACES = {("ff", "5d", "01"), ("ff", "47", "d0")}


def running_kernel_modules_missing(release=None, roots=("/usr/lib/modules", "/lib/modules")) -> bool:
    """The kernel was updated and the PC not restarted yet: the running kernel's modules were
    removed, so no driver that is not already loaded can load (a controller plugged in now gets none)."""
    if not sys.platform.startswith("linux") or host.IN_FLATPAK:
        return False
    release = release or platform.release()
    present = [r for r in roots if os.path.isdir(r)]
    return bool(present) and not any(os.path.isdir(os.path.join(r, release)) for r in present)


def driverless_pads(usb_root="/sys/bus/usb/devices") -> list:
    """Names of plugged-in USB controllers whose gamepad interface no driver has taken: games
    that read the kernel's controllers (most outside Steam Input) do not see them at all."""
    out = []
    try:
        entries = sorted(os.listdir(usb_root))
    except OSError:
        return out
    for e in entries:
        if ":" not in e:
            continue
        iface = Path(usb_root) / e
        try:
            shape = tuple((iface / f).read_text().strip().lower() for f in ("bInterfaceClass", "bInterfaceSubClass", "bInterfaceProtocol"))
        except OSError:
            continue
        if shape not in XINPUT_IFACES or (iface / "driver").exists():
            continue
        dev = iface.resolve().parent  # the entries are links; the device is the interface's parent folder
        try:
            name = (dev / "product").read_text().strip()
        except OSError:
            name = ""
        name = name or "A controller"
        if name not in out:
            out.append(name)
    return out


_RECEIVER = re.compile(r"idle|receiver|adapter|dongle|wireless|xbox acc", re.I)
_NOT_PAD = re.compile(r"keyboard|mouse|headset|audio|hmd", re.I)


def sleeping_receivers(base="/sys/bus/usb/devices") -> list:
    """Names of plugged-in wireless controller receivers whose pad is asleep or off: a pad
    maker's dongle with no joystick on it. 8BitDo's even turns into "8BitDo IDLE" then. A game
    started now does not see the pad, and most never look again when it wakes."""
    out = []
    try:
        entries = sorted(os.listdir(base))
    except OSError:
        return out
    for n in entries:
        dev = os.path.join(base, n)
        try:
            vendor = Path(dev, "idVendor").read_text().strip().upper()
            product = Path(dev, "product").read_text().strip()
        except OSError:
            continue
        if vendor not in WINDOWS_PAD_ONLY | {"045E"} or not _RECEIVER.search(product) or _NOT_PAD.search(product):
            continue
        if not any(d.startswith("js") for _root, dirs, _files in os.walk(dev) for d in dirs):
            out.append(product)
    return out


def pad_driver_problem() -> str:
    """The plugged-in controllers games cannot see (no driver took them), by name, or "" when none."""
    return ", ".join(driverless_pads())


# Pad makers whose devices are never keyboards or mice: a Windows PC that has one plugged in
# but that no program can read points at another app having taken it over.
WINDOWS_PAD_ONLY = {"054C", "057E", "2DC8", "28DE", "20D6", "0F0D"}


def _xinput_slots():
    """Windows: which of the four XInput slots hold a controller ([] when none, None when XInput
    itself is not there). Xbox pads, and every pad a driver (Steam Input, DS4Windows) shows as one."""
    import ctypes
    lib = None
    for dll in ("xinput1_4.dll", "xinput1_3.dll", "xinput9_1_0.dll"):
        try:
            lib = ctypes.WinDLL(dll)
            break
        except (OSError, AttributeError):
            continue
    if lib is None:
        return None

    class State(ctypes.Structure):  # XINPUT_STATE: the packet number, then the pad's 12 bytes
        _fields_ = [("packet", ctypes.c_uint32), ("pad", ctypes.c_byte * 12)]
    state = State()
    return [i for i in range(4) if lib.XInputGetState(i, ctypes.byref(state)) == 0]


def _windows_pad_devices():
    """Windows: the names of plugged-in PlayStation, Nintendo, 8BitDo, Valve... controllers, as
    the Plug and Play list has them (what the Linux check reads from /sys/class/hidraw)."""
    import subprocess
    try:
        r = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-Command",
                            "Get-PnpDevice -PresentOnly -Class HIDClass | ForEach-Object { $_.InstanceId + '|' + $_.FriendlyName }"],
                           capture_output=True, text=True, errors="replace", timeout=15, **osinfo.no_window())
    except (OSError, subprocess.TimeoutExpired):
        return []
    out = []
    for line in (r.stdout or "").splitlines():
        iid, _, name = line.partition("|")
        m = re.search(r"VID_([0-9A-F]{4})", iid.upper())
        if m and m.group(1) in WINDOWS_PAD_ONLY:
            out.append(name.strip() or "Controller")
    return out


def _windows_graphics(add):
    """Windows: the graphics card(s) with a driver, and whether Vulkan works on them. Games run
    on the driver directly, so there is no Vulkan package to install, as on Linux."""
    cards = osinfo.windows_gpus()
    if not cards:
        add("gpu", "Graphics card", False,
            "Windows has no driver for your graphics card (only the basic display adapter): games run very slowly",
            {"kind": "command", "command": "ms-settings:windowsupdate"})  # pasted into Win+R: Windows Update's driver page
        return
    names = ", ".join(f"{n} ({g:.0f} GB)" if g >= 1 else n for n, g in cards)
    vulkan = runner._vulkan_gpus()
    if vulkan == 0:
        add("gpu", "Graphics card", False, f"{names}: the driver is installed, but Vulkan finds no GPU to use. Update it",
            {"kind": "command", "command": "ms-settings:windowsupdate"})
    elif vulkan < 0:
        add("gpu", "Graphics card", True, f"{names} (no Vulkan driver: games that need Vulkan will not start)")
    else:
        add("gpu", "Graphics card", True, names)


def _windows_controllers(add, pads, gamepad_available):
    """Windows needs no udev rules or /dev/uinput: a controller is readable unless another program
    (DS4Windows, Steam Input, a game with exclusive access) has taken it."""
    slots = _xinput_slots() or []
    usable = max(len(pads or []), len(slots))
    seen = _windows_pad_devices()
    if usable:
        add("padperm", "Controller access", True, f"{usable} controller{'s' if usable != 1 else ''} ready")
    elif seen and gamepad_available:
        add("padperm", "Controller access", False,
            "Windows sees " + ", ".join(seen) + ", but nothing can read it. Close DS4Windows, Steam Input or "
            "whatever else holds it, then plug it in again")


# Seconds from Cornerplay starting to load to the window's first frame (set by __main__; None in
# the tray or before the window has drawn). Shown as the Start-up row.
STARTUP = {"first_frame": None}
SLOW_START = 6.0  # past this, the row says so


def startup_row(add):
    t = STARTUP.get("first_frame")
    if t is None:
        return
    slow = t > SLOW_START
    add("startup", "Start-up", not slow,
        f"Window ready {t:.1f} s after start" + (": slow. Run cornerplay with CORNERPLAY_DEBUG=1 to see where it goes" if slow else ""))


def checks(stores, gamepad_available=True, pads=None):
    rows = []

    def add(cid, name, ok, detail, fix=None):
        rows.append({"id": cid, "name": name, "ok": ok, "detail": detail, "fix": fix or {}})

    # Graphics: Vulkan with a GPU that is on (Windows: the card's driver, see _windows_graphics)
    gpus = runner._vulkan_gpus()
    vk = runner.vulkan_problem()
    if osinfo.WINDOWS:
        _windows_graphics(add)
    elif gpus > 0:
        add("vulkan", "Graphics (Vulkan)", True, f"{gpus} GPU{'s' if gpus > 1 else ''} ready for Windows games")
    else:
        cmd = vk.split("sudo ", 1)[1] if "sudo " in vk else ""
        add("vulkan", "Graphics (Vulkan)", False, vk.split(". Install")[0] + ".",
            {"kind": "command", "command": "sudo " + cmd} if cmd else {})

    # Flatpak: Proton runs 32-bit code and needs Flatpak's 32-bit runtime and graphics drivers.
    # Installed from Flathub they come along by themselves; from a .flatpak file they may not.
    if host.IN_FLATPAK:
        missing = [ext for ext, probe in (("org.freedesktop.Platform.Compat.i386", "/app/lib/i386-linux-gnu/ld-linux.so.2"),
                                          ("org.freedesktop.Platform.GL32.default", "/app/lib/i386-linux-gnu/GL/default/lib"))
                   if not os.path.exists(probe)]
        add("flatpak32", "32-bit support (Flatpak)", not missing,
            "Installed" if not missing else "Missing: Windows games and Battle.net will not start",
            {} if not missing else {"kind": "command", "command": "flatpak install --user flathub "
                                    + " ".join(f"{e}//{host.FLATPAK_BASE}" for e in missing)})

    # Proton runner (Windows runs games itself)
    if not osinfo.WINDOWS:
        try:
            kind, path = runner.compat()
            add("umu", "Proton runner (umu-launcher)", True, f"{os.path.basename(path)} found" + ("" if kind == "umu" else " (plain Wine)"))
        except StoreError as e:
            # Packaged on Arch; elsewhere a portable copy downloads like the store tools.
            add("umu", "Proton runner (umu-launcher)", False, str(e),
                _install("umu-launcher") or {"kind": "action", "action": "fetchBackends", "label": "Download"})

    # Ubuntu 23.10+: Proton's container needs an AppArmor profile to start (userns.py)
    from . import userns
    if not osinfo.WINDOWS and userns.restricted():
        ok = not userns.blocked()
        add("userns", "Proton game container (Ubuntu)", ok,
            "Allowed" if ok else "Blocked by Ubuntu: Windows games crash at start",
            {} if ok else {"kind": "action", "action": "allowUserns", "label": "Allow"})

    # Proton version
    if not osinfo.WINDOWS:
        versions = runner.proton_versions()
        add("proton", "Proton versions", bool(versions), f"{len(versions)} available" if versions else "None found",
            {} if versions else {"kind": "action", "action": "downloadGe", "label": "Get GE-Proton"})

    # MangoHud's 32-bit half: without it a 32-bit game (Mafia II, say) starts with no FPS counter
    # and the log fills with "libMangoHud_shim.so ... cannot be preloaded".
    if not host.IN_FLATPAK and mangohud_32bit_missing():
        wanted = bool(settings.get("mangohud") or settings.get("show_fps") or settings.get("perf_log"))
        add("mangohud32", "FPS counter in 32-bit games", False if wanted else None,
            "MangoHud's 32-bit part is missing, so older 32-bit games run without the counter", _install("mangohud32"))

    # Store tools
    for tool, store in (("legendary", "Epic"), ("gogdl", "GOG"), ("nile", "Amazon")):
        found = find_tool(tool)
        add(f"tool-{tool}", f"{store} tool ({tool})", bool(found), "Installed" if found else "Missing",
            {} if found else {"kind": "action", "action": "fetchBackends", "label": "Download"})

    # RetroArch, when there are ROM folders
    from .stores import retro
    if retro.rom_dirs():
        argv, folders = retro.retroarch()
        systems = sorted({sid for sid, _ in retro.scan()})
        no_core = [retro.SYSTEM_NAMES[s] for s in systems if argv and not retro.find_core(s, folders)]
        add("retroarch", "RetroArch (retro games)", bool(argv) and not no_core,
            ("Missing" if not argv else f"No core yet for: {', '.join(no_core)} (RetroArch > Online Updater > Core Downloader)"
             if no_core else f"Ready for {len(systems)} system{'s' if len(systems) != 1 else ''}"),
            {} if argv else _install("retroarch"))

    # Steam client
    steam = stores.get("steam")
    has_steam = bool(steam and steam.client())
    where = "" if osinfo.WINDOWS else pkgs.note("steam") if pkgs.install_command("steam").startswith("sudo") else ""
    add("steam", "Steam", has_steam, "Installed" if has_steam else "Not installed" + (f" (install it {where})" if where else ""),
        {} if has_steam else {"kind": "command", "command": "winget install --id Valve.Steam -e"} if osinfo.WINDOWS else _install("steam"))

    # Sign-ins
    for sid in ("steam", "epic", "gog", "amazon", "battlenet", "humble"):
        s = stores.get(sid)
        if not s:
            continue
        try:
            logged = s.logged_in()
        except Exception:
            logged = False
        add(f"signin-{sid}", f"{s.name} sign-in", logged if logged else None,
            "Connected" if logged else "Not connected (only needed if you use it)",
            {} if logged else {"kind": "action", "action": "loginBegin", "arg": sid, "label": "Sign in"})

    # Disk space where games go
    games_dir = str(settings.games_dir)
    probe = games_dir if os.path.isdir(games_dir) else os.path.expanduser("~")
    d = storage.drive(probe)
    if d:
        pct = d["free"] * 100 / max(1, d["total"])
        add("disk", "Space for games", pct >= 10,
            f"{storage.nice(d['free'])} free on {d['label']} ({pct:.0f}%)",
            {} if pct >= 10 else {"kind": "action", "action": "openStorage", "label": "Free up space"})

    # The drives game folders are on: Windows file systems and noexec break games (drives.py)
    from . import drives
    folders = [games_dir] + [x for x in settings.get("library_dirs") or [] if isinstance(x, str)]
    steam = stores.get("steam") if hasattr(stores, "get") else None
    try:
        folders += [str(x) for x in (steam.library_dirs() if steam else [])]
    except Exception:
        pass
    seen = set()
    for folder in folders:
        if not folder or not os.path.isdir(folder):
            continue
        j = drives.judge(folder)
        if not j or j["mount"] in seen:
            continue
        seen.add(j["mount"])
        add("drive:" + j["mount"], f"Game drive {j['label']}", j["ok"], j["detail"],
            {} if j["ok"] and not j["warn"] else {"kind": "action", "action": "openStorage", "label": "Storage"})

    # Snapshots before system updates (btrfs): a bad Mesa or kernel update can be undone (syschanges.py)
    from . import syschanges
    if drives.mount("/").get("fstype") == "btrfs":
        p = syschanges.protection()
        need = p.get("need") or ""
        add("snapshots", "Snapshots before system updates", p["ok"],
            f"Taken by {p['how']}" if p["ok"] else
            "None are taken: if an update breaks your games, there is nothing to go back to" if not need else
            f"{p['how']} is here, but nothing takes a snapshot when you update: install {need}",
            {} if p["ok"] or not need else {"kind": "command", "command": pkgs.install_command(need)})

    # Linux kernel settings that Proton games care about (Windows has none of them)
    if not osinfo.WINDOWS:
        # Open-file limit: esync (and Proton's fallbacks) open a file per waitable object; a low limit
        # makes some Windows games crash at start. Steam asks for 524288; systemd's default is that.
        try:
            import resource
            soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
            ok = hard == resource.RLIM_INFINITY or hard >= 524288
            add("nofile", "Open-file limit (Proton)", ok,
                f"{hard} files" if ok else f"Only {hard} open files allowed: some Windows games crash at start",
                {} if ok else {"kind": "command", "command": "echo 'DefaultLimitNOFILE=1024:524288' | sudo tee /etc/systemd/user.conf.d/90-cornerplay-nofile.conf "
                                       "/etc/systemd/system.conf.d/90-cornerplay-nofile.conf"})
        except (ImportError, ValueError, OSError):
            pass
        # Memory maps: a few big games (Hogwarts Legacy, CS2, Star Citizen) crash below about a million.
        try:
            maps = int(Path("/proc/sys/vm/max_map_count").read_text())
            add("maxmap", "Memory-map limit (big games)", maps >= 1048576, f"{maps}",
                {} if maps >= 1048576 else {"kind": "command", "command":
                    "echo 'vm.max_map_count = 2147483642' | sudo tee /etc/sysctl.d/80-cornerplay-games.conf && sudo sysctl --system"})
        except (OSError, ValueError):
            pass
        # Split locks: newer Intel CPUs let the kernel slow down a program doing split-lock memory
        # access on purpose; some games do, and stutter. SteamOS turns the slowdown off.
        try:
            has_sld = "split_lock_detect" in Path("/proc/cpuinfo").read_text()
            mitigate = Path("/proc/sys/kernel/split_lock_mitigate").read_text().strip()
            if has_sld:
                add("splitlock", "Split-lock slowdown (Intel)", mitigate == "0",
                    "Off, as on SteamOS" if mitigate == "0" else "On: games that do split locks are slowed on purpose",
                    {} if mitigate == "0" else {"kind": "command", "command":
                        "echo 'kernel.split_lock_mitigate = 0' | sudo tee /etc/sysctl.d/80-cornerplay-splitlock.conf && sudo sysctl --system"})
        except OSError:
            pass
    # Controllers: Steam Input and controller-as-keyboard need /dev/uinput; a plugged-in controller's
    # raw device (hidraw) needs the udev rules from Steam's steam-devices.
    if osinfo.WINDOWS:
        _windows_controllers(add, pads, gamepad_available)
    else:
        hidraws = _controller_hidraws()
        blocked = [n for n, ok in hidraws if not ok]
        uinput = os.access("/dev/uinput", os.W_OK)
        if hidraws or not uinput:
            ok = not blocked and uinput
            add("padperm", "Controller access", ok,
                (f"{len(hidraws)} controller(s) ready" if hidraws else "Ready") if ok
                else ("Not allowed to read: " + ", ".join(blocked)) if blocked else "Not allowed to use /dev/uinput",
                {} if ok else (_install("steam-devices") or {"kind": "command", "command":
                    "sudo curl -fsSL -o /etc/udev/rules.d/60-steam-input.rules https://raw.githubusercontent.com/ValveSoftware/steam-devices/master/60-steam-input.rules && sudo udevadm control --reload && sudo udevadm trigger"}))
        # A controller no driver took: after a kernel update without a restart, most often
        names = pad_driver_problem()
        if names and running_kernel_modules_missing():
            add("paddriver", "Controller driver", False,
                f"{names}: Linux was updated and the PC has not restarted since, so its controller driver "
                "cannot load. Games outside Steam Input do not see it until you restart",
                {"kind": "command", "command": "systemctl reboot"})
        elif names:
            add("paddriver", "Controller driver", False,
                f"{names}: no driver has taken it (xpad), so games outside Steam Input do not see it",
                {"kind": "command", "command": "sudo modprobe xpad"})

    # NTSYNC (Linux 6.14+): Windows games' synchronisation done in the kernel
    if not osinfo.WINDOWS and os.path.exists("/dev/ntsync"):
        nt_ok = runner.ntsync_ok()
        add("ntsync", "NTSYNC (smoother Windows games)", nt_ok,
            "On for Proton games" if nt_ok else "The kernel has it, but /dev/ntsync is not open to you",
            {} if nt_ok else {"kind": "command", "command": "echo 'KERNEL==\"ntsync\", MODE=\"0666\"' | sudo tee /etc/udev/rules.d/70-ntsync.rules && sudo udevadm trigger"})

    # Save backups read where games keep saves from a YAML manifest
    if settings.get("save_backups"):
        try:
            import yaml  # noqa: F401
            add("yaml", "Save backups", True, "Ready (save locations for 20,000+ games)")
        except ImportError:
            add("yaml", "Save backups", False, "Needs PyYAML to read where games keep their saves",
                _install("yaml"))

    # Built-in sign-in window, controllers
    from PySide6.QtCore import QLibraryInfo
    qml = Path(QLibraryInfo.path(QLibraryInfo.LibraryPath.QmlImportsPath))
    web = (qml / "QtWebEngine" / "qmldir").is_file()
    add("webengine", "Built-in sign-in window", web if web else None,
        "Available" if web else "Missing: sign-ins open your browser instead",
        {} if web else _install("webengine"))
    from . import sdl
    add("sdl", "Controller support (SDL2)", True if gamepad_available else False,
        "Ready" if gamepad_available else
        ("Being set up (downloading a private SDL2)" if sdl.can_fetch() else "SDL2 missing: controllers do nothing"),
        {} if gamepad_available or sdl.can_fetch() else _install("sdl2"))
    startup_row(add)
    return rows

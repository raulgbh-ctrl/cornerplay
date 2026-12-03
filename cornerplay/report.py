"""A problem report for one game, to paste into a bug report, a forum post or ProtonDB.

build() makes the text from what Cornerplay already knows (the game, its Proton log read by
logreader.py, its options, this PC); system_info() asks the PC. Nothing is sent anywhere: the
text goes to the clipboard and the person decides where it goes.

Kept out on purpose: the game's own environment variables' values (people keep tokens there;
only the names are listed), notes, sign-ins. Home folders and the user name are shortened.
"""
import os
import platform
import re
from pathlib import Path

from . import net

# Options that say how the game was started (the others are looks and bookkeeping).
OPTION_KEYS = ("proton", "platform", "gamescope", "gamescope_hdr", "mangohud", "gamemode", "fps_cap", "perf",
               "screen_mode", "screen_vrr", "lowlat", "cloud_saves")


def redact(text, home=None, user=None) -> str:
    """text without the home folder, the user name in paths, or secrets in URLs."""
    text = net.redact(text or "")
    home = str(home if home is not None else Path.home())
    user = user if user is not None else os.environ.get("USER") or os.path.basename(home)
    if home and home not in ("/", "~"):
        text = text.replace(home, "~")
    if user and len(user) > 2:  # /run/media/<user>/..., /home/<user>/... on another drive
        text = re.sub(r"(?<=/)" + re.escape(user) + r"(?=/|\b)", "<user>", text)
    return text


def _os_name() -> str:
    try:
        for line in Path("/etc/os-release").read_text().splitlines():
            if line.startswith("PRETTY_NAME="):
                return line.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    return platform.system()


def system_info(cards=None, hw=None) -> dict:
    """This PC in a few lines. cards: gpu.gpus(); hw: compat.system() (both can be handed in)."""
    if cards is None:
        from . import gpu
        cards = gpu.gpus()
    if hw is None:
        from . import compat
        hw = compat.system()
    return {
        "os": _os_name(), "kernel": platform.release(),
        "session": " / ".join(x for x in (os.environ.get("XDG_CURRENT_DESKTOP", ""),
                                          os.environ.get("XDG_SESSION_TYPE", "")) if x),
        "gpu": hw.get("gpu", ""), "vram": hw.get("vram", 0), "drivers": sorted({c.get("driver", "") for c in cards if c.get("driver")}),
        "cpu": hw.get("cpu", ""), "ram": hw.get("ram", 0),
    }


def _bullets(items, mono=True):
    return [f"- `{x}`" if mono else f"- {x}" for x in items]


def _pc_lines(system: dict) -> list:
    gpu = system.get("gpu") or "unknown"
    if system.get("vram"):
        gpu += f", {system['vram']} GB video memory"
    rows = [("System", system.get("os")), ("Kernel", system.get("kernel")), ("Session", system.get("session")),
            ("Graphics", gpu), ("Driver", ", ".join(system.get("drivers") or [])),
            ("Processor", system.get("cpu")), ("Memory", f"{system['ram']} GB" if system.get("ram") else "")]
    return [f"- {k}: {v}" for k, v in rows if v]


def runtime_info() -> dict:
    """How this Cornerplay runs: version of Python and Qt, the Qt platform, and whether it is a
    package or a checkout (the folder, with the home shortened by redact())."""
    import sys
    info = {"python": platform.python_version(), "where": str(Path(__file__).resolve().parent)}
    try:
        import PySide6
        from PySide6.QtCore import qVersion
        from PySide6.QtGui import QGuiApplication
        info["pyside"], info["qt"] = PySide6.__version__, qVersion()
        app = QGuiApplication.instance()
        info["platform"] = app.platformName() if app else ""
    except ImportError:
        pass
    info["frozen"] = bool(getattr(sys, "frozen", False))
    return info


def build_app(system: dict, rows: list, runtime: dict, version: str = "") -> str:
    """A report on Cornerplay itself, for a bug report: its version and runtime, this PC, and every
    Health check row (the ones that need fixing in full, the rest by name). rows: health.checks()."""
    lines = ["## Cornerplay report", ""]
    lines.append(f"- Cornerplay: {version or 'unknown'}" + (" (packaged build)" if runtime.get("frozen") else ""))
    lines.append(f"- Python {runtime.get('python', '?')}, PySide6 {runtime.get('pyside', '?')}, Qt {runtime.get('qt', '?')}"
                 + (f", platform {runtime['platform']}" if runtime.get("platform") else ""))
    if runtime.get("where"):
        lines.append(f"- Running from: {runtime['where']}")
    lines += ["", "### This PC", "", *_pc_lines(system), ""]
    bad = [r for r in rows if r.get("ok") is False]
    good = [r["name"] for r in rows if r.get("ok") is True]
    skipped = [r["name"] for r in rows if r.get("ok") is None]
    lines += ["### Health check", ""]
    if bad:
        lines.append(f"Needs fixing ({len(bad)}):")
        lines += [f"- {r['name']}: {r.get('detail', '')}".rstrip(": ") for r in bad]
    else:
        lines.append("Everything games need is in place.")
    if good:
        lines += ["", f"In place ({len(good)}): " + ", ".join(good)]
    if skipped:
        lines += ["", f"Not needed here ({len(skipped)}): " + ", ".join(skipped)]
    return redact("\n".join(lines).rstrip() + "\n")


def build(game: dict, log: dict, options: dict, system: dict, version: str = "") -> str:
    """game: {"title", "key", "store"}; log: logreader.read()'s answer (with "explain" kept) or {};
    options: the game's options; system: system_info()."""
    lines = [f"## {game.get('title') or game.get('key') or 'Game'} did not run well", ""]
    lines.append(f"- Game: {game.get('title', '')} (`{game.get('key', '')}`)")
    if version:
        lines.append(f"- Cornerplay: {version}")
    lines.append("")

    lines += ["### This PC", "", *_pc_lines(system), ""]

    shown = [(k, options[k]) for k in OPTION_KEYS if options.get(k) not in (None, "", False)]
    env_names = sorted(re.findall(r"(?:^|\s)([A-Za-z_][A-Za-z0-9_]*)=", str(options.get("env") or "")))
    if shown or env_names:
        lines += ["### How it was started", ""]
        lines += [f"- {k}: {v}" for k, v in shown]
        if env_names:
            lines.append("- Environment variables set (values left out): " + ", ".join(env_names))
        lines.append("")

    lines += ["### What the log says", ""]
    ex = (log or {}).get("explain") or {}
    crash = (log or {}).get("crash") or {}
    if ex:
        lines.append(f"**{ex.get('cause', '')}.** {ex.get('detail', '')}")
        if ex.get("line"):
            lines += ["", "```", ex["line"], "```"]
    elif not (crash or (log or {}).get("missing") or (log or {}).get("errors") or (log or {}).get("graphics")):
        lines.append("Nothing recognisable in the log." if log else "There is no Proton log for this game yet.")
    if crash.get("what"):
        where = f" in {crash['where']}" + (f" +0x{crash['offset']}" if crash.get("offset") else "") if crash.get("where") else ""
        lines += ["", f"Crashed: {crash['what']}{where}"]
    missing = [f"{m['dll']} (wanted by {m['by']})" for m in (log or {}).get("missing", [])]
    if missing:
        lines += ["", "Missing libraries:", *_bullets(missing, mono=False)]
    if (log or {}).get("errors"):
        lines += ["", "First errors:", *_bullets(log["errors"])]
    if (log or {}).get("graphics"):
        lines += ["", "Graphics:", *_bullets(log["graphics"])]
    if (log or {}).get("lines"):
        lines += ["", f"(read from a log of {log['lines']} line{'' if log['lines'] == 1 else 's'})"]
    return redact("\n".join(lines).rstrip() + "\n")

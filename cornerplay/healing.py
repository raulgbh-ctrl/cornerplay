"""Fix it for me: after a game closes right away, try the fixes that suit what went wrong, one at
a time, starting the game again after each, until one keeps it running.

Each step is tried on the game's own options as they were before the first step (so the step
that worked is the one kept, alone), except installs into the prefix, which stay. When nothing
works, the options go back to how they were. What worked (or did not) for which cause is kept in
heal_learned.json, so the steps that fixed that cause before are tried first next time.

ladder(found, opts, protons, store, learned) -> [step]; a step is
{"id", "kind": "winetricks" | "tweak" | "proton" | "repair", "value", "label"}.
"""
import re

from . import compat
from .config import DATA_DIR, read_json, write_json

LEARNED = DATA_DIR / "heal_learned.json"
OK_AFTER_S = 40       # still running this long after a start: the step worked
MAX_PROTONS = 3       # other Proton builds worth a start each
REPAIR_STORES = ("epic", "gog", "amazon")  # stores Cornerplay can check a game's files for

# Proton builds to try, by preference: (pattern on the option's value, label)
# (UMU-Proton is not offered: a game's own Proton option cannot pick it, "" means Settings' choice.)
_PROTON_PICKS = [(r"^GE-Proton$", "GE-Proton (latest)"), (r"(?i)cachyos", "Proton-CachyOS"),
                 (r"(?i)experimental", "Proton Experimental"), (r"(?i)/Proton \d", "Valve's Proton")]

# Tweaks (compat.TWEAKS ids) worth a try for each diagnosis (problems.py's "fix" and cause).
_TWEAKS_FOR = {
    "crash": ["nosync"],
    "proton": ["nosync"],
    "memory": ["laa"],
    "gpu": ["nosync", "hidenv"],
}


def can_heal(store, platform):
    """Cornerplay runs this game through its own Proton (Steam games run through Steam's)."""
    return store in ("epic", "gog", "amazon", "custom", "humble", "battlenet") and platform != "linux"


def _kind_of(found):
    cause = (found or {}).get("cause", "")
    if "memory" in cause:
        return "memory"
    if "graphics driver" in cause:
        return "gpu"
    return (found or {}).get("fix") or "crash"


def cause_key(found):
    """What the learned results are kept under: the diagnosis, in English (problems.py)."""
    return (found or {}).get("cause") or "It closed right away"


def _first(found):
    """The diagnosis's own fix, when Cornerplay can apply it by itself."""
    fix = (found or {}).get("fix", "")
    verb = {"vcrun": "vcrun2022", "dotnet": "dotnet48"}.get(fix) or (fix.split(":", 1)[1] if fix.startswith("winetricks:") else "")
    if verb and re.fullmatch(r"[a-z0-9_]+", verb):
        label = found.get("fixLabel") or {"vcrun2022": "Install Visual C++", "dotnet48": "Install .NET"}.get(verb, f"Install {verb}")
        return [{"id": "winetricks:" + verb, "kind": "winetricks", "value": verb, "label": label}]
    return []


def _protons(protons, current):
    out = []
    for pattern, label in _PROTON_PICKS:
        v = next((p["value"] for p in protons if re.search(pattern, p.get("value") or "")
                  and (p.get("value") or "") != current), None)
        if v is not None and all(s["value"] != v for s in out):
            out.append({"id": "proton:" + label, "kind": "proton", "value": v, "label": f"Run it with {label}"})
    return out[:MAX_PROTONS]


def ladder(found, opts, protons, store, learned=None, default_proton=""):
    """The steps to try for this diagnosis, best first. default_proton: Settings' Proton, which
    a game without one of its own runs with."""
    if (found or {}).get("fix") in ("native", "storage", "userns", "steam", "vulkan"):
        return []  # not something a different setting fixes: the problem box says what to do
    steps = _first(found)
    env = compat.parse_env((opts or {}).get("env", ""))
    for tid in _TWEAKS_FOR.get(_kind_of(found), ["nosync"]):
        t = next((x for x in compat.TWEAKS if x["id"] == tid), None)
        if t and t.get("env") and not all(env.get(k) == v for k, v in t["env"].items()):
            steps.append({"id": "tweak:" + tid, "kind": "tweak", "value": tid, "label": t["label"]})
    steps += _protons([p for p in protons or [] if p.get("value")], (opts or {}).get("proton") or default_proton or "")
    if store in REPAIR_STORES:
        steps.append({"id": "repair", "kind": "repair", "value": "", "label": "Check and repair the files"})
    # what fixed this cause before goes first; what never did goes last (the order above breaks ties)
    seen = (learned or {}).get(cause_key(found), {})

    def score(s):
        r = seen.get(s["id"], {})
        return -(r.get("ok", 0) * 2 - r.get("fail", 0) * 0.5)
    return sorted(steps, key=score)


def applied(opts, step):
    """The game's options with this one step on top (winetricks and repair change no option)."""
    out = {"proton": (opts or {}).get("proton"), "env": (opts or {}).get("env", "")}
    if step["kind"] == "proton":
        out["proton"] = step["value"]
    elif step["kind"] == "tweak":
        t = next(x for x in compat.TWEAKS if x["id"] == step["value"])
        env = compat.parse_env(out["env"] or "")
        env.update(t["env"])
        out["env"] = compat.env_string(env)
    return out


def load_learned():
    data = read_json(LEARNED, {})
    return data if isinstance(data, dict) else {}


def record(found, step_id, ok, path=None):
    """Remember that step_id fixed (or did not fix) this cause."""
    path = path or LEARNED
    data = read_json(path, {})
    if not isinstance(data, dict):
        data = {}
    r = data.setdefault(cause_key(found), {}).setdefault(step_id, {"ok": 0, "fail": 0})
    r["ok" if ok else "fail"] += 1
    write_json(path, data)
    return data

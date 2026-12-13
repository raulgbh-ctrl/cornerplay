"""The performance coach: a game's recorded sessions (perf.py) turned into a few plain suggestions,
each with one action, for its page.

advise(runs, opts, protons, default_proton, caps) -> [{"id", "title", "detail", "action"}], best first.
runs are perf.json's sessions, oldest first. An action is
{"kind": "option", "name": "fps_cap" | "proton", "value", "label"}, {"kind": "abtest", "value", "label"}
or {"kind": "storage", "label"}; tips without an action only say what to look at. caps are the
frame caps that suit the screen (framecaps.py); without them, a fixed list.
"""
import os
import statistics

CAPS = [30, 40, 45, 60, 72, 90, 120, 144]
HOT_GPU, HOT_CPU = 85, 95           # °C reached in the recent sessions
LOW_RATIO = 0.5                     # 1 % low under half the average: uneven
STUTTERS_PER_MIN = 2.0
SLOW_LOAD_S = 60
FASTER = 1.10                       # another Proton at least 10 % faster
RECENT = 3


def _cap_at_or_below(fps, caps=None):
    caps = sorted(caps or CAPS)
    under = [c for c in caps if c <= fps]
    return under[-1] if under else caps[0]


def _name(value):
    """How perf.py names a Proton option (the folder's name; "" is UMU-Proton)."""
    return os.path.basename((value or "").rstrip("/")) or "UMU-Proton"


def _value_of(name, protons):
    for p in protons or []:
        if _name(p.get("value")) == name:
            return p.get("value")
    return None


def advise(runs, opts=None, protons=None, default_proton="", caps=None):
    runs = [r for r in (runs or []) if r.get("avgFps")]
    if len(runs) < 2:
        return []
    opts = opts or {}
    recent = runs[-RECENT:]
    avg = statistics.fmean(r["avgFps"] for r in recent)
    low = statistics.fmean(r.get("low1", 0) for r in recent)
    per_min = statistics.fmean(r.get("stutters", 0) / max(1, r.get("minutes", 1)) for r in recent)
    gpu = max(r.get("gpuTemp", 0) for r in recent)
    cpu = max(r.get("cpuTemp", 0) for r in recent)
    cap = int(opts.get("fps_cap") or 0)
    tips = []

    # Another Proton version ran it clearly better, over two sessions or more each
    current = _name(opts.get("proton") or default_proton)
    by = {}
    for r in runs:
        by.setdefault(r.get("proton") or "default", []).append(r["avgFps"])
    if current in by:
        mine = statistics.fmean(by[current])
        best = max(((p, statistics.fmean(v)) for p, v in by.items() if p != current and len(v) >= 2),
                   key=lambda x: x[1], default=None)
        value = _value_of(best[0], protons) if best else None
        value = value or None  # "" (UMU-Proton) cannot be picked for one game
        if best and len(by[current]) >= 2 and best[1] >= mine * FASTER and value is not None:
            gain = round((best[1] / mine - 1) * 100)
            tips.append({"id": "proton", "title": f"{gain}% faster with {best[0]}",
                         "detail": f"Over your sessions it averaged {round(best[1])} fps with {best[0]}, "
                                   f"against {round(mine)} with {current}.",
                         "action": {"kind": "option", "name": "proton", "value": value, "label": f"Use {best[0]}"}})

    if gpu >= HOT_GPU or cpu >= HOT_CPU:
        part = f"GPU {gpu}°C" if gpu >= HOT_GPU else f"CPU {cpu}°C"
        target = _cap_at_or_below(avg * 0.9, caps)
        tips.append({"id": "hot", "title": f"It runs hot ({part})",
                     "detail": f"Capping it at {target} fps (it averages {round(avg)}) keeps the PC cooler and quieter, "
                               "with little difference to see.",
                     "action": None if cap and cap <= target else
                     {"kind": "option", "name": "fps_cap", "value": target, "label": f"Cap at {target} fps"}})

    uneven = low and avg and (low < avg * LOW_RATIO or per_min > STUTTERS_PER_MIN)
    if uneven:
        target = _cap_at_or_below((avg + low) / 2, caps)
        why = (f"about {per_min:.0f} stutters a minute" if per_min > STUTTERS_PER_MIN
               else f"its 1% low is {round(low)} fps against an average of {round(avg)}")
        action = None if (cap and cap <= target) or target >= avg else \
            {"kind": "option", "name": "fps_cap", "value": target, "label": f"Cap at {target} fps"}
        tips.append({"id": "uneven", "title": "The frame rate is uneven",
                     "detail": f"In your recent sessions {why}. A steady cap at {target} fps feels smoother than "
                               "a higher one that keeps dropping.", "action": action})
        if len(by) == 1:  # one Proton only: is another one better here?
            other = next((p["value"] for p in protons or [] if _name(p.get("value")) != current
                          and p.get("value") and _name(p.get("value")).startswith(("GE-Proton", "proton-cachyos", "Proton - Exp"))), None)
            if other is not None:
                tips.append({"id": "abtest", "title": "Compare with another Proton",
                             "detail": f"Every session so far ran on {current}. A short test on {_name(other)} "
                                       "shows whether it is the game or the Proton version.",
                             "action": {"kind": "abtest", "value": other, "label": f"Test {_name(other)}"}})

    # running hot and uneven: one cap, the steady one, does both (two caps on one page read as a contradiction)
    hot = next((t for t in tips if t["id"] == "hot"), None)
    steady = next((t for t in tips if t["id"] == "uneven" and t["action"]), None)
    if hot and steady:
        hot["action"] = None
        hot["detail"] = f"The steady cap below ({steady['action']['value']} fps) also keeps it cooler and quieter."

    loads = [r["load"] for r in recent if r.get("load")]
    if loads and statistics.fmean(loads) > SLOW_LOAD_S:
        tips.append({"id": "load", "title": f"Long loading (about {round(statistics.fmean(loads))} s)",
                     "detail": "Games load much faster from an SSD. Storage shows which drive it is on and can move it.",
                     "action": {"kind": "storage", "label": "Open Storage"}})
    return tips

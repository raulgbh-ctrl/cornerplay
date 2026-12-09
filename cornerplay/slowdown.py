"""A game that runs worse than it used to: when, by how much, and the likely reason.

perf.py keeps each recorded session's numbers (average fps, 1% low, the Proton it ran on and,
from now on, its setup: frame cap and performance profile). This compares a game's latest
sessions with the ones just before them. When every one of the latest is clearly slower or
choppier, it says since when, and what changed in between:
  - "proton": the game ran on another Proton version (going back is one option away);
  - "system": gaming packages were updated (syschanges.py: Mesa, the kernel, a driver...), so
    the changes dialog can undo one or point at the snapshot from before them;
  - "": neither, so most likely the game itself updated.

Sessions with another setup are never compared (a lower cap you chose is not a slowdown), and
one slow evening is not enough: every session since the change must be slower.

find(runs, changes_between=None) -> {} or {"pct", "lowPct", "before", "after", "since",
    "sessions", "cause", "fromProton", "toProton", "changes"}
"""
import statistics

DROP = 0.15          # the average fps at least 15 % lower...
MIN_FPS = 5          # ...and at least 5 fps lower (15 % of 30 fps is noise)
LOW_DROP = 0.25      # or the 1 % low at least 25 % lower: it stutters more
BEFORE = 3           # sessions to compare against
MIN_BEFORE, MIN_AFTER = 2, 2


def _same_setup(a, b):
    """Older sessions have no setup recorded: they compare with any."""
    return a.get("setup") is None or b.get("setup") is None or a.get("setup") == b.get("setup")


def _worse(r, avg, low):
    slower = r["avgFps"] <= avg * (1 - DROP) and avg - r["avgFps"] >= MIN_FPS
    choppier = bool(low) and r.get("low1", 0) <= low * (1 - LOW_DROP)
    return slower or choppier


def find(runs, changes_between=None):
    """runs: perf.json's sessions for one game, oldest first. changes_between(t0, t1): the
    syschanges groups updated between two times ([] when not given)."""
    runs = [r for r in (runs or []) if r.get("avgFps") and r.get("t")]
    best = {}
    # The earliest split where every session since is worse than the few before it: the
    # longest run of bad sessions, so "since" is when it started.
    for i in range(MIN_BEFORE, len(runs) - MIN_AFTER + 1):
        after = runs[i:]
        last = after[-1]
        if any(not _same_setup(r, last) for r in after):
            continue
        before = [r for r in runs[:i] if _same_setup(r, last)][-BEFORE:]
        if len(before) < MIN_BEFORE:
            continue
        avg = statistics.fmean(r["avgFps"] for r in before)
        low = statistics.fmean(r.get("low1", 0) for r in before)
        if not all(_worse(r, avg, low) for r in after):
            continue
        a_avg = statistics.fmean(r["avgFps"] for r in after)
        a_low = statistics.fmean(r.get("low1", 0) for r in after)
        best = {"before": round(avg), "after": round(a_avg),
                "pct": max(0, round((1 - a_avg / avg) * 100)),
                "lowPct": max(0, round((1 - a_low / low) * 100)) if low else 0,
                "since": after[0]["t"], "lastGood": before[-1]["t"], "sessions": len(after),
                "fromProton": before[-1].get("proton") or "default", "toProton": after[0].get("proton") or "default"}
        break
    if not best:
        return {}
    changes = list(changes_between(best["lastGood"], best["since"])) if changes_between else []
    best["changes"] = changes
    if best["fromProton"] != best["toProton"]:
        best["cause"] = "proton"
    elif changes:
        best["cause"] = "system"
    else:
        best["cause"] = ""
    return best


def setup_of(opts):
    """What a session's numbers depend on besides the PC: the cap and profile it ran with."""
    opts = opts or {}
    return f"cap={int(opts.get('fps_cap') or 0)};perf={opts.get('perf') or ''};scope={opts.get('gamescope') or ''}"

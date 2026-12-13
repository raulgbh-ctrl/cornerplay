"""Frame caps that suit the screen in front.

With VRR working (the screen follows the game's frame rate), a cap just under the top of the
screen's range keeps every frame inside it: no tearing, no waiting on V-Sync. The top cap is
NVIDIA Reflex's rule of thumb, refresh - refresh² / 3600 (144 -> 138, 165 -> 157, 240 -> 224,
320 -> 291). Lower caps are offered too, but only the ones inside the range.

Without VRR (the screen does not do it, or Adaptive-Sync is off in its own menu), a cap that
divides the refresh rate exactly keeps frames evenly spaced: on 320 Hz that is 160, 80, 64 or
40, not 60, which would show some frames for 5 refreshes and some for 6.

Where the screen is unknown (no Hyprland, Windows), the usual list is used.
"""
import sys
import time

DEFAULT = [30, 40, 45, 60, 90, 120]
COMMON = [30, 40, 45, 60, 72, 90, 120, 144, 165, 240]
MIN_CAP = 30
MAX_DIVISORS = 5
CACHE_S = 15  # screens rarely change; the options page and the coach ask often
_cache = (0.0, {})


def top_cap(high: float) -> int:
    return int(high - high * high / 3600)


def caps_for(refresh: float, vrr_range=None) -> list:
    """The caps worth offering, lowest first. vrr_range is (low, high) Hz when VRR works."""
    if vrr_range:
        low, high = vrr_range
        top = top_cap(min(high, refresh or high))
        # Low framerate compensation repeats frames below the range when its top is at least
        # twice its bottom, so caps under it still pace evenly there.
        floor = MIN_CAP if high >= 2 * low else low
        return sorted({c for c in COMMON if floor <= c < top} | {top})
    if refresh and refresh >= MIN_CAP:
        hz = round(refresh)
        exact = [hz // n for n in range(1, hz // MIN_CAP + 1) if hz % n == 0 and hz // n >= MIN_CAP]
        return sorted(exact[:MAX_DIVISORS])
    return list(DEFAULT)


def screen() -> dict:
    """The focused screen: {"name", "refresh", "vrr": (low, high) or None}, or {} when unknown."""
    global _cache
    if time.monotonic() - _cache[0] < CACHE_S:
        return _cache[1]
    found = _screen()
    _cache = (time.monotonic(), found)
    return found


def _screen() -> dict:
    if sys.platform == "win32":
        return {}
    from . import hypr
    try:
        if not hypr.running():
            return {}
        m = next((x for x in hypr.monitors() if x.get("focused")), None)
    except Exception:  # noqa: BLE001 - a missing or odd Hyprland must never break the options page
        return {}
    if not m:
        return {}
    rng = hypr.edid_refresh_range(m.get("name") or "")
    capable = hypr.vrr_capable(m)
    return {"name": m.get("name"), "refresh": float(m.get("refreshRate") or 0),
            "vrr": rng if rng and capable is not False else None}


def caps(current=None) -> list:
    """The caps for the focused screen, with the one already chosen kept in the list."""
    s = screen()
    out = caps_for(s.get("refresh") or 0, s.get("vrr")) if s else list(DEFAULT)
    try:
        cur = int(current or 0)
    except (TypeError, ValueError):
        cur = 0
    if cur > 0 and cur not in out:
        out = sorted(out + [cur])
    return out

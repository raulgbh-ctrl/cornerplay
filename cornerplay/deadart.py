"""Art links the server said do not exist, kept between runs.

Steam lists some art files (library_hero_2x.jpg and friends) that it does not have. Each one
was fetched again, and failed again, on every start. A link goes on this list only when the
server itself answered 404 or 410: a refused connection, a timeout or no network at all says
nothing about the file, so those never count (going offline must not blacklist the library).
Entries lapse after a week, as art does get uploaded later.

The list reaches QML as the deadArtUrls context property (ArtImage skips them at once, see
qml/deadart.js); the network layer reports new ones through note().
"""
import threading
import time

from .config import CACHE_DIR, read_json, write_json

PATH = CACHE_DIR / "dead-art.json"
TTL = 7 * 86400
LIMIT = 4000  # the newest are kept
GONE = (404, 410)
SAVE_AFTER = 5.0  # seconds: a first start notes dozens at once, one write is enough

_lock = threading.Lock()
_dead = None  # url -> when it was noted
_timer = None


def _loaded():
    global _dead
    if _dead is None:
        data = read_json(PATH, {})
        _dead = {str(u): float(t) for u, t in data.items() if isinstance(t, (int, float))} if isinstance(data, dict) else {}
    return _dead


def note(url, status, now=None) -> bool:
    """The server answered `status` for this art link. True when it was kept as dead."""
    url = str(url or "")
    if status not in GONE or not url.startswith(("http://", "https://")):
        return False
    with _lock:
        dead = _loaded()
        dead[url] = now if now is not None else time.time()
        if len(dead) > LIMIT:
            for old in sorted(dead, key=dead.get)[:len(dead) - LIMIT]:
                del dead[old]
        _schedule_save()
    return True


def check(url) -> bool:
    """An art link failed to load in the window: ask the server once, and note it when the
    server itself says it is gone (404/410). A refused connection, a timeout or no network
    leaves no status and is passed over. Runs on a worker, never on QML's image thread: Python
    there (it once hooked the image loader's network replies) could deadlock the window with
    the UI thread, each waiting for the lock the other held."""
    from .net import requests
    url = str(url or "")
    if not url.startswith(("http://", "https://")):
        return False
    try:
        r = requests.head(url, timeout=10, allow_redirects=True)
        status = r.status_code
        if status in (405, 501):  # no HEAD here: a GET answers the same question
            r = requests.get(url, timeout=10, stream=True)
            status = r.status_code
            r.close()
    except requests.RequestException:
        return False
    return note(url, status)


def urls(now=None) -> list:
    """The links still known to be dead (the lapsed ones are dropped)."""
    now = now if now is not None else time.time()
    with _lock:
        dead = _loaded()
        gone = [u for u, t in dead.items() if now - t > TTL]
        for u in gone:
            del dead[u]
        if gone:
            _schedule_save()
        return list(dead)


def _schedule_save():
    global _timer
    if _timer is None:
        _timer = threading.Timer(SAVE_AFTER, flush)
        _timer.daemon = True
        _timer.start()


def flush():
    """Write the list now (the debounced save, and at quit)."""
    global _timer
    with _lock:
        if _timer is not None:
            _timer.cancel()
            _timer = None
        snapshot = dict(_dead) if _dead is not None else None
    if snapshot is not None:
        try:
            write_json(PATH, snapshot)
        except OSError:
            pass  # a cache: losing it only costs a few repeat requests


def forget():
    """Start over (tests; Settings could offer it)."""
    global _dead, _timer
    with _lock:
        if _timer is not None:
            _timer.cancel()
            _timer = None
        _dead = {}
    try:
        PATH.unlink()
    except OSError:
        pass

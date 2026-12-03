"""What's new, once, after Cornerplay updated itself: the notes of every version since the one
last seen, from CHANGELOG.md (shipped inside the app). A fresh install shows nothing."""
import re
from pathlib import Path

from . import __version__
from .config import settings

FILE = Path(__file__).parent / "CHANGELOG.md"
HEAD = re.compile(r"^## (\d+(?:\.\d+)+)(?: \(([^)]*)\))?\s*$", re.M)


def _ver(v):
    try:
        return tuple(int(x) for x in v.split("."))
    except ValueError:
        return ()


def sections(text):
    """[{version, date, notes}] for every released version, newest first (Unreleased skipped)."""
    heads = list(HEAD.finditer(text))
    out = []
    for i, m in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(text)
        nxt = text.find("\n## ", m.end())  # an Unreleased (or other) heading also ends a section
        if 0 <= nxt < end:
            end = nxt
        out.append({"version": m.group(1), "date": m.group(2) or "", "notes": text[m.end():end].strip()})
    return out


def since(seen, current, text):
    """Versions after seen, up to current, newest first."""
    lo, hi = _ver(seen), _ver(current)
    return [s for s in sections(text) if lo < _ver(s["version"]) <= hi]


def pending(current=__version__):
    """What to show now ([] for nothing). The first run only remembers this version."""
    seen = settings.get("seen_version") or ""
    if not seen:
        settings.set("seen_version", current)
        return []
    if _ver(seen) >= _ver(current):
        return []
    try:
        text = FILE.read_text(encoding="utf-8")
    except OSError:
        return []
    return since(seen, current, text)


def mark_seen(current=__version__):
    settings.set("seen_version", current)

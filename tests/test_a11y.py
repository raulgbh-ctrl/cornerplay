"""A screen reader can see the window: the game cards, the sidebar and the buttons are in Qt's
accessible tree, each with a name (tools/a11y_audit.py walks it in the demo window)."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_the_window_is_readable_by_a_screen_reader():
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    r = subprocess.run([sys.executable, str(ROOT / "tools/a11y_audit.py"), "3"], capture_output=True, text=True,
                       timeout=120, env=env, cwd=ROOT)
    lines = [ln for ln in r.stdout.splitlines() if ln.startswith("{")]
    assert lines, r.stdout + r.stderr
    out = json.loads(lines[-1])
    roles = out["roles"]
    assert roles.get("ListItem", 0) >= 5, f"the game cards are not in the accessible tree: {roles}"
    assert out["named_cards"] and all(out["named_cards"]), "a game card has no name"
    assert roles.get("Button", 0) >= 30, f"the sidebar and buttons are missing: {roles}"
    assert out["unnamed"] == [], f"controls a screen reader cannot name: {out['unnamed']}"

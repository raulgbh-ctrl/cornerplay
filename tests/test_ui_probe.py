"""The demo window, driven: the A to Z strip and the Slate look (tools/ui_probe.py)."""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_a_to_z_strip_and_slate_in_the_window(tmp_path):
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen", XDG_RUNTIME_DIR=str(tmp_path))  # its own single-instance socket
    r = subprocess.run([sys.executable, str(ROOT / "tools/ui_probe.py")], capture_output=True, text=True,
                       timeout=120, env=env, cwd=ROOT)
    lines = [ln for ln in r.stdout.splitlines() if ln.startswith("{")]
    assert lines, r.stdout[-2000:] + r.stderr[-2000:]
    out = json.loads(lines[-1])
    assert out["available"], "sorted by name, past the threshold: the strip is there"
    assert out["letters"] == sorted(out["letters"]) and "H" in out["letters"], out["letters"]
    assert out["room"] == 24, "the covers leave the strip its lane"
    assert out["after_jump"] == "H" and out["jumped_title"].startswith("H"), out
    assert out["hidden_small"], "a small library has no strip"
    assert out["slate"] and out["rail"], "Slate: the icon rail"
    assert out["hidden"] == ["installed"], "Sidebar: the eye hides the entry, and it is saved"
    assert out["order"] and out["order"].index("gog") < out["order"].index("epic"), "Sidebar: the arrow moves the store up"
    # Built on first use, so they cost nothing at start-up; and each opens when asked
    assert out["lazy_before"] == [], "the game's page, the store and mods are not built before they are opened"
    assert out["detail_open"] and out["store_open"] and out["mods_open"], out
    assert not out["prefs_before"] and out["prefs_open"], "Settings is built when first opened"
    assert out["prefs_query"] == "controller", "Settings' search reaches the rows (Row2, Toggle)"
    assert out["warnings"] == [], "\n".join(out["warnings"])

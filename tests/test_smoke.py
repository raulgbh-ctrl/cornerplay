"""The window opens and every lazily built dialog can be opened (the same as `--smoke-test`, which
CI ran only on Windows): Settings' tabs, a game's options, then each dialog Main.qml builds on
first use (smokeLazy). A typo in one of those would otherwise show only when a person clicks it."""
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_every_lazy_dialog_opens():
    env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
    r = subprocess.run([sys.executable, "-m", "cornerplay", "--smoke-test"], capture_output=True, text=True,
                       timeout=180, env=env, cwd=ROOT)
    out = r.stdout + r.stderr
    assert "smoke test: ok" in r.stdout, out[-3000:]
    lazy = re.findall(r"smoke step \d+ lazy (\w+) (true|false)", r.stdout)
    assert len(lazy) >= 7, f"the lazy-dialog steps did not run: {r.stdout[-800:]}"
    closed = [name for name, shown in lazy if shown != "true"]
    assert not closed, f"these dialogs did not open: {closed}"

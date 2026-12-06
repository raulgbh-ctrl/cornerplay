"""What a screen reader sees: open the demo window (off screen), turn Qt's accessibility on, walk
the accessible tree and print a JSON summary: how many items of each role, and which controls
that can be pressed or typed in have no name.

    QT_QPA_PLATFORM=offscreen python3 tools/a11y_audit.py [seconds to wait before looking, default 3.5]

tests/test_a11y.py runs it. The game cards (ListItem), the sidebar (Button) and the buttons must
all be there, and none may be unnamed."""
import collections
import json
import atexit
import os
import shutil
import sys
import tempfile
from pathlib import Path

os.environ["QT_QPA_PLATFORM"] = "offscreen"  # never on your screen, whatever the session sets (wayland;xcb)
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
wait_ms = int(float(sys.argv[1]) * 1000) if len(sys.argv) > 1 else 3500
sys.argv = ["cornerplay", "--demo"]
# A throwaway config and data folder: the demo's settings changes never reach your own
# (~/.config/cornerplay). Removed when the tool ends.
_SANDBOX = tempfile.mkdtemp(prefix="cornerplay-tool-")
atexit.register(shutil.rmtree, _SANDBOX, True)
os.environ["XDG_CONFIG_HOME"] = os.path.join(_SANDBOX, "config")
os.environ["XDG_DATA_HOME"] = os.path.join(_SANDBOX, "data")

from PySide6.QtCore import QTimer  # noqa: E402
from PySide6.QtGui import QAccessible  # noqa: E402
from PySide6.QtWidgets import QApplication  # noqa: E402

import cornerplay.__main__ as cp_main  # noqa: E402

Role = QAccessible.Role
ROLE_NAMES = {getattr(Role, n): n for n in dir(Role) if isinstance(getattr(Role, n, None), Role)}
# Roles a person presses or types in: each needs a name to be usable by ear.
NEEDS_NAME = {"Button", "CheckBox", "RadioButton", "ComboBox", "EditableText", "Slider", "ListItem", "PageTab",
              "MenuItem", "Link", "SpinBox", "Dial"}


def audit(iface, out, depth=0):
    if depth > 80:
        return
    role = ROLE_NAMES.get(iface.role(), str(iface.role()))
    state = iface.state()
    out["roles"][role] += 1
    if role in NEEDS_NAME and not state.invisible and not state.offscreen:
        out["pressable"] += 1
        if not (iface.text(QAccessible.Text.Name) or "").strip():
            obj = iface.object()
            out["unnamed"].append({"role": role, "class": obj.metaObject().className() if obj else "?"})
    elif role == "ListItem":
        out["pressable"] += 1
    if role == "ListItem" and (iface.text(QAccessible.Text.Name) or "").strip():
        out["named_cards"].append(iface.text(QAccessible.Text.Name))
    for i in range(iface.childCount()):
        child = iface.child(i)
        if child:
            audit(child, out, depth + 1)


def run():
    QAccessible.setActive(True)
    app = QApplication.instance()
    out = {"roles": collections.Counter(), "pressable": 0, "unnamed": [], "named_cards": []}
    for window in app.topLevelWindows():
        iface = QAccessible.queryAccessibleInterface(window)
        if iface:
            audit(iface, out)
    out["roles"] = dict(out["roles"])
    out["named_cards"] = out["named_cards"][:5]
    print(json.dumps(out))
    app.quit()


real_exec = QApplication.exec
QApplication.exec = staticmethod(lambda *a, **k: (QTimer.singleShot(wait_ms, run), real_exec(*a, **k))[1])
sys.exit(cp_main.main())

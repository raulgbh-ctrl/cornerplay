#!/bin/sh
# Refresh the translation files after interface text changed, then compile them:
#   cornerplay/i18n/update.sh          (needs Qt's lupdate and lrelease: qt6-tools on Arch)
# Translate with Qt Linguist (linguist cornerplay/i18n/cornerplay_<lang>.ts) or any .ts editor.
# A new language: copy cornerplay_ro.ts to cornerplay_<lang>.ts, set language="<lang>" in it,
# translate, and add the language to LANGUAGES in cornerplay/config.py.
set -eu
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(dirname "$DIR")
# Qt 6's lupdate: Qt 5's (often first on PATH, from qt5-tools) cannot read Python, and with
# -no-obsolete it would drop every translation of app.py's text.
BIN=""
for d in /usr/lib/qt6/bin /usr/lib64/qt6/bin "$(dirname "$(command -v lupdate 2>/dev/null || echo /x/lupdate)")"; do
    if [ -x "$d/lupdate" ] && "$d/lupdate" -version 2>/dev/null | grep -q "version 6\."; then BIN=$d; break; fi
done
[ -n "$BIN" ] || { echo "Needs Qt 6's lupdate and lrelease (qt6-tools on Arch, qt6-l10n-tools on Debian/Ubuntu)" >&2; exit 1; }
for ts in "$DIR"/cornerplay_*.ts; do
    "$BIN/lupdate" -silent -no-obsolete "$SRC"/qml/*.qml "$SRC"/app.py "$SRC"/appcore.py "$SRC"/appparts/*.py "$SRC"/toastsi18n.py -ts "$ts"
    "$BIN/lrelease" -silent -nounfinished "$ts" -qm "${ts%.ts}.qm"
done
echo "Updated: $(ls "$DIR"/*.qm | xargs -n1 basename | tr '\n' ' ')"

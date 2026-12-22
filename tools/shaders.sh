#!/bin/sh
# Compiles cornerplay/qml/shaders/*.frag to the .qsb files the app loads. Run it after editing one.
# Version 64: they also load on the oldest Qt Cornerplay supports (6.6).
TOOLS=$(cd "$(dirname "$0")" && pwd)
cd "$TOOLS/../cornerplay/qml/shaders" || exit 1
for f in *.frag; do
    [ "$f" = stage.frag ] && continue   # one for each world: below
    "${QSB:-/usr/lib/qt6/bin/qsb}" --qsbversion 64 --glsl "100 es,120,150,300 es,330" --hlsl 50 --msl 12 -o "$f.qsb" "$f" || exit 1
done
exec python3 "$TOOLS/stage_worlds.py"

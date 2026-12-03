#!/bin/sh
# Release Cornerplay X.Y.Z from main, start to finish:
#   tools/release.sh 0.30.0            (asks once before anything leaves this PC)
#   tools/release.sh 0.30.0 --yes      (no question)
#
#  1. checks: on main, nothing uncommitted, level with GitHub, tests pass, notes in cornerplay/CHANGELOG.md
#  2. version in cornerplay/__init__.py and site/index.html; Unreleased becomes "X.Y.Z (date)"
#  3. commit "X.Y.Z", tag vX.Y.Z, push both (with gh's login: git needs none of its own)
#  4. Linux .run built and signed (tools/sign-release.sh), checked with the updater's own code
#  5. waits for CI on the tagged commit, fetches its Windows installer, signs that
#  6. GitHub release with the notes and all eight files, marked latest
#  7. packaging/aur: the tag's tarball checksum, .SRCINFO, commit "AUR: X.Y.Z", push
# Stops at the first failure. Up to step 3 nothing has left the PC; after it, run the rest
# by hand from where it stopped (each step prints what it does).
set -eu
cd "$(dirname "$0")/.."
V=${1:?usage: tools/release.sh X.Y.Z [--yes]}
YES=${2:-}
echo "$V" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Not a version: $V" >&2; exit 1; }
REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner)
PY=${PYTHON:-python3}
gitgh() { git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"; }
say() { printf '\n==> %s\n' "$*"; }

say "Checks"
[ "$(git branch --show-current)" = main ] || { echo "Not on main" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Uncommitted changes" >&2; exit 1; }
git rev-parse -q --verify "refs/tags/v$V" >/dev/null && { echo "v$V exists already" >&2; exit 1; }
gitgh fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main is not level with origin/main" >&2; exit 1; }
NOTES=$(mktemp); trap 'rm -f "$NOTES"' EXIT
awk '/^## Unreleased/{on=1; next} /^## /{if(on) exit} on' cornerplay/CHANGELOG.md | sed '/./,$!d' > "$NOTES"
[ -s "$NOTES" ] || { echo "cornerplay/CHANGELOG.md has nothing under ## Unreleased" >&2; exit 1; }
$PY -m pytest -q -p no:cacheprovider || { echo "Tests failed" >&2; exit 1; }
echo; cat "$NOTES"
if [ "$YES" != --yes ]; then
    printf '\nRelease %s with these notes, to everyone? [y/N] ' "$V"; read -r ok
    [ "$ok" = y ] || [ "$ok" = Y ] || exit 1
fi

say "Version $V"
sed -i "s/^__version__ = \".*\"/__version__ = \"$V\"/" cornerplay/__init__.py
sed -i "s/<span id=\"ver\">Version [0-9.]*<\/span>/<span id=\"ver\">Version $V<\/span>/" site/index.html
sed -i "s/^## Unreleased$/## Unreleased\n\n## $V ($(date +%F))/" cornerplay/CHANGELOG.md
git commit -q -am "$V"
git tag -a "v$V" -m "Cornerplay $V"
gitgh push -q origin main "v$V"
SHA=$(git rev-parse HEAD)

say "Linux installer"
sh make-installer.sh
tools/sign-release.sh "dist/cornerplay-$V.run" dist/cornerplay.run

say "Windows installer (CI on ${SHA%"${SHA#???????}"})"
WIN=$(mktemp -d)
RUN=""
for _ in $(seq 60); do
    RUN=$(gh run list --workflow ci.yml --commit "$SHA" --limit 1 --json databaseId -q '.[0].databaseId' 2>/dev/null || true)
    [ -n "$RUN" ] && break; sleep 10
done
[ -n "$RUN" ] || { echo "No CI run for $SHA" >&2; exit 1; }
gh run watch "$RUN" --exit-status >/dev/null || { echo "CI failed: gh run view $RUN" >&2; exit 1; }
gh run download "$RUN" -n cornerplay-windows -D "$WIN"
[ -f "$WIN/cornerplay-$V-windows-setup.exe" ] || { echo "CI made no cornerplay-$V-windows-setup.exe" >&2; exit 1; }
cp "$WIN/cornerplay-$V-windows-setup.exe" "$WIN/cornerplay-windows-setup.exe"
tools/sign-release.sh "$WIN/cornerplay-$V-windows-setup.exe" "$WIN/cornerplay-windows-setup.exe"

say "Signatures, checked the way the updater checks them"
$PY - "$V" "$WIN" <<'EOF'
import sys
from cornerplay import updates
v, win = sys.argv[1], sys.argv[2]
files = [f"dist/cornerplay-{v}.run", "dist/cornerplay.run",
         f"{win}/cornerplay-{v}-windows-setup.exe", f"{win}/cornerplay-windows-setup.exe"]
bad = [f for f in files if not updates.verify_signature(f, f + ".sig")]
sys.exit(f"Signature does not verify: {bad}" if bad else 0)
EOF

say "GitHub release"
gh release create "v$V" --verify-tag --latest --title "Cornerplay $V" --notes-file "$NOTES" \
    "dist/cornerplay-$V.run" "dist/cornerplay-$V.run.sig" dist/cornerplay.run dist/cornerplay.run.sig \
    "$WIN/cornerplay-$V-windows-setup.exe" "$WIN/cornerplay-$V-windows-setup.exe.sig" \
    "$WIN/cornerplay-windows-setup.exe" "$WIN/cornerplay-windows-setup.exe.sig"
rm -rf "$WIN"

say "AUR"
TAR=$(mktemp -d)
curl -sSfL -o "$TAR/src.tar.gz" "https://github.com/$REPO/archive/refs/tags/v$V.tar.gz"
SUM=$(sha256sum "$TAR/src.tar.gz" | cut -d' ' -f1); rm -rf "$TAR"
sed -i "s/^pkgver=.*/pkgver=$V/; s/^pkgrel=.*/pkgrel=1/; s/^sha256sums=.*/sha256sums=('$SUM')/" packaging/aur/PKGBUILD
if command -v makepkg >/dev/null; then
    (cd packaging/aur && makepkg --printsrcinfo > .SRCINFO)
else
    sed -i "s/pkgver = .*/pkgver = $V/; s/pkgrel = .*/pkgrel = 1/; s/[0-9.]*\.tar\.gz/$V.tar.gz/g; s/sha256sums = .*/sha256sums = $SUM/" packaging/aur/.SRCINFO
fi
git commit -q -m "AUR: $V" packaging/aur/PKGBUILD packaging/aur/.SRCINFO
gitgh push -q origin main

say "Released $V: https://github.com/$REPO/releases/tag/v$V"

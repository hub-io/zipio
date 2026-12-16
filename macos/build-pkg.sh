#!/bin/bash
set -euo pipefail

VERSION="${1:-1.0.0}"
OUT="${2:-build}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$(mkdir -p "$OUT" && cd "$OUT" && pwd)"
WORK="$OUT/pkg-root"
SCRIPTS="$OUT/pkg-scripts"
IDENTIFIER="sk.hubio.zipsheslom"

"$ROOT/build.sh" "$VERSION" "$OUT"
rm -rf "$WORK" "$SCRIPTS"
mkdir -p "$WORK/Applications" "$SCRIPTS"
ditto "$OUT/ZIPio.app" "$WORK/Applications/ZIPio.app"
cp "$ROOT/pkg-scripts/postinstall" "$SCRIPTS/postinstall"
chmod 755 "$SCRIPTS/postinstall"

pkgbuild \
  --root "$WORK" \
  --scripts "$SCRIPTS" \
  --identifier "$IDENTIFIER" \
  --version "$VERSION" \
  --install-location / \
  "$OUT/ZIPio.pkg"
rm -rf "$WORK" "$SCRIPTS"
echo "Built: $OUT/ZIPio.pkg"

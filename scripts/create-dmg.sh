#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${TAPIRS_VERSION:-0.1.0}"
DMG_ROOT="$ROOT_DIR/.build/dmg-root"
DMG_PATH="$ROOT_DIR/.build/Tapirs-$VERSION.dmg"

./scripts/build-app.sh

rm -rf "$DMG_ROOT"
mkdir -p "$DMG_ROOT"
cp -R "$ROOT_DIR/.build/Tapirs.app" "$DMG_ROOT/Tapirs.app"
ln -s /Applications "$DMG_ROOT/Applications"

rm -f "$DMG_PATH"
/usr/bin/hdiutil create \
  -volname "Tapirs" \
  -srcfolder "$DMG_ROOT" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "$DMG_PATH"

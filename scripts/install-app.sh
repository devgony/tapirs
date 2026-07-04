#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Tapirs.app"
TARGET_DIR="${1:-/Applications}"
TARGET_APP="$TARGET_DIR/$APP_NAME"
TMP_APP="$TARGET_DIR/.Tapirs.app.installing.$$"
EXPECTED_BUNDLE_ID="dev.hyx.tapirs"

"$ROOT_DIR/scripts/build-app.sh" >/dev/null

SOURCE_APP="$ROOT_DIR/.build/$APP_NAME"

if [[ ! -d "$SOURCE_APP" ]]; then
  echo "Built app not found: $SOURCE_APP" >&2
  exit 1
fi

if [[ -e "$TARGET_APP" ]]; then
  existing_bundle_id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$TARGET_APP/Contents/Info.plist" 2>/dev/null || true)

  if [[ "$existing_bundle_id" != "$EXPECTED_BUNDLE_ID" ]]; then
    echo "Refusing to replace $TARGET_APP; bundle id is '$existing_bundle_id'." >&2
    exit 1
  fi
fi

/bin/rm -rf "$TMP_APP"
/usr/bin/ditto "$SOURCE_APP" "$TMP_APP"

if [[ -e "$TARGET_APP" ]]; then
  /bin/rm -rf "$TARGET_APP"
fi

/bin/mv "$TMP_APP" "$TARGET_APP"
/usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true

echo "$TARGET_APP"

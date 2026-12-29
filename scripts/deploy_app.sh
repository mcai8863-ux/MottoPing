#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILT_APP="$ROOT_DIR/.build/xcode/Build/Products/Release/MottoPing.app"
INSTALLED_APP="/Applications/MottoPing.app"

"$ROOT_DIR/scripts/build_app.sh"

# Update the existing bundle in place so deployment never requires recursively
# deleting an application directory.
mkdir -p "$INSTALLED_APP"
ditto "$BUILT_APP" "$INSTALLED_APP"
xattr -cr "$INSTALLED_APP"
codesign --force --deep --sign - "$INSTALLED_APP" >/dev/null

pkill -x MottoPing 2>/dev/null || true
open -n "$INSTALLED_APP"

echo "$INSTALLED_APP"

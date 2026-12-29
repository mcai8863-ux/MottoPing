#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MottoPing"
DERIVED_DATA_DIR="$ROOT_DIR/.build/xcode"
APP_DIR="$DERIVED_DATA_DIR/Build/Products/Release/$APP_NAME.app"

cd "$ROOT_DIR"
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.build/swiftpm-module-cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
mkdir -p "$SWIFTPM_MODULECACHE_OVERRIDE"

xcodebuild \
  -project "$ROOT_DIR/Mobile/MottoPingMobile.xcodeproj" \
  -scheme MottoPingMac \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  build

xattr -cr "$APP_DIR"
codesign --force --deep --sign - "$APP_DIR" >/dev/null
echo "$APP_DIR"

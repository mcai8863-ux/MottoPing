#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [[ "$(xcode-select -p 2>/dev/null || true)" == "/Library/Developer/CommandLineTools" ]]; then
  echo "需要先安装并选择完整版 Xcode。" >&2
  echo "安装后运行：sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "未找到 XcodeGen。可运行：brew install xcodegen" >&2
  exit 1
fi

cd "$SCRIPT_DIR"
xcodegen generate
echo "$SCRIPT_DIR/MottoPingMobile.xcodeproj"

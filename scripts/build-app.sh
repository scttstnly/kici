#!/usr/bin/env bash
# Build kici.app (arm64) on the Mac: SwiftPM release build + bundle + ad-hoc sign.
# Set SIGN_IDENTITY to a Developer ID / Apple Development identity for standard signing.
set -euo pipefail
cd "$(dirname "$0")/.."
XCODE_DEV=/Applications/Xcode.app/Contents/Developer
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d "$XCODE_DEV" ]; then export DEVELOPER_DIR="$XCODE_DEV"; fi

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/kici"
APP=build/kici.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/kici"
cp -R Resources/Sprites "$APP/Contents/Resources/Sprites"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime "$APP"
codesign --verify --strict "$APP"
echo "built $(pwd)/$APP"

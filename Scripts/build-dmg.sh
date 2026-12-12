#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "Generating Xcode project..."
xcodegen generate

echo "Building Universal Release binary (arm64 + x86_64)..."
xcodebuild \
  -project Daymark.xcodeproj \
  -scheme Daymark \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath ./DerivedData \
  clean build

APP_PATH="$ROOT_DIR/DerivedData/Build/Products/Release/Daymark.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: Daymark.app not found at $APP_PATH"
  exit 1
fi

echo "Cleaning hidden Finder metadata and verifying code signature..."
find "$APP_PATH" -name '.DS_Store' -delete
codesign --force --deep --sign - --entitlements "$ROOT_DIR/Daymark/App/Daymark.entitlements" "$APP_PATH"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
codesign -d --entitlements - "$APP_PATH" | grep -q "com.apple.security.personal-information.calendars"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
VOL_NAME="Daymark ${VERSION}"
STAGE_DIR="$ROOT_DIR/DerivedData/DmgStage"
RW_DMG_PATH="$ROOT_DIR/DerivedData/Daymark-${VERSION}-rw.dmg"
DIST_DIR="$ROOT_DIR/dist"
DMG_PATH="$DIST_DIR/Daymark-${VERSION}.dmg"

rm -rf "$STAGE_DIR" "$RW_DMG_PATH"
mkdir -p "$STAGE_DIR/.background" "$DIST_DIR"

cp -R "$APP_PATH" "$STAGE_DIR/Daymark.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "Generating Retina DMG artwork and interactive Setup Guide..."
swift -module-cache-path /tmp/swift-module-cache \
  "$ROOT_DIR/Scripts/generate-dmg-assets.swift" \
  "$VERSION" \
  "$ROOT_DIR/Daymark/Resources/Brand" \
  "$STAGE_DIR/.background/background.png" \
  "$STAGE_DIR/OPEN ME FIRST.html"

echo "Creating temporary writable HFS+ DMG..."
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE_DIR" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -ov \
  "$RW_DMG_PATH"

echo "Mounting writable DMG to apply Finder layout..."
ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG_PATH")"
DEVICE="$(echo "$ATTACH_OUTPUT" | awk '/\/Volumes\// {print $1; exit}')"
MOUNT_DIR="/Volumes/${VOL_NAME}"

cleanup_mount() {
  if [[ -n "${DEVICE:-}" ]]; then
    hdiutil detach "$DEVICE" -quiet || hdiutil detach "$DEVICE" -force -quiet || true
  fi
}
trap cleanup_mount EXIT

if [[ ! -d "$MOUNT_DIR" ]]; then
  echo "Error: Mounted volume not found at $MOUNT_DIR"
  exit 1
fi

# Give the mounted volume the Daymark app icon cleanly
swift -module-cache-path /tmp/swift-module-cache -e '
import AppKit
let args = CommandLine.arguments
if let icon = NSImage(contentsOfFile: args[1]) {
    NSWorkspace.shared.setIcon(icon, forFile: args[2], options: [])
}
' "$ROOT_DIR/Daymark/Resources/Daymark.icns" "$MOUNT_DIR"

echo "Configuring Finder window geometry, icons, and background..."
if [[ "${SKIP_FINDER_LAYOUT:-0}" != "1" ]]; then
  open -g -a Finder >/dev/null 2>&1 || true
  open "$MOUNT_DIR" >/dev/null 2>&1 || true
  sleep 2

  osascript << EOF || echo "Warning: Finder layout step skipped (no interactive Finder session)."
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 140, 920, 648}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set text size of viewOptions to 13
    set bgFile to POSIX file "$MOUNT_DIR/.background/background.png" as alias
    set background picture of viewOptions to bgFile
    update without registering applications
    delay 1
    set position of item "Daymark.app" of container window to {195, 168}
    set position of item "Applications" of container window to {525, 168}
    set position of item "OPEN ME FIRST.html" of container window to {360, 360}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
EOF
fi

# Hide custom volume icon / background folder metadata cleanly in Finder
chmod -Rf go-w "$MOUNT_DIR" 2>/dev/null || true
sync
hdiutil detach "$DEVICE"
DEVICE=""
trap - EXIT

rm -f "$DMG_PATH"
echo "Converting to compressed Release DMG at $DMG_PATH..."
hdiutil convert "$RW_DMG_PATH" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_PATH"

rm -f "$RW_DMG_PATH"
echo "Done: $DMG_PATH"

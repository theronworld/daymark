#!/usr/bin/env bash
set -euo pipefail

# Universal Developer ID signing, notarisation, and DMG packaging script for Daymark.
# Required environment variables:
#   DEVELOPER_ID_APP   e.g. "Developer ID Application: Theron (TEAMID)"
#   NOTARY_PROFILE     keychain profile created with `xcrun notarytool store-credentials`
# Optional:
#   VERSION            defaults to Info.plist CFBundleShortVersionString

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/release"
ARCHIVE_PATH="$BUILD_DIR/Daymark.xcarchive"
EXPORT_APP="$BUILD_DIR/Daymark.app"
DMG_STAGING="$BUILD_DIR/dmg-staging"

: "${DEVELOPER_ID_APP:?Set DEVELOPER_ID_APP to your Developer ID Application signing identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your notarytool keychain profile}"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "==> Generating Xcode project..."
(cd "$ROOT_DIR" && xcodegen generate)

echo "==> Building universal Release archive (arm64 + x86_64)..."
xcodebuild \
  -project "$ROOT_DIR/Daymark.xcodeproj" \
  -scheme Daymark \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -archivePath "$ARCHIVE_PATH" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGN_IDENTITY="$DEVELOPER_ID_APP" \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options=runtime" \
  archive

cp -R "$ARCHIVE_PATH/Products/Applications/Daymark.app" "$EXPORT_APP"

VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$EXPORT_APP/Contents/Info.plist")}"
DMG_PATH="$BUILD_DIR/Daymark-$VERSION.dmg"

echo "==> Verifying universal binary & Developer ID signature..."
lipo -info "$EXPORT_APP/Contents/MacOS/Daymark"
codesign --verify --deep --strict --verbose=2 "$EXPORT_APP"

echo "==> Creating DMG..."
mkdir -p "$DMG_STAGING"
cp -R "$EXPORT_APP" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create \
  -volname "Daymark" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

codesign --force --sign "$DEVELOPER_ID_APP" --timestamp "$DMG_PATH"

echo "==> Submitting DMG for Apple notarisation..."
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"

echo "==> Done! Signed & notarised DMG ready at:"
echo "    $DMG_PATH"
echo ""
echo "Next for Sparkle auto-updates:"
echo "  1. Run Sparkle's sign_update tool on $DMG_PATH to generate sparkle:edSignature"
echo "  2. Update Scripts/appcast.xml with the signature, byte length, and release notes"
echo "  3. Upload both the DMG and appcast.xml to static hosting"

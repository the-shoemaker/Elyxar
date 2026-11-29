#!/bin/zsh
# Builds the iPhone app and installs it on a connected / paired iPhone.
# Build products live in ~/Library/Caches/Elyxar-build/ios (never in the project).
#
#   archive/build-ios.sh              build + install on the first available iPhone
#   archive/build-ios.sh <device-id>  pick a device (see: xcrun devicectl list devices)
#
# Needs Xcode, XcodeGen (brew install xcodegen) and archive/iOS/Signing.local.xcconfig with your DEVELOPMENT_TEAM.
set -euo pipefail
ROOT="${0:A:h:h}"
IOS="$ROOT/archive/iOS"
CACHE="$HOME/Library/Caches/Elyxar-build/ios"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer; fi
[[ -f "$IOS/Signing.local.xcconfig" ]] || { echo "✗ Create archive/iOS/Signing.local.xcconfig with: DEVELOPMENT_TEAM = <your team id>"; exit 1; }

cd "$IOS"
xcodegen generate --quiet
DEVICE="${1:-$(xcrun devicectl list devices 2>/dev/null | awk '/iPhone/ && /available/ && !/simulated/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) {print $i; exit}}')}"
[[ -n "$DEVICE" ]] || { echo "✗ No iPhone found (connect it, unlock it, and trust this Mac)"; exit 1; }

echo "› Building for $DEVICE"
mkdir -p "$CACHE"
if ! xcodebuild -project Elyxar.xcodeproj -scheme Elyxar -configuration Release \
  -destination "id=$DEVICE" -derivedDataPath "$CACHE" -allowProvisioningUpdates build > "$CACHE/build.log" 2>&1; then
  grep -E "error:|error " "$CACHE/build.log" | sort -u | head -30
  echo "✗ Build failed (full log: $CACHE/build.log)"
  exit 1
fi
APP="$CACHE/Build/Products/Release-iphoneos/Elyxar.app"
echo "› Installing ($(du -sh "$APP" | cut -f1))"
xcrun devicectl device install app --device "$DEVICE" "$APP" > /dev/null
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID" > /dev/null 2>&1 || echo "  (unlock the phone to open Elyxar)"
echo "✓ Elyxar is on your iPhone"

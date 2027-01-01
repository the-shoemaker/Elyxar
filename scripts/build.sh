#!/bin/zsh
# Builds Elyxar.app. All intermediate build products live OUTSIDE the project
# (in ~/Library/Caches/Elyxar-build) so the repo folder never grows.
#
#   scripts/build.sh            release build -> ~/Applications/Elyxar.app
#   scripts/build.sh --run      build and launch
#   scripts/build.sh --quick    a test copy in seconds, not optimised, nothing installed. Not for measuring speed or for a release.
#   scripts/build.sh --clean    remove the build cache
set -euo pipefail

ROOT="${0:A:h:h}"
CACHE="${ELYXAR_BUILD_CACHE:-$HOME/Library/Caches/Elyxar-build}"
CACHE="${CACHE:A}"
APP_DIR="${ELYXAR_INSTALL_DIR:-$HOME/Applications}"
APP="$APP_DIR/Elyxar.app"

if [[ "${1:-}" == "--clean" ]]; then
  rm -rf "$CACHE"
  echo "Removed $CACHE"
  exit 0
fi

# Never leave SwiftPM folders inside the project (e.g. from IDE builds).
rm -rf "$ROOT/.build" "$ROOT/.swiftpm"

# SwiftUI macros need full Xcode (Command Line Tools lack the plugin).
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  XCODE="$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null | head -1)"
  [[ -z "$XCODE" && -d /Applications/Xcode.app ]] && XCODE=/Applications/Xcode.app
  [[ -n "$XCODE" ]] && export DEVELOPER_DIR="$XCODE/Contents/Developer"
fi

# Keep the cache bounded: start fresh if it ever grows past 3 GB.
if [[ -d "$CACHE" ]] && (( $(du -sk "$CACHE" | cut -f1) > 3145728 )); then rm -rf "$CACHE"; fi

mkdir -p "$CACHE" "$APP_DIR"
CONFIG=release; SPM="$CACHE/spm"; WORK="$CACHE"; QUICK=
if [[ "${1:-}" == "--quick" ]]; then
  # An app of its own beside the installed one, with its own settings and without updates. Saved lyrics are shared.
  QUICK=1; CONFIG=debug; SPM="$CACHE/spm-debug"; WORK="$CACHE/quick"; APP="$WORK/Elyxar Demo.app"
  mkdir -p "$WORK"
fi
cd "$ROOT"

source "$ROOT/release.config"
VERSION="${ELYXAR_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")}"
# The build number is the commit count, like releases. A build from source is then never "older"
# than the release it was made from, so Sparkle only offers releases with newer commits.
BUILD_NUMBER="${ELYXAR_BUILD:-$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || echo 1)}"
# Without the whole history (a downloaded zip, a shallow clone) that number is far too low, and Sparkle would offer an
# older version as an update. Compared with the newest release; without a connection the build just goes on.
FEED="https://github.com/$GITHUB_REPO/releases/latest/download/appcast.xml"
if [[ -z "$QUICK" && "$GITHUB_REPO" != OWNER/* ]] && NEWEST="$(curl -fsL --max-time 10 "$FEED" 2>/dev/null)"; then
  read -r OUT_BUILD OUT_VERSION <<< "$(print -r -- "$NEWEST" | python3 -c '
import re, sys
text = sys.stdin.read()
found = zip(re.findall(r"<sparkle:version>(\d+)<", text), re.findall(r"<sparkle:shortVersionString>([^<]+)<", text))
print(*max(found, key=lambda one: int(one[0]), default=("0", "0")))')"
  # An older version built on purpose may have a lower number: there the update is right.
  if (( BUILD_NUMBER < OUT_BUILD )) && [[ "$(print -l "$VERSION" "$OUT_VERSION" | sort -V | tail -1)" == "$VERSION" ]]; then
    echo "✗ $VERSION would get build number $BUILD_NUMBER, but $OUT_VERSION is out as build $OUT_BUILD, so it would be offered as an update." >&2
    echo "  Build from a full git clone, or set ELYXAR_BUILD to a higher number." >&2
    exit 1
  fi
fi

echo "› Compiling app"
LOG="$WORK/build.log"
SWIFT_OPTIONS=(--cache-path "$CACHE/swiftpm-cache" --config-path "$CACHE/swiftpm-config" --security-path "$CACHE/swiftpm-security")
[[ -n "${ELYXAR_SWIFT_BUILD_SYSTEM:-}" ]] && SWIFT_OPTIONS+=(--build-system "$ELYXAR_SWIFT_BUILD_SYSTEM")
# An outer sandbox (for example Codex) can prohibit SwiftPM's nested sandbox.
[[ "${ELYXAR_DISABLE_SWIFTPM_SANDBOX:-0}" == 1 ]] && SWIFT_OPTIONS+=(--disable-sandbox)
if ! swift build -c $CONFIG --scratch-path "$SPM" "${SWIFT_OPTIONS[@]}" > "$LOG" 2>&1; then
  grep -E "error:" "$LOG" | sed 's/\x1b\[[0-9;]*m//g' | sort -u | head -30
  echo "✗ Build failed (full log: $LOG)"
  exit 1
fi
BIN="$SPM/$CONFIG/Elyxar"
[[ -x "$BIN" ]] || { echo "Build failed"; exit 1; }

echo "› Compiling Now Playing bridge"
swiftc -O -emit-library -module-name ElyxarBridge \
  -target arm64-apple-macosx14.2 \
  "$ROOT/Bridge/NowPlayingBridge.swift" -o "$WORK/libElyxarBridge.dylib"

echo "› Assembling bundle"
STAGE="$WORK/stage/Elyxar.app"
rm -rf "$WORK/stage"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "$BIN" "$STAGE/Contents/MacOS/Elyxar"
[[ -n "$QUICK" ]] || strip -x "$STAGE/Contents/MacOS/Elyxar" 2>/dev/null || true
# SwiftPM records the deployment target as the SDK version. macOS then treats Elyxar as an old
# app and draws it with the previous design (no Liquid Glass). Record the real SDK instead.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || true)"
if [[ -n "$SDK_VERSION" ]]; then
  vtool -set-build-version macos 14.2 "$SDK_VERSION" -replace -output "$STAGE/Contents/MacOS/Elyxar" "$STAGE/Contents/MacOS/Elyxar" 2>/dev/null || true
fi
cp "$ROOT/Resources/Info.plist" "$STAGE/Contents/Info.plist"
cp "$ROOT/Bridge/bridge.pl" "$STAGE/Contents/Resources/bridge.pl"
cp "$WORK/libElyxarBridge.dylib" "$STAGE/Contents/Resources/libElyxarBridge.dylib"
# What every version brought (About page) and the licence texts.
[[ -f "$ROOT/release-notes/$VERSION.md" && -f "$ROOT/release-notes/de/$VERSION.md" ]] && grep -q "\"$VERSION\"" "$ROOT/release-notes/index.json" \
  || { echo "✗ Version $VERSION needs release-notes/$VERSION.md, release-notes/de/$VERSION.md and an entry in release-notes/index.json" >&2; exit 1; }
grep "\"$VERSION\"" "$ROOT/release-notes/index.json" | grep -qE '"date": "[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}"' \
  || echo "! Version $VERSION has no date and time in release-notes/index.json yet. Add them before a release." >&2
mkdir -p "$STAGE/Contents/Resources/ReleaseNotes"
cp "$ROOT"/release-notes/*.md "$ROOT/release-notes/index.json" "$STAGE/Contents/Resources/ReleaseNotes/"
ditto "$ROOT/release-notes/de" "$STAGE/Contents/Resources/ReleaseNotes/de"
ditto "$ROOT/Resources/Licences" "$STAGE/Contents/Resources/Licences"
# English and German texts.
for language in en de; do ditto "$ROOT/Resources/$language.lproj" "$STAGE/Contents/Resources/$language.lproj"; done
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then cp "$ROOT/Resources/AppIcon.icns" "$STAGE/Contents/Resources/"; fi

# Sparkle (updates). Elyxar isn't sandboxed, so Sparkle's XPC services aren't needed.
mkdir -p "$STAGE/Contents/Frameworks"
ditto "$SPM/$CONFIG/Sparkle.framework" "$STAGE/Contents/Frameworks/Sparkle.framework"
rm -rf "$STAGE/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" "$STAGE/Contents/Frameworks/Sparkle.framework/XPCServices"
"$ROOT/scripts/sparkle-words" "$STAGE/Contents/Frameworks/Sparkle.framework"

# Version, update feed and update key go into Info.plist at build time.
PLIST="$STAGE/Contents/Info.plist"
PB=/usr/libexec/PlistBuddy
[[ -n "${ELYXAR_VERSION:-}" ]] && $PB -c "Set :CFBundleShortVersionString $ELYXAR_VERSION" "$PLIST"
$PB -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"
if [[ -n "$QUICK" ]]; then
  $PB -c "Set :CFBundleIdentifier $($PB -c "Print :CFBundleIdentifier" "$PLIST").demo" "$PLIST"
elif [[ "$GITHUB_REPO" != OWNER/* ]]; then
  $PB -c "Add :SUFeedURL string $FEED" "$PLIST"
fi
if [[ -s "$ROOT/Resources/SparklePublicKey.txt" ]]; then
  $PB -c "Add :SUPublicEDKey string $(tr -d '[:space:]' < "$ROOT/Resources/SparklePublicKey.txt")" "$PLIST"
fi

# Ad-hoc signature (use a real identity via ELYXAR_SIGN_IDENTITY for distribution).
# A stable identity matters: macOS ties privacy permissions to the signature,
# so ad-hoc builds lose them on every rebuild. Prefer a real certificate.
IDENTITY="${ELYXAR_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -E 'Developer ID Application|Apple Development' | head -1 | sed -E 's/.*"(.*)".*/\1/' || true)"
fi
IDENTITY="${IDENTITY:--}"
echo "› Signing"
SIGN=(codesign --force --sign "$IDENTITY" --options runtime)
# Developer ID builds get a secure timestamp (needed for notarization).
[[ "$IDENTITY" == Developer\ ID* ]] && SIGN+=(--timestamp)
SPARKLE="$STAGE/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
"${SIGN[@]}" "$STAGE/Contents/Resources/libElyxarBridge.dylib"
"${SIGN[@]}" --entitlements "$ROOT/Resources/Elyxar.entitlements" "$STAGE"

if [[ -n "${ELYXAR_NO_INSTALL:-}" ]]; then
  # Release builds: leave the signed bundle in the stage folder for scripts/release.sh.
  echo "✓ $STAGE"
  exit 0
fi

if [[ -n "$QUICK" ]]; then
  rm -rf "$APP"; mv "$STAGE" "$APP"; rm -rf "$WORK/stage"
  echo "✓ $APP"
  exit 0
fi

# Swap into place atomically-ish.
pkill -x Elyxar 2>/dev/null && sleep 0.3 || true
rm -rf "$APP"
mv "$STAGE" "$APP"
rm -rf "$CACHE/stage"
echo "✓ $APP ($(du -sh "$APP" | cut -f1))"

if [[ "${1:-}" == "--run" ]]; then open "$APP"; fi

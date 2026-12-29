#!/bin/zsh
# Builds, signs (Developer ID), notarizes and publishes a release:
#   GitHub release with Elyxar-<version>.zip + appcast.xml (Sparkle updates)
#   and an updated Homebrew cask in your tap.
#
#   scripts/release.sh              full release of the version in Resources/Info.plist
#   scripts/release.sh --dry-run    build, notarize and stage only (nothing is published)
#   scripts/release.sh 1.2.0        same, but checks that Info.plist says 1.2.0
#
# One-time setup on the release Mac (see RELEASING.md):
#   - "Developer ID Application" certificate in the login keychain
#   - notarytool credentials:  xcrun notarytool store-credentials elyxar-notary ...
#   - Sparkle signing key in the keychain + Resources/SparklePublicKey.txt
#   - gh (GitHub CLI) logged in; release.config filled in
set -euo pipefail

ROOT="${0:A:h:h}"
# The version comes from Resources/Info.plist (bumped in the commit that changes the app).
# An explicit version must match it, so a release never ships a different number than the code says.
PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
if [[ "${1:-}" == "--dry-run" || -z "${1:-}" ]]; then VERSION="$PLIST_VERSION"; DRY_RUN="${1:-}"
else VERSION="$1"; DRY_RUN="${2:-}"; fi
[[ "$VERSION" == "$PLIST_VERSION" ]] || { echo "✗ Version $VERSION doesn't match Resources/Info.plist ($PLIST_VERSION). Bump the plist first." >&2; exit 1; }
CACHE="${ELYXAR_BUILD_CACHE:-$HOME/Library/Caches/Elyxar-build}"
CACHE="${CACHE:A}"
NOTARY_PROFILE="${NOTARY_PROFILE:-elyxar-notary}"
# A build script's environment changes do not propagate back to this process.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
cd "$ROOT"
source "$ROOT/release.config"

fail() { echo "✗ $*" >&2; exit 1; }
[[ "$GITHUB_REPO" == OWNER/* ]] && fail "Set GITHUB_REPO in release.config"
[[ -s Resources/SparklePublicKey.txt ]] || fail "Missing Resources/SparklePublicKey.txt (see RELEASING.md)"
[[ -z "$(git status --porcelain 2>/dev/null)" ]] || [[ "$DRY_RUN" == "--dry-run" ]] || fail "Commit your changes first"
grep "\"$VERSION\"" release-notes/index.json | grep -qE '"date": "[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}"' \
  || [[ "$DRY_RUN" == "--dry-run" ]] || fail "Version $VERSION needs its day and time in release-notes/index.json"

IDENTITY="${ELYXAR_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)".*/\1/' || true)}"
[[ "$IDENTITY" == Developer\ ID* ]] || fail "No Developer ID Application certificate found"

BUILD="$(git rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M)"
echo "› Building Elyxar $VERSION ($BUILD)"
ELYXAR_VERSION="$VERSION" ELYXAR_BUILD="$BUILD" ELYXAR_SIGN_IDENTITY="$IDENTITY" ELYXAR_NO_INSTALL=1 scripts/build.sh
APP="$CACHE/stage/Elyxar.app"
codesign --verify --deep --strict "$APP"

DIST_ROOT="${ELYXAR_RELEASE_DIR:-$CACHE/dist}"
mkdir -p "$DIST_ROOT/$VERSION"
# Keep previous dry runs and known-good archives intact.
DIST="$(mktemp -d "$DIST_ROOT/$VERSION/run.XXXXXX")"
WORK_TMP="$DIST/.temporary"
mkdir -p "$WORK_TMP"
cleanup() {
  local result=$1
  # A failed tap push can leave a useful unpublished commit.
  if (( result != 0 )) && [[ -d "$WORK_TMP/tap/.git" ]]; then
    mv "$WORK_TMP/tap" "$DIST/tap-recovery"
    echo "Tap recovery checkout retained in $DIST/tap-recovery" >&2
  fi
  rm -rf -- "$WORK_TMP"
}
trap 'cleanup $?' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
ZIP="$DIST/Elyxar-$VERSION.zip"

echo "› Notarizing (a few minutes)"
SUBMISSION="$WORK_TMP/notary-submission.zip"
ditto -c -k --keepParent "$APP" "$SUBMISSION"
NOTARY_RESULT=0
xcrun notarytool submit "$SUBMISSION" --keychain-profile "$NOTARY_PROFILE" --wait \
  --output-format json > "$DIST/notarization.json" || NOTARY_RESULT=$?
NOTARY_STATUS="$(plutil -extract status raw -o - "$DIST/notarization.json" 2>/dev/null || true)"
if (( NOTARY_RESULT != 0 )) || [[ "$NOTARY_STATUS" != Accepted ]]; then
  mv "$SUBMISSION" "$DIST/notary-submission.zip"
  NOTARY_ID="$(plutil -extract id raw -o - "$DIST/notarization.json" 2>/dev/null || true)"
  if [[ -n "$NOTARY_ID" ]]; then
    xcrun notarytool log "$NOTARY_ID" --keychain-profile "$NOTARY_PROFILE" \
      "$DIST/notarization-log.json" || true
  fi
  fail "Notarization failed; submission and diagnostics retained in $DIST"
fi
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
ditto -c -k --keepParent "$APP" "$ZIP"   # ship the stapled app
spctl --assess --type execute --verbose "$APP"

echo "› Appcast"
SPARKLE_BIN="$CACHE/spm/artifacts/sparkle/Sparkle/bin"
# Keep earlier releases in the feed.
curl -fsSL "https://github.com/$GITHUB_REPO/releases/latest/download/appcast.xml" -o "$DIST/appcast.xml" 2>/dev/null || rm -f "$DIST/appcast.xml"
[[ -f "$ROOT/release-notes/$VERSION.md" ]] && cp "$ROOT/release-notes/$VERSION.md" "$DIST/Elyxar-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" \
  --download-url-prefix "https://github.com/$GITHUB_REPO/releases/download/v$VERSION/" \
  --link "https://github.com/$GITHUB_REPO" \
  --embed-release-notes \
  "$DIST"

SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
CASK="$DIST/elyxar.rb"
sed -e "s/__VERSION__/$VERSION/" -e "s/__SHA256__/$SHA/" -e "s#__REPO__#$GITHUB_REPO#g" packaging/homebrew/elyxar.rb > "$CASK"

if [[ "$DRY_RUN" == "--dry-run" ]]; then
  echo "✓ Dry run: everything is in $DIST"
  exit 0
fi

echo "› GitHub release v$VERSION"
NOTES=(--generate-notes)
[[ -f "$ROOT/release-notes/$VERSION.md" ]] && NOTES=(--notes-file "$ROOT/release-notes/$VERSION.md")
cp "$ZIP" "$DIST/Elyxar.zip"   # the same name in every release, for links that always get the newest one
gh release create "v$VERSION" "$ZIP" "$DIST/Elyxar.zip" "$DIST/appcast.xml" --repo "$GITHUB_REPO" \
  --target "$(git rev-parse HEAD)" --title "Elyxar $VERSION" "${NOTES[@]}"

echo "› Homebrew tap"
TAP="$WORK_TMP/tap"
gh repo clone "$HOMEBREW_TAP" "$TAP" -- --depth 1
mkdir -p "$TAP/Casks"
cp "$CASK" "$TAP/Casks/elyxar.rb"
git -C "$TAP" add Casks/elyxar.rb
git -C "$TAP" -c user.name="$(git config user.name)" \
  -c user.email="$(git config user.email)" commit -m "elyxar $VERSION"
git -C "$TAP" -c credential.helper= -c 'credential.helper=!gh auth git-credential' push

echo "✓ Released Elyxar $VERSION"
T="${HOMEBREW_TAP%%/*}/tap"
echo "  brew tap $T && brew trust --cask $T/elyxar && brew install --cask $T/elyxar"

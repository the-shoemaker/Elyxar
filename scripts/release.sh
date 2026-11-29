#!/bin/zsh
# Builds, signs (Developer ID), notarizes and publishes a release:
#   GitHub release with Elyxar-<version>.zip + appcast.xml (Sparkle updates)
#   and an updated Homebrew cask in your tap.
#
#   scripts/release.sh 0.2.0            full release
#   scripts/release.sh 0.2.0 --dry-run  build, notarize and stage only (nothing is published)
#
# One-time setup on the release Mac (see RELEASING.md):
#   - "Developer ID Application" certificate in the login keychain
#   - notarytool credentials:  xcrun notarytool store-credentials elyxar-notary ...
#   - Sparkle signing key in the keychain + Resources/SparklePublicKey.txt
#   - gh (GitHub CLI) logged in; release.config filled in
set -euo pipefail

VERSION="${1:?usage: scripts/release.sh <version> [--dry-run]}"
DRY_RUN="${2:-}"
ROOT="${0:A:h:h}"
CACHE="$HOME/Library/Caches/Elyxar-build"
NOTARY_PROFILE="${NOTARY_PROFILE:-elyxar-notary}"
cd "$ROOT"
source "$ROOT/release.config"

fail() { echo "✗ $*" >&2; exit 1; }
[[ "$GITHUB_REPO" == OWNER/* ]] && fail "Set GITHUB_REPO in release.config"
[[ -s Resources/SparklePublicKey.txt ]] || fail "Missing Resources/SparklePublicKey.txt (see RELEASING.md)"
[[ -z "$(git status --porcelain 2>/dev/null)" ]] || [[ "$DRY_RUN" == "--dry-run" ]] || fail "Commit your changes first"

IDENTITY="${ELYXAR_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)".*/\1/')}"
[[ "$IDENTITY" == Developer\ ID* ]] || fail "No Developer ID Application certificate found"

BUILD="$(git rev-list --count HEAD 2>/dev/null || date +%Y%m%d%H%M)"
echo "› Building Elyxar $VERSION ($BUILD)"
ELYXAR_VERSION="$VERSION" ELYXAR_BUILD="$BUILD" ELYXAR_SIGN_IDENTITY="$IDENTITY" ELYXAR_NO_INSTALL=1 scripts/build.sh
APP="$CACHE/stage/Elyxar.app"
codesign --verify --deep --strict "$APP"

DIST="$CACHE/dist/$VERSION"
rm -rf "$DIST"; mkdir -p "$DIST"
ZIP="$DIST/Elyxar-$VERSION.zip"

echo "› Notarizing (a few minutes)"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
rm "$ZIP"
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
gh release create "v$VERSION" "$ZIP" "$DIST/appcast.xml" --repo "$GITHUB_REPO" --title "Elyxar $VERSION" "${NOTES[@]}"

echo "› Homebrew tap"
TAP="$CACHE/tap"
rm -rf "$TAP"
gh repo clone "$HOMEBREW_TAP" "$TAP" -- --depth 1
mkdir -p "$TAP/Casks"
cp "$CASK" "$TAP/Casks/elyxar.rb"
git -C "$TAP" add Casks/elyxar.rb
git -C "$TAP" commit -m "elyxar $VERSION"
git -C "$TAP" push

echo "✓ Released Elyxar $VERSION"
echo "  brew install --cask ${HOMEBREW_TAP%%/*}/tap/elyxar"

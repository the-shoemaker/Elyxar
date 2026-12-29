# Releasing Elyxar

Releases are built on a Mac with the Developer ID certificate. One command builds, signs,
notarizes, publishes the GitHub release with the Sparkle appcast, and updates the Homebrew cask.

```sh
scripts/release.sh            # full release of the version in Resources/Info.plist
scripts/release.sh --dry-run  # everything except publishing
```

The version lives in `Resources/Info.plist` (`CFBundleShortVersionString`) and is bumped in the
commit that changes the app (see AGENTS.md). Passing a version (`scripts/release.sh 1.2.0`) only
double-checks it. The build number is the commit count, so every build sorts after older ones.

Set `ELYXAR_BUILD_CACHE` to keep build intermediates in a dedicated directory outside the
repo. Set `ELYXAR_RELEASE_DIR` to retain release archives on a separate volume. Both scripts
use the same build-cache setting. Each release run gets its own directory so a real release
does not overwrite a successful dry run. Temporary submission archives and tap clones are
cleaned on exit; rejected submissions, notary diagnostics, and failed tap pushes are retained
in the release directory for recovery.

When building inside an existing sandbox, `ELYXAR_DISABLE_SWIFTPM_SANDBOX=1` disables
SwiftPM's nested sandbox. `ELYXAR_SWIFT_BUILD_SYSTEM=native` selects the legacy native
build system on Xcode versions that provide it. These settings are only needed when the
environment prevents the default build system from running.

Release notes: `release-notes/<version>.md`, its German version in `release-notes/de/` and an entry in `release-notes/index.json`,
with `"date": "YYYY-MM-DD HH:MM"` in Swiss time added right before the release. They're used for
GitHub, the update window and the About page, so the build stops without them.
The update feed embeds these notes, so it does not depend on a separate notes download.

## One-time setup

1. **Xcode 16+** and the **GitHub CLI** (`brew install gh`, then `gh auth login`).
2. **Developer ID Application** certificate in the login keychain
   (Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application).
3. **Notarization credentials** stored in the keychain (never in the repo):
   ```sh
   xcrun notarytool store-credentials elyxar-notary \
     --apple-id "<apple id>" --team-id "<team id>"
   ```
   Enter the app-specific password at the secure prompt. It comes from
   account.apple.com → Sign-In and Security → App-Specific Passwords.
4. **Sparkle update key**: build once (`scripts/build.sh`), then
   ```sh
   "${ELYXAR_BUILD_CACHE:-$HOME/Library/Caches/Elyxar-build}/spm/artifacts/sparkle/Sparkle/bin/generate_keys"
   ```
   This stores the private key in the keychain and prints the public key. Put the public key in
   `Resources/SparklePublicKey.txt` and commit it. Back up the private key
   (`umask 077; generate_keys -x <file>`) somewhere safe outside the repo: without it, existing installs
   can't verify future updates.
5. **release.config** names the GitHub repo and the Homebrew tap (already set up).

## What ships

- `Elyxar-<version>.zip`: the notarized, stapled app (hardened runtime).
- `Elyxar.zip`: the same file under a name that never changes, so
  `https://github.com/<repo>/releases/latest/download/Elyxar.zip` always gets the newest version.
- `appcast.xml`: the Sparkle feed, signed with the EdDSA key. The app reads it from
  `https://github.com/<repo>/releases/latest/download/appcast.xml`.
- `Casks/elyxar.rb` in the tap, from `packaging/homebrew/elyxar.rb`.

The official homebrew/cask repo only accepts apps with some popularity (stars, forks, watchers).
Until then there's the tap. The README has the three commands for it.

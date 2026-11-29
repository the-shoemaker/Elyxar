# Releasing Elyxar

Releases are built on a Mac with the Developer ID certificate. One command builds, signs,
notarizes, publishes the GitHub release with the Sparkle appcast, and updates the Homebrew cask.

```sh
scripts/release.sh 0.2.0            # full release
scripts/release.sh 0.2.0 --dry-run  # everything except publishing
```

Optional release notes: `release-notes/0.2.0.md` (used for GitHub and the update window).

## One-time setup

1. **Xcode 16+** and the **GitHub CLI** (`brew install gh`, then `gh auth login`).
2. **Developer ID Application** certificate in the login keychain
   (Xcode → Settings → Accounts → Manage Certificates → + → Developer ID Application).
3. **Notarization credentials** stored in the keychain (never in the repo):
   ```sh
   xcrun notarytool store-credentials elyxar-notary \
     --apple-id "<apple id>" --team-id "<team id>" --password "<app-specific password>"
   ```
   The app-specific password comes from account.apple.com → Sign-In and Security.
4. **Sparkle update key**: build once (`scripts/build.sh`), then
   ```sh
   ~/Library/Caches/Elyxar-build/spm/artifacts/sparkle/Sparkle/bin/generate_keys
   ```
   This stores the private key in the keychain and prints the public key. Put the public key in
   `Resources/SparklePublicKey.txt` and commit it. Back up the private key
   (`generate_keys -x <file>`) somewhere safe outside the repo: without it, existing installs
   can't verify future updates.
5. **release.config** names the GitHub repo and the Homebrew tap (already set up).

## What ships

- `Elyxar-<version>.zip`: the notarized, stapled app (hardened runtime).
- `appcast.xml`: the Sparkle feed, signed with the EdDSA key. The app reads it from
  `https://github.com/<repo>/releases/latest/download/appcast.xml`.
- `Casks/elyxar.rb` in the tap, from `packaging/homebrew/elyxar.rb`.

The official homebrew/cask repo only accepts apps with some popularity (stars, forks, watchers).
Until then, the tap works the same: `brew install --cask you/tap/elyxar`.

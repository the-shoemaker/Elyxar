# Working on Elyxar

Instructions for coding agents (Codex, Claude, others) and for humans working on Elyxar. Elyxar is a native
macOS lyrics app (SwiftUI + AppKit, Swift Package, no Xcode project). Read this before changing anything.

## Build and run

```sh
scripts/build.sh          # builds and installs ~/Applications/Elyxar.app
scripts/build.sh --run    # ... and launches it
```

- Requires full Xcode (the Command Line Tools lack SwiftUI's macro plugin). The script picks Xcode itself.
- Build products go to `~/Library/Caches/Elyxar-build`. Never leave `.build/`, `.swiftpm/` or apps
  inside the repo (the project folder is synced).
- `scripts/build.sh` re-stamps the binary with the real SDK version (`vtool`). SwiftPM records the
  deployment target as the SDK, which makes macOS draw the app with the old pre-Liquid-Glass design.
  Keep that step.
- Developer aids:
  - `Elyxar --lookup "Title" "Artist" [duration] [album]`
  - `Elyxar --parse file.lrc`
  - `Elyxar --settings <pane>` opens Settings on a pane.
  - `ELYXAR_DUMP_SETTINGS=/path.png` renders the Settings window to a file. The sidebar comes out blank
    because its glass and scroll view do not render into captures. That is expected, not a bug.
  - `ELYXAR_SNAPSHOT_DIR=... [ELYXAR_SNAPSHOT_STYLE=readme]` renders screenshots with the fictional
    demo song.
- After a change, build, relaunch and look at the result (snapshots or the dump aids) before calling
  it done.

## Versions: bump them with every shipped change

The version lives in `Resources/Info.plist` (`CFBundleShortVersionString`), semantic versioning.

| Change | Bump | Example |
| --- | --- | --- |
| Bug fixes, polish | patch | 1.0.0 → 1.0.1 |
| New feature or setting | minor | 1.0.1 → 1.1.0 |
| Big redesign or breaking change (files, settings) | major | 1.1.0 → 2.0.0 |

- Bump the version in the same commit as the change, unless an unreleased bump is already waiting
  (one bump per release, not per commit).
- Add `release-notes/<version>.md`: a few short bullet points for users. It's shown in the update window.
- The build number (`CFBundleVersion`) is the git commit count, set automatically by the build.
  Don't edit it. Sparkle compares build numbers, so every build sorts after the releases before it.
- Releases are made on the release Mac with `scripts/release.sh`, which reads the version from
  Info.plist (see RELEASING.md). Never publish a release from another machine.

## Privacy and secrets (the repo is public)

- Never commit secrets: certificates, keys, passwords, tokens, the Sparkle private key, or notary
  credentials. `Resources/SparklePublicKey.txt` is public and belongs in the repo.
- Never commit personal information: no real names, emails, Apple ID, Team ID, or local paths with
  user names. Signing teams stay in gitignored files (`archive/iOS/Signing.local.xcconfig`).
- Commits use the GitHub noreply identity that is already configured.
- Screenshots and demo data use only the fictional song in `assets/demo/` (*Neon Tides* by
  *The Paper Lanterns*). Never ship copyrighted lyrics or artwork.

## UI conventions

- Title Case for buttons, toggles and menu items, sentence case for descriptions. Never all-caps labels.
- Write copy that is short and plain. Avoid dashes in UI text.
- The lyrics window is dark and translucent with its own controls (`Views/Controls.swift`).
- The Settings window (`Views/SettingsWindow.swift`) is native:
  - A SwiftUI `NavigationSplitView` hosted directly in an `NSWindow` (built like Dynamite's settings).
  - The sidebar uses real `.sidebar` lists over one sidebar material, with About in its own list at the bottom.
  - Scrolling uses the system's soft scroll edge, and the pane title sits in the toolbar.
  - Don't hand-draw sidebar rows, masks or fades. Keep it native.
  - Each pane is made of `SettingsCard`s holding `SettingsRow`s, with standard controls.
  - New settings go into a fitting pane there.
- The options popover (`Views/OptionsPanel.swift`) holds only quick controls. Keep it short, because
  a tall popover opens beside the button instead of below it.
- Window and widget each remember their own look and behaviour. In `App/Settings.swift`, use the
  `window…`/`widget…` pairs and the computed per-mode accessors.
- Animations are calm, with ease-out curves. Nothing may jump, and no layout may spill out of the
  window at any size.

## Layout

| Folder | Contents |
| --- | --- |
| `Sources/Elyxar/App` | App delegate (`main.swift`), model, settings, hotkeys, permissions, Sparkle updater, snapshots |
| `Sources/Elyxar/Lyrics` | LRCLIB / NetEase lookups, parsers (LRC, enhanced LRC, TTML, SRT), exporter |
| `Sources/Elyxar/Playback` | Now Playing, Listen & Sync (audio tap + speech), Shazam, artwork cache |
| `Sources/Elyxar/Views` | Lyrics renderers (scroll, karaoke, plain), root window, options, settings |
| `Bridge/` | MediaRemote helper loaded into `/usr/bin/perl` (Apple only answers platform binaries) |
| `archive/iOS` | Shelved iPhone app. Not built, not shipped |

## Git

- Work on `main` with small, descriptive commits, and push when a change is finished and builds.
- The release Mac also pushes (release scripts, packaging). Fetch and rebase before pushing, and
  never force-push.

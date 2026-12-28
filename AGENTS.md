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
    because its material does not render into captures. That is expected, not a bug.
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
- Add `release-notes/<version>.md` (groups `### New`, `### Better`, `### Fixed`, a few short points for
  users) and an entry with date and headline at the top of `release-notes/index.json`. They're shown on the
  About page, in the update window and on GitHub. The build stops if they're missing.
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
- The Settings window (`Views/SettingsWindow.swift`) follows `references/app-settings.md` in the
  `apple-release` skill, like viebTune and viebView. Check its list after every change there.
  - `SettingsSplit` (`Views/SettingsSidebar.swift`) puts sidebar and page side by side, drawn by the app, so both follow
    every frame of the slide. Don't go back to `NavigationSplitView`, it jumps.
  - The sidebar has the search field on top, then a plain list of quiet rows, About last at the bottom.
    No group titles, gaps or lines. It can be resized, collapsed (button beside the window buttons, ⌃⌘S), and a
    double-click on its edge restores the usual width. Width and state are remembered.
  - Search (`Views/SettingsSearch.swift`): every new or renamed setting needs its line in `SettingsEntry.all`,
    with other words people would type. The name must match the row's title or its `spot`.
  - General holds only what's about the app as a whole. Settings about lyrics are under Lyrics.
  - About (`Views/AboutPane.swift`): icon and version, updates, links with Quit last, the two newest versions, then
    "All Release Notes". Nothing comes after that, and updates appear only there.
  - The top edge is Apple's own blur with the small page title, from `Views/PageTop.swift`. No fades or gradients of ours.
  - Each other pane is made of `SettingsCard`s holding `SettingsRow`s, with standard controls.
  - New settings go into a fitting pane there.
- The options popover (`Views/OptionsPanel.swift`) holds only quick controls. Keep it short, because
  a tall popover opens beside the button instead of below it.
- Window and widget each remember their own look and behaviour. In `App/Settings.swift`, use the
  `window…`/`widget…` pairs and the computed per-mode accessors.
- `Views/PageTop.swift` and `Views/AppScreens.swift` (welcome, permissions, update notice, news) are shared by all apps:
  never change them here. Change them in the `apple-release` skill's `assets/` and copy them. What Elyxar says in them, and
  when they may appear, is in `App/Screens.swift`. Nothing may pop up at login.
- No emojis or signs like them in the app, use SF Symbols.
- Several players: the bridge names everyone who is playing, `AppModel.choosePlayer` decides who is shown. A player with
  lyrics is held (`hold <pid>`), another one takes over only once its lyrics are found.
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

## Releases

- Use the `apple-release` skill for every release: notarized on GitHub, tag `vX.Y.Z`, then Homebrew.
- After finishing work, compare with the last release tag. If a release is worthwhile, recommend it with
  version number and reason, then wait. Never tag or publish without the user's OK.
- All public texts: no em or en dashes, plain human wording, no advertising phrases.
- Sparkle: key account `ed25519` on the release Mac, feed
  `https://github.com/the-shoemaker/Elyxar/releases/latest/download/appcast.xml`. Never change the key,
  bundle ID or feed address.

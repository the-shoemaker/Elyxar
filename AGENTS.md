# Working on Elyxar

Instructions for coding agents (Codex, Claude, others) and for humans working on Elyxar. Elyxar is a native
macOS lyrics app (SwiftUI + AppKit, Swift Package, no Xcode project). Read this before changing anything.

## Build and run

```sh
scripts/build.sh          # builds and installs ~/Applications/Elyxar.app
scripts/build.sh --run    # ... and launches it
scripts/build.sh --quick  # while working: a test copy in seconds, ~/Library/Caches/Elyxar-build/quick/Elyxar Demo.app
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
  - `Elyxar --settings <page>` opens Settings on a page (`lyrics`, `about/privacy`).
  - `ELYXAR_DUMP_SETTINGS=/path.png` renders the Settings window to a file. The sidebar comes out blank
    because its material does not render into captures. That is expected, not a bug.
  - `ELYXAR_SNAPSHOT_DIR=... [ELYXAR_SNAPSHOT_STYLE=readme]` renders screenshots with the fictional
    demo song.
- After a change, build, relaunch and look at the result (snapshots or the dump aids) before calling
  it done.
- The user's Mac always has the newest build in `~/Applications/Elyxar.app`. A finished change ends with `scripts/build.sh`
  there, a release with the published, notarized app. If Elyxar was running, start it again afterwards.
  In longer work, also install in between, whenever there is something worth trying and it builds and runs. Say what to try.
  If the iPhone app comes back from the archive, the same goes for the user's iPhone.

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
  users), the same in German as `release-notes/de/<version>.md` (group names stay English), and an entry with a
  headline in both languages at the top of `release-notes/index.json`. Its `"date": "2026-12-28 17:59"` (Swiss time,
  `TZ=Europe/Zurich date '+%Y-%m-%d %H:%M'`) is added in the last commit before the release. They're shown on the
  About page, in the update window and on GitHub. The build stops if they're missing.
- The build number (`CFBundleVersion`) is the git commit count, set automatically by the build.
  Don't edit it. Sparkle compares build numbers, so every build sorts after the releases before it. The build stops
  when the number is lower than the newest release's, as in a shallow clone.
- Test copies of the app get a bundle ID, a high `ELYXAR_BUILD` and an update feed of their own, never the real feed.
  Otherwise the user sees update windows for old versions.
- Releases are made on the release Mac with `scripts/release.sh`, which reads the version from
  Info.plist (see RELEASING.md). Never publish a release from another machine.

## Privacy and secrets (the repo is public)

- Never commit secrets: certificates, keys, passwords, tokens, the Sparkle private key, or notary
  credentials. `Resources/SparklePublicKey.txt` is public and belongs in the repo.
- Never commit personal information: no real names, emails, Apple ID, Team ID, or local paths with
  user names. Signing teams stay in gitignored files (`archive/iOS/Signing.local.xcconfig`).
- Commits use the GitHub noreply identity that is already configured.
- Screenshots and demo data use only the fictional song in `assets/demo/` (*Leave It Running* by
  *Halden Row*). Never ship copyrighted lyrics or artwork. The look around it is plain and grown-up:
  flat colours, no neon, no glow, nothing cute.

## UI conventions

- Title Case for buttons, toggles and menu items, sentence case for descriptions. Never all-caps labels.
- Write copy that is short and plain. Avoid dashes in UI text.
- The lyrics window is dark and translucent with its own controls (`Views/Controls.swift`).
- Settings, search, About, welcome and update notices are made of **AppParts**, the library all the user's apps share. Its files
  are copied into `Sources/Elyxar/Parts`. **Never change them there.** Something missing or wrong is changed in the library
  (project `AppParts`, `./parts copy Elyxar`), and `references/app-settings.md` in the `apple-release` skill has the rules
  and a list to check after every change.
  - `Views/SettingsWindow.swift` has the pages. Rows are `PartCard`s with Apple's own controls, `PartPicker` and `PartSlider`,
    without symbols. New settings go into a fitting page there, with a `.partSpot("name")`.
  - `Views/SettingsSearch.swift`: every new or renamed setting needs its line, with other words people would type in English
    and German, and the same `spot`.
  - The sidebar is one plain list. No group titles, gaps or lines, the user wants it that way.
  - General holds only what's about the app as a whole. Settings about lyrics are under Lyrics.
  - `App/About.swift` has the texts of About: privacy, acknowledgements, links. Nothing comes after the release notes there.
- The options popover (`Views/OptionsPanel.swift`) holds only quick controls. Keep it short, because
  a tall popover opens beside the button instead of below it.
- Window and widget each remember their own look and behaviour. In `App/Settings.swift`, use the
  `window…`/`widget…` pairs and the computed per-mode accessors.
- What Elyxar says in the welcome and permission screens, and when they may appear, is in `App/Screens.swift`. Nothing may pop
  up at login.
- **English and German.** Every text is English in the code and needs its German line in `Resources/de.lproj/Localizable.strings`:
  "du", Swiss spelling (ss), natural German, short enough for the narrowest window. `Text("...")` is looked up by itself, a
  plain `String` needs `String(localized: "...")`. Permission texts are in `InfoPlist.strings`. Try it with
  `open -n Elyxar.app --args -AppleLanguages "(de)"`. Never let code decide something by the wording of a text.
- Dates and times only through `PartDate` (28.12.2026, 14:05), seconds of timing through `Seconds.text`.
- No emojis or signs like them in the app, use SF Symbols.
- Several players: the bridge names everyone who is playing, `AppModel.choosePlayer` decides who is shown. A player with
  lyrics is held (`hold <pid>`), another one takes over only once its lyrics are found.
- Animations are calm, with ease-out curves. Nothing may jump, and no layout may spill out of the
  window at any size.
- **Nothing waits for an animation.** What was pressed happens at once, and everything else works while something still moves or
  closes. No `sleep` or `asyncAfter` until something is gone, no lock while it moves, and only tidying up in a `completion`, which
  first checks whether something new has started. Opened again or turned round halfway, it goes on from where it is. Windows move
  with `glide` in `WindowController`, never with `setFrame(_:display:animate:)`, which stops the whole app. While
  `windowState.isResizing`, no animation may carry places along (`resizing ? nil : ...`), or they trail behind the window. What comes and
  goes has its animation on its own transition. The full rule is in the README of AppParts.

## Layout

| Folder | Contents |
| --- | --- |
| `Sources/Elyxar/App` | App delegate (`main.swift`), model, settings, hotkeys, permissions, Sparkle updater, snapshots |
| `Sources/Elyxar/Lyrics` | LRCLIB / NetEase lookups, parsers (LRC, enhanced LRC, TTML, SRT), exporter |
| `Sources/Elyxar/Playback` | Now Playing, Listen & Sync (audio tap + speech), Shazam, artwork cache |
| `Sources/Elyxar/Parts` | Copied from AppParts: settings, About, welcome screens, dates. Not changed here |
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

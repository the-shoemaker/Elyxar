<p align="center">
  <img src="docs/icon.png" width="128" alt="Elyxar icon">
</p>

<h1 align="center">Elyxar</h1>

<p align="center">
  <b>Lyrics for whatever is playing on your Mac.</b><br>
  Word by word, karaoke, duets, a little corner widget. Free and open source.
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/the-shoemaker/Elyxar?label=version" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14.2%2B-blue" alt="macOS 14.2 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-native-lightgrey" alt="Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="https://nsbmedia.ch/apps/elyxar">Website</a>
</p>

<p align="center">
  <img src="docs/screenshots/hero.png" alt="Elyxar showing word-synced lyrics next to the player">
</p>

Play a song in Apple Music, Spotify, a YouTube tab or any other app that shows up in Control Center's
Now Playing. Elyxar finds the lyrics and follows along, line by line or word by word. There's no
account and nothing to set up. It's a 4 MB native app that opens instantly and uses almost no CPU
while it waits for the next line.

> The screenshots use *Leave It Running* by *Halden Row*, a song that doesn't exist.
> Its lyrics are in [`assets/demo/leave-it-running.lrc`](assets/demo/leave-it-running.lrc) if you want to try the file import.

## Install

**Homebrew**

```sh
brew tap the-shoemaker/tap
brew trust --cask the-shoemaker/tap/elyxar
brew install --cask the-shoemaker/tap/elyxar
```

The second line is for current versions of Homebrew, which ask before they use a tap that isn't their own.

**Or download** the latest `Elyxar-x.y.z.zip` from [Releases](../../releases/latest), unzip it and move
Elyxar to Applications. Every release is signed and notarized by Apple, and Elyxar updates itself
(you can turn that off on the About page in Settings).

Requires macOS 14.2 or later on an Apple silicon Mac.

On first launch Elyxar asks for two things, both only for Listen & Sync: system audio recording, so it
can hear what's playing, and Apple's speech recognition. Lyrics work without either.

## Features

### It follows everything

Elyxar reads the system's Now Playing session, so it works with any player: Apple Music,
Spotify, YouTube in a browser, Electron players. Play, pause, skip and
seek work from Elyxar too, whichever app is playing.

### Lyrics that sing along

<img src="docs/screenshots/scroll.png" width="49%" align="right" alt="Scroll mode">

- **By word**: each syllable lights up as it's sung, with a soft sweep instead of hard jumps.
- **By line**: the current line is bright. Lines further away get dimmer and softly blurred, so the
  edges fade out instead of stopping.
- **Scroll freely** and Elyxar stops following. Press Resync, or keep reading: when the song
  catches up with where you are, it picks you up again.
- **Click a line** to jump there. **↑ / ↓** step line by line (global shortcuts available too).
- **Instrumental breaks** show three breathing dots that fill up and tell you when singing starts.

<br clear="right">

### Karaoke mode

<img src="docs/screenshots/karaoke.png" alt="Karaoke mode">

Two lines at a time, with the next two waiting below. When a pair is done it fades away and
the next one slides up. No constant scrolling, just what you need to sing.

### Duets and backing vocals

When the lyrics know who sings what (TTML from Apple-style sources, or `v1:` / `v2:` in enhanced
LRC), the lead stays on the left, the second voice moves to the right, and lines sung together
sit in the middle. Backing vocals (`[bg:]`, TTML `x-bg`, or a trailing "(ooh yeah)") appear
smaller under the main line.

### Not synced, when you'd rather read

<img src="docs/screenshots/not-synced.png" width="49%" align="right" alt="Not synced mode">

Switch to **Not Synced** and the lyrics become a plain, bright list you scroll yourself, with
breaks where the music pauses. The arrow keys move one line at a time.

<br clear="right">

### Always in sync

- **Per-song timing**: nudge the lyrics with − / + and Elyxar remembers it for that song.
- **Listen & Sync**: Elyxar listens to the playing audio for a few seconds, recognizes the sung
  words on your Mac, and lines the lyrics up. It can do this automatically for every new song, and
  it never overrides a correction you made yourself.
- **Shazam**: identify a song no player reports, or get the exact position of one that does.
- **Your own files**: drop an LRC, enhanced LRC, TTML, SRT or text file on the window.
  Elyxar remembers it for that song.

### Make it yours

<img src="docs/screenshots/translucent.png" width="49%" alt="Translucent background">
<img src="docs/screenshots/player.png" width="49%" alt="Player on hover">

- Background darkness from solid black to nothing, plus a real background blur.
- **Keep on top**, **click-through** (the buttons stay usable), window buttons and player only on hover.
- **Widget mode**: a small floating strip that snaps to screen corners, with its own size,
  darkness and text size.
- Covers missing or blurry? Elyxar finds a high-quality one and caches it.
- Global shortcuts for keep on top, click-through, widget mode, play and pause, resync and stepping
  through lines. A toggle can switch back by itself after a few seconds, handy for a quick click-through.

<p align="center">
  <img src="docs/screenshots/widget.png" width="49%" alt="Widget mode">
  <img src="docs/screenshots/options.png" width="23%" alt="Options">
</p>

### Settings

Everything lives in one Settings window (⌘,) with a search field and a sidebar: General, Lyrics, Appearance,
Shortcuts, Covers, Permissions and About, which also has updates and what every version brought. Elyxar
speaks English and German and follows the language of your Mac. The window and the widget remember their own look, so you can have a big,
dark window at your desk and a small, see-through widget in the corner. The options button in the
lyrics window keeps the quick stuff close: sync mode, text size, timing and Listen & Sync.

If something is off, **Lyrics File** in the options exports the current lyrics (with word timing)
or imports your own.

## Where lyrics come from

1. **[LRCLIB](https://lrclib.net)**, a free and open lyrics database, including its word-timed `lyricsfile` records.
2. **NetEase Cloud Music**'s public lyrics endpoint as a fallback, with strict matching.
3. Files you import.

Elyxar picks the record that matches *your* version of the song (by length, album, and words like
live, remix or acoustic). It also cleans up browser titles like "Artist - Song (Official Video)" and
YouTube artist names like "Artist - Topic". If something without
lyrics starts in another app, your song stays: Elyxar only changes over once it has found lyrics for the
new one. If a lookup fails because the network hiccups, it
quietly tries again a few times while the song plays.

Most online lyrics don't say who sings which line, so duet layout appears only when the source
includes it. If you find a song with wrong or missing lyrics, contributing to LRCLIB fixes it for everyone.

## Privacy

- No accounts, no analytics, no tracking.
- Network requests: lyrics lookups (LRCLIB, NetEase), cover lookups (iTunes Search, optional),
  Shazam when you ask for it. If you allow it in the welcome, also the update check (GitHub), and
  once a day at most a look for notices about important updates and new features (nsbmedia.ch, which
  sees your IP address and the name of the file). Check Automatically under About turns both on or off.
- Listen & Sync recognizes the words on your Mac. For languages macOS can't do there, it uses Apple's
  servers. The sound is never stored.

The [full privacy policy](https://nsbmedia.ch/datenschutz/elyxar) is on the website, in German and English.

## Build from source

Requires macOS 14.2 or later and full Xcode (the Command Line Tools alone lack SwiftUI's macro plugin).
Build with the newest Xcode you have: the app picks up the current macOS design from its SDK.

```sh
scripts/build.sh          # builds and installs ~/Applications/Elyxar.app
scripts/build.sh --run    # ... and launches it
scripts/build.sh --clean  # deletes the build cache
```

Build products live in `~/Library/Caches/Elyxar-build`, never in the project folder.
`ELYXAR_SIGN_IDENTITY` picks a signing identity. Sign with a stable identity (not ad hoc) to keep
macOS permissions across rebuilds.

Releasing (signing, notarization, appcast, Homebrew) is described in [RELEASING.md](RELEASING.md).

### How it works

| Piece | What it does |
| --- | --- |
| `Bridge/` | Since macOS 15.4, MediaRemote only answers Apple-signed processes. Elyxar runs `/usr/bin/perl` (a platform binary) loading a small Swift dylib that streams Now Playing changes as JSON lines and takes commands on stdin. It's event-driven and exits with the app. |
| `Lyrics/` | LRCLIB and NetEase lookups with version-aware scoring; parsers for LRC (word tags, voices, `[bg:]`, `[offset:]`), TTML, SRT and LRCLIB lyricsfile; per-song memory for offsets and files. |
| `Playback/` | Now Playing, audio sync (Core Audio process tap + on-device speech recognition), Shazam, cover cache. |
| `Parts/` | Settings, About and welcome screens shared with other apps. |
| `Views/` | SwiftUI: scroll, karaoke and plain renderers, players, options, the Settings window. |

Developer aids: `Elyxar --lookup "Title" "Artist" [duration] [album]` prints what would be shown;
`Elyxar --parse file.lrc` tests a lyrics file; `ELYXAR_SNAPSHOT_DIR=... ELYXAR_SNAPSHOT_STYLE=readme`
renders the screenshots above.

## Known limits

- Apple silicon only for now.
- Lyrics come from community databases. Rare songs may have none, or only plain text without timing.
- Some players report their position late or roughly. Listen & Sync or the − / + timing buttons fix that.

## Support

Found a bug or a song that won't sync? [Open an issue](../../issues) with the song, the player
you used and what you expected. Wrong lyrics are best fixed on [LRCLIB](https://lrclib.net), which
helps everyone.

## License

[MIT](LICENSE). Lyrics belong to their authors and are provided by LRCLIB and its contributors.

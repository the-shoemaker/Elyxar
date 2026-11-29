# Archive

## iOS app (shelved)

A working iPhone version of Elyxar: the same lyrics engine and views as the Mac app, Apple Music
following, Shazam listening for other apps, portrait and landscape, and a demo song.

It's shelved because iOS doesn't let apps see what other apps are playing (only Apple Music is
readable), so it can't match the Mac app's "works with any player".

To build it: `brew install xcodegen`, put `DEVELOPMENT_TEAM = <your team id>` in
`archive/iOS/Signing.local.xcconfig`, then run `archive/build-ios.sh` with an iPhone connected.

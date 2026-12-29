import SwiftUI

/// What About says about Elyxar. The page itself is `PartAbout`, the same in every app.
struct AboutPage: View {
    let page: String
    @ObservedObject private var updater = Updater.shared

    var body: some View { PartAbout(Self.elyxar, page: page, updates: updates) }

    /// Builds without a feed or update key have no updater, and then no card for it.
    private var updates: PartUpdates? {
        guard updater.isAvailable else { return nil }
        return PartUpdates(available: updater.available, lastChecked: updater.lastCheck, automatic: $updater.automaticallyChecks,
                           installs: $updater.automaticallyInstalls, check: updater.checkForUpdates)
    }

    private static let source = URL(string: "https://github.com/the-shoemaker/Elyxar")!
    private static func licence(_ name: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Licences").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    private static let elyxar = PartApp(
        name: "Elyxar", icon: Image(nsImage: NSApp.applicationIconImage),
        glow: [Color(red: 0.33, green: 0.27, blue: 0.62), Color(red: 0.86, green: 0.42, blue: 0.46)], // dusk, as in the icon
        // What the app sends where, in words anybody understands.
        privacy: [
            .init("On your Mac", "Elyxar has no account, no ads and no tracking. Your settings, timings, imported files, found lyrics and covers stay on this Mac."),
            .init("Lyrics", "To find lyrics, the title, artist, album and length of the song that’s playing are sent to LRCLIB, and the title and artist to NetEase Cloud Music."),
            .init("Covers", "When a player has no cover or only a blurry one, Elyxar looks for a better one in Apple’s iTunes catalog, by title and artist. You can turn that off under Covers."),
            .init("Listen & Sync", "Elyxar listens to the song for a few seconds and compares the words with the lyrics. macOS recognizes the words on this Mac. Only for languages it can’t do here does it use Apple’s servers. The sound is never stored."),
            .init("Shazam", "Only when you ask for it: a fingerprint of the sound, not the sound itself, goes to Apple’s Shazam to recognize the song."),
            .init("Updates", "If you allow it, Elyxar asks GitHub once a day whether there’s a new version. You can turn that on and off on the About page."),
            .init("Notices", "Once a day at most, when you open Elyxar, it looks for notices about important updates and new features on nsbmedia.ch. The server receives your IP address and the name of the file, nothing else about you or your Mac. This stops too when you turn off Check Automatically."),
        ],
        policy: URL(string: "https://nsbmedia.ch/datenschutz/elyxar"),
        credits: [
            .init("LRCLIB", "Most lyrics come from here: a free, open database anyone can add to.", terms: "Lyrics belong to their authors", url: URL(string: "https://lrclib.net")),
            .init("NetEase Cloud Music", "Asked when LRCLIB has nothing, or nothing as well timed.", terms: "Lyrics belong to their authors", url: URL(string: "https://music.163.com")),
            .init("Sparkle", "Finds and installs updates.", terms: "MIT License, with parts under BSD style licences", url: URL(string: "https://sparkle-project.org"), licence: licence("Sparkle")),
            .init("Elyxar", "The source code of this app is open.", terms: "MIT License", url: source, licence: licence("Elyxar")),
        ],
        releases: Releases.all,
        support: URL(string: "https://github.com/the-shoemaker/Elyxar/issues"), source: source)
}

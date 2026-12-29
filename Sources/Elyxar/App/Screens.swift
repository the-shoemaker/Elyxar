import AppKit
import SwiftUI

/// What the shared screens (`Parts/AppScreens.swift`) say about Elyxar, and when they may appear.
@MainActor
enum Screens {
    static let shared = AppScreens(about: .init(
        id: "elyxar", name: "Elyxar", icon: Image(nsImage: NSApp.applicationIconImage),
        line: String(localized: "Lyrics for whatever is playing, in any app."),
        points: [
            .init("music.note.list", String(localized: "Works With Any Player"), String(localized: "Spotify, Apple Music or a browser tab. Just press play.")),
            .init("text.word.spacing", String(localized: "In Time With the Song"), String(localized: "Line by line or word by word, as a list or as karaoke.")),
            .init("macwindow.on.rectangle", String(localized: "As Big or Small as You Like"), String(localized: "A window on your desk, or a small widget in the corner.")),
        ],
        permissions: [
            permission(.speech, String(localized: "Finds the sung words, so late or early lyrics line up by themselves.")),
            permission(.audio, String(localized: "Lets Elyxar hear the song for a few seconds. The sound is never stored.")),
        ],
        update: { Updater.shared.checkForUpdates() },
        mayShow: {
            !AudioSync.shared.isListening && !ShazamIdentifier.shared.isListening
                && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.fullScreen) }
        },
        // One switch for both: without automatic update checks nothing is looked up either.
        mayFetch: { Updater.shared.automaticallyChecks },
        automaticUpdates: automaticUpdates,
        level: .floating)) // the lyrics window may be kept on top, and these must not open behind it

    /// The welcome asks new people about it. Nil without a feed, then there is no question.
    private static var automaticUpdates: (isOn: @MainActor () -> Bool, set: @MainActor (Bool) -> Void)? {
        guard Updater.shared.isAvailable else { return nil }
        return (isOn: { Updater.shared.automaticallyChecks }, set: { Updater.shared.automaticallyChecks = $0 })
    }

    private static let listenKey = "listenOnceAllowed"

    /// Whether Elyxar was here before. Has to be asked before anything writes its defaults.
    static func usedBefore() -> Bool {
        ["onboardingDone", "SUHasLaunchedBefore", "frame.window", "frame.widget"].contains { UserDefaults.standard.object(forKey: $0) != nil }
    }

    static func start(isNewUser: Bool) {
        // The permission for the sound may need a restart in the middle of the welcome. This is after it.
        listenIfAllowed()
        if isNewUser { UserDefaults.standard.set(true, forKey: listenKey) }
        shared.start(isNewUser: isNewUser) {
            listenIfAllowed()
            UserDefaults.standard.removeObject(forKey: listenKey)
        }
    }

    /// Who allows both in the welcome wants the lyrics lined up.
    private static func listenIfAllowed() {
        guard UserDefaults.standard.bool(forKey: listenKey), Permissions.shared.allGranted else { return }
        Settings.shared.autoSyncListening = true
        UserDefaults.standard.removeObject(forKey: listenKey)
    }

    private static func permission(_ kind: Permissions.Kind, _ reason: String) -> AppPermission {
        AppPermission(id: kind.rawValue, symbol: kind.symbol, title: kind.title, reason: reason, isOptional: true, pane: kind.settingsAnchor,
            askAgain: { await Permissions.shared.resetAndRequest(kind) },
            status: {
                Permissions.shared.refresh()
                switch Permissions.shared.states[kind] ?? .notAsked {
                case .granted: return kind == .audio && Permissions.shared.restartSuggested ? .needsRestart : .allowed
                case .denied: return .denied
                case .notAsked: return .notAsked
                }
            },
            request: { await withCheckedContinuation { done in Permissions.shared.request(kind) { done.resume() } } })
    }
}

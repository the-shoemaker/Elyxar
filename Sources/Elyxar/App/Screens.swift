import AppKit
import Combine
import SwiftUI

/// What the shared screens (`Views/AppScreens.swift`) say about Elyxar, and when they may appear.
@MainActor
enum Screens {
    static let shared = AppScreens(about: .init(
        id: "elyxar", name: "Elyxar", icon: Image(nsImage: NSApp.applicationIconImage),
        line: "Lyrics for whatever is playing, in any app.",
        points: [
            .init("music.note.list", "Works With Any Player", "Spotify, Apple Music or a browser tab. Just press play."),
            .init("text.word.spacing", "In Time With the Song", "Line by line or word by word, as a list or as karaoke."),
            .init("macwindow.on.rectangle", "As Big or Small as You Like", "A window on your desk, or a small widget in the corner."),
        ],
        permissions: [
            permission(.speech, "Finds the sung words, so late or early lyrics line up by themselves."),
            permission(.audio, "Lets Elyxar hear the song for a few seconds. The sound is never stored."),
        ],
        update: { Updater.shared.checkForUpdates() },
        mayShow: {
            !AudioSync.shared.isListening && !ShazamIdentifier.shared.isListening
                && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.fullScreen) }
        },
        // One switch for both: without automatic update checks nothing is looked up either.
        mayFetch: { Updater.shared.automaticallyChecks }))

    private static let listenKey = "listenOnceAllowed"
    private static var raise: AnyCancellable?

    /// Whether Elyxar was here before. Has to be asked before anything writes its defaults.
    static func usedBefore() -> Bool {
        ["onboardingDone", "SUHasLaunchedBefore", "frame.window", "frame.widget"].contains { UserDefaults.standard.object(forKey: $0) != nil }
    }

    static func start(isNewUser: Bool) {
        // The lyrics window may be kept on top, and these must not open behind it.
        raise = shared.$screen.receive(on: RunLoop.main).sink { screen in
            guard screen != nil else { return }
            NSApp.windows.first { $0.contentView is NSHostingView<AppScreenView> && $0.isVisible }?.level = .floating
        }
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

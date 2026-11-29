import AppKit
import Sparkle

/// In-app updates via Sparkle: GitHub releases + a signed appcast.
/// Builds without a configured feed or update key (local dev builds) simply have no updater.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private var controller: SPUStandardUpdaterController?
    @Published var automaticallyChecks = false {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    var isAvailable: Bool { controller != nil }

    private init() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] is String, info["SUPublicEDKey"] is String else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
    }

    func start() { _ = controller }

    func checkForUpdates() {
        if let controller {
            controller.checkForUpdates(nil)
        } else {
            let alert = NSAlert()
            alert.messageText = "Updates aren’t set up in this build"
            alert.informativeText = "Builds from source don’t check for updates. Download Elyxar from its GitHub releases to get them."
            alert.runModal()
        }
    }
}

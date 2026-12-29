import AppKit
import Combine
import Sparkle

/// In-app updates via Sparkle: GitHub releases + a signed appcast.
/// Builds without a configured feed or update key simply have no updater.
@MainActor
final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = Updater()

    private var controller: SPUStandardUpdaterController?
    private var watching: Set<AnyCancellable> = []

    @Published var automaticallyChecks = false {
        didSet { if controller?.updater.automaticallyChecksForUpdates != automaticallyChecks { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks } }
    }
    @Published var automaticallyInstalls = false {
        didSet { if controller?.updater.automaticallyDownloadsUpdates != automaticallyInstalls { controller?.updater.automaticallyDownloadsUpdates = automaticallyInstalls } }
    }
    @Published private(set) var lastCheck: Date?
    /// The version waiting to be installed, if a check found one.
    @Published private(set) var available: String? {
        didSet { SettingsWindow.nav.dots = available == nil ? [] : ["about"] } // the dot on About in the settings
    }

    var isAvailable: Bool { controller != nil }

    private override init() {
        super.init()
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] is String, info["SUPublicEDKey"] is String else { return }
        // Snapshots and other developer runs must not open update windows.
        guard ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_DIR"] == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        automaticallyChecks = controller.updater.automaticallyChecksForUpdates
        automaticallyInstalls = controller.updater.automaticallyDownloadsUpdates
        lastCheck = controller.updater.lastUpdateCheckDate
        // Sparkle's own window has the same switches: follow them. What is delivered here is late and can be older than an answer
        // given in the meantime, so only the current value counts.
        let updater = controller.updater
        updater.publisher(for: \.automaticallyChecksForUpdates).receive(on: RunLoop.main)
            .sink { [weak self] _ in let on = updater.automaticallyChecksForUpdates; if self?.automaticallyChecks != on { self?.automaticallyChecks = on } }.store(in: &watching)
        updater.publisher(for: \.automaticallyDownloadsUpdates).receive(on: RunLoop.main)
            .sink { [weak self] _ in let on = updater.automaticallyDownloadsUpdates; if self?.automaticallyInstalls != on { self?.automaticallyInstalls = on } }.store(in: &watching)
    }

    func start() { _ = controller }

    func checkForUpdates() {
        if let controller {
            controller.checkForUpdates(nil)
        } else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Updates aren’t set up in this build")
            alert.informativeText = String(localized: "Download Elyxar from its GitHub releases to get updates.")
            alert.runModal()
        }
    }

    // MARK: SPUUpdaterDelegate (always called on the main thread)

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        MainActor.assumeIsolated { available = version }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        MainActor.assumeIsolated { available = nil }
    }

    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        let date = updater.lastUpdateCheckDate
        MainActor.assumeIsolated { lastCheck = date }
    }
}

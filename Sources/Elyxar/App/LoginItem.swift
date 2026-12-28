import AppKit
import ServiceManagement

/// Whether macOS opens Elyxar when you log in. The system keeps this, so it is asked rather than remembered.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    @Published private(set) var isOn = false
    /// Switched on here, but still off under System Settings > Login Items.
    @Published private(set) var needsApproval = false
    @Published private(set) var problem: String?
    private var observer: Any?

    private init() {
        refresh()
        // Coming back from System Settings, it may have changed there.
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LoginItem.shared.refresh() }
        }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = String(localized: "macOS didn’t allow the change.")
        }
        refresh()
        if needsApproval { problem = nil }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

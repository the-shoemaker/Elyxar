import SwiftUI

@main
struct ElyxarApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("keepScreenOn") private var keepScreenOn = false

    init() {
        AppModel.shared.start()
        ArtworkCache.schedulePrune()
        if ProcessInfo.processInfo.arguments.contains("-ElyxarDemo") {
            DispatchQueue.main.async { AppModel.shared.startDemo() }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(AppModel.shared)
                .environmentObject(Settings.shared)
                .environmentObject(WindowState.shared)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    let active = phase == .active
                    WindowState.shared.isVisible = active
                    AppModel.shared.sceneBecameActive(active)
                    UIApplication.shared.isIdleTimerDisabled = active && keepScreenOn
                }
                .onChange(of: keepScreenOn) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        }
    }
}

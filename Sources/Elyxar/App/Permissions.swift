import AppKit
import Speech

/// Status and requests for the two permissions auto-sync needs.
/// Both are optional: lyrics and playback work without them.
@MainActor
final class Permissions: ObservableObject {
    static let shared = Permissions()

    enum Kind: String, CaseIterable, Identifiable {
        case speech, audio
        var id: String { rawValue }
        var title: String { self == .speech ? String(localized: "Speech Recognition") : String(localized: "System Audio Recording") }
        var detail: String {
            self == .speech ? String(localized: "Recognises sung words on this Mac.") : String(localized: "Lets Elyxar hear the music to line up lyrics.")
        }
        var symbol: String { self == .speech ? "waveform.and.mic" : "speaker.wave.2" }
        var tccService: String { self == .speech ? "kTCCServiceSpeechRecognition" : "kTCCServiceAudioCapture" }
        var tccutilName: String { self == .speech ? "SpeechRecognition" : "AudioCapture" }
        var settingsAnchor: String { self == .speech ? "Privacy_SpeechRecognition" : "Privacy_AudioCapture" }
    }

    enum State { case granted, denied, notAsked }

    @Published private(set) var states: [Kind: State] = [:]
    /// Set after the user granted something in System Settings: macOS often needs a relaunch.
    @Published var restartSuggested = false

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
    private let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY)
    private var observer: Any?

    private init() {
        refresh()
        // Re-check whenever Elyxar comes back (e.g. from System Settings).
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Permissions.shared.refresh() }
        }
    }

    var allGranted: Bool { Kind.allCases.allSatisfy { states[$0] == .granted } }

    func refresh() {
        var next: [Kind: State] = [:]
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: next[.speech] = .granted
        case .denied, .restricted: next[.speech] = .denied
        default: next[.speech] = .notAsked
        }
        next[.audio] = preflight(.audio)
        if let old = states[.audio], old != .granted, next[.audio] == .granted { restartSuggested = true }
        states = next
    }

    private func preflight(_ kind: Kind) -> State {
        guard let tcc, let symbol = dlsym(tcc, "TCCAccessPreflight") else { return .notAsked }
        switch unsafeBitCast(symbol, to: Preflight.self)(kind.tccService as CFString, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .notAsked
        }
    }

    /// Shows the system prompt (only possible while not yet decided).
    func request(_ kind: Kind, completion: (() -> Void)? = nil) {
        switch kind {
        case .speech:
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async { self.refresh(); completion?() }
            }
        case .audio:
            if let tcc, let symbol = dlsym(tcc, "TCCAccessRequest") {
                unsafeBitCast(symbol, to: Request.self)(kind.tccService as CFString, nil) { _ in
                    DispatchQueue.main.async { self.refresh(); completion?() }
                }
            } else {
                // Fallback: starting a tap triggers the prompt.
                if let probe = try? SystemAudioCapture(handler: { _ in }) {
                    try? probe.start()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { probe.stop(); self.refresh(); completion?() }
                } else {
                    completion?()
                }
            }
        }
    }

    /// Clears a stuck/denied decision so macOS asks again, then asks.
    func resetAndRequest(_ kind: Kind) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", kind.tccutilName, Bundle.main.bundleIdentifier ?? "app.elyxar.Elyxar"]
        process.terminationHandler = { _ in
            DispatchQueue.main.async { self.refresh(); self.request(kind) }
        }
        try? process.run()
    }

    func openSettings(_ kind: Kind) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind.settingsAnchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func requestAll() {
        request(.speech) { self.request(.audio) }
    }

    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; /usr/bin/open \"\(path)\""]
        try? task.run()
        NSApp.terminate(nil)
    }
}

import AppKit
import Speech
import SwiftUI

/// Status and requests for the two permissions auto-sync needs.
/// Both are optional: lyrics and playback work without them.
@MainActor
final class Permissions: ObservableObject {
    static let shared = Permissions()

    enum Kind: String, CaseIterable, Identifiable {
        case speech, audio
        var id: String { rawValue }
        var title: String { self == .speech ? "Speech Recognition" : "System Audio Recording" }
        var detail: String {
            self == .speech ? "Recognises sung words on this Mac." : "Lets Elyxar hear the music to line up lyrics."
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

/// Permission rows with one obvious action each, plus recheck / restart.
struct PermissionsView: View {
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Permissions.Kind.allCases) { kind in
                row(kind)
            }
            HStack(spacing: 14) {
                Button {
                    permissions.refresh()
                } label: { Label("Recheck", systemImage: "arrow.clockwise") }
                Button {
                    Permissions.relaunch()
                } label: { Label("Restart Elyxar", systemImage: "power") }
                .foregroundStyle(permissions.restartSuggested ? Color.white : Color.white.opacity(0.7))
                Spacer()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.7))
            .padding(.top, 2)
            if permissions.restartSuggested {
                Text("Permission granted. Restart Elyxar so macOS applies it.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    @ViewBuilder
    private func row(_ kind: Permissions.Kind) -> some View {
        let state = permissions.states[kind] ?? .notAsked
        HStack(spacing: 10) {
            Image(systemName: kind.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color(white: 0.18)))
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 13, weight: .medium))
                Text(statusText(state, kind)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 8)
            switch state {
            case .granted:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(.green)
            case .notAsked:
                PillButton(title: "Allow", prominent: true) { permissions.request(kind) }
            case .denied:
                HStack(spacing: 6) {
                    PillButton(title: "Ask Again", symbol: "arrow.clockwise", prominent: true) { permissions.resetAndRequest(kind) }
                    IconButton(symbol: "arrow.up.forward.app", size: 12, help: "Open in System Settings") { permissions.openSettings(kind) }
                }
            }
        }
    }

    private func statusText(_ state: Permissions.State, _ kind: Permissions.Kind) -> String {
        switch state {
        case .granted: return "Allowed"
        case .denied: return "Off. Ask again, or turn it on in System Settings."
        case .notAsked: return kind.detail
        }
    }
}

/// First launch: what Elyxar does and the optional permissions.
struct OnboardingView: View {
    @ObservedObject private var permissions = Permissions.shared
    let finish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Elyxar").font(.system(size: 20, weight: .bold))
                    Text("Lyrics for whatever is playing, in any app.").font(.system(size: 13)).foregroundStyle(.white.opacity(0.55))
                }
            }
            Text("Lyrics and playback controls work right away. For automatic timing, Elyxar can listen to the music for a few seconds per song. Audio is processed on this Mac and never stored.")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            SectionLabel(title: "Auto-sync permissions (optional)")
            PermissionsView()
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.12)))
            Text("After turning on System Audio Recording in System Settings, use Restart Elyxar. Setup continues here.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Skip") { finish() }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                Spacer()
                PillButton(title: permissions.allGranted ? "Done" : "Continue", prominent: true) {
                    if permissions.allGranted { Settings.shared.autoSyncListening = true }
                    finish()
                }
            }
        }
        .padding(24)
        .frame(width: 440)
        .foregroundStyle(.white)
        .background(Color(white: 0.07))
        .preferredColorScheme(.dark)
    }
}

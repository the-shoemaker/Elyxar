import AVFoundation
import Foundation
import ShazamKit

/// "Identify with Shazam": listens to the system audio (same tap as auto-sync),
/// matches it with ShazamKit, then either syncs the current song exactly
/// (Shazam reports the position in the recording) or shows the identified song
/// with a virtual clock when no player reports it (videos, streams, radio…).
@MainActor
final class ShazamIdentifier: NSObject, ObservableObject {
    static let shared = ShazamIdentifier()

    @Published private(set) var isListening = false
    @Published private(set) var status: String?

    private var session: SHSession?
    private var capture: SystemAudioCapture?
    private var timeout: DispatchWorkItem?

    func identify() {
        guard !isListening else { stop(status: nil); return }
        Permissions.shared.refresh()
        if Permissions.shared.states[.audio] == .denied {
            status = String(localized: "Not identified: system audio access is off")
            return
        }
        let session = SHSession()
        session.delegate = self
        self.session = session
        do {
            let capture = try SystemAudioCapture { buffer in
                session.matchStreamingBuffer(buffer, at: nil)
            }
            try capture.start()
            self.capture = capture
        } catch {
            if Permissions.shared.states[.audio] != .granted { Permissions.shared.request(.audio) }
            status = String(localized: "Not identified: allow System Audio Recording first")
            self.session = nil
            return
        }
        isListening = true
        status = String(localized: "Listening…")
        let work = DispatchWorkItem { [weak self] in self?.stop(status: String(localized: "Not identified: no match found")) }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    func stop(status: String?) {
        timeout?.cancel()
        timeout = nil
        capture?.stop()
        capture = nil
        session = nil
        isListening = false
        self.status = status
    }

    fileprivate func found(title: String, artist: String, offset: TimeInterval, artwork: URL?) {
        guard isListening else { return }
        stop(status: String(localized: "Identified: \(title)"))
        AppModel.shared.applyShazamMatch(title: title, artist: artist, position: offset, artworkURL: artwork)
    }
}

extension ShazamIdentifier: SHSessionDelegate {
    nonisolated func session(_ session: SHSession, didFind match: SHMatch) {
        guard let item = match.mediaItems.first, let title = item.title else { return }
        let artist = item.artist ?? ""
        let offset = item.predictedCurrentMatchOffset
        let artwork = item.artworkURL
        DispatchQueue.main.async {
            ShazamIdentifier.shared.found(title: title, artist: artist, offset: offset, artwork: artwork)
        }
    }

    nonisolated func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        guard let error else { return } // no match yet: keep listening until the timeout
        let message = (error as NSError).localizedDescription
        DispatchQueue.main.async {
            ShazamIdentifier.shared.stop(status: String(localized: "Not identified: \(message)"))
        }
    }
}

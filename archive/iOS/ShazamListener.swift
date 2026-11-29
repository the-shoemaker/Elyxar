import AVFoundation
import ShazamKit

/// Any other app (Spotify, YouTube, the radio): listen with the microphone, let Shazam say which song
/// it is and exactly where, then follow it with our own clock. "Keep Listening" re-checks regularly
/// to catch the next song and stay in time.
@MainActor
final class ShazamListener: NSObject, ObservableObject {
    static let shared = ShazamListener()

    @Published private(set) var isListening = false
    @Published private(set) var status: String?
    @Published var keepListening = UserDefaults.standard.bool(forKey: "shazamKeepListening") {
        didSet {
            UserDefaults.standard.set(keepListening, forKey: "shazamKeepListening")
            if keepListening { if !isListening { identify() } } else { repeatWork?.cancel() }
        }
    }

    private let engine = AVAudioEngine()
    private var session: SHSession?
    private var timeout: DispatchWorkItem?
    private var repeatWork: DispatchWorkItem?

    func identify() {
        guard !isListening else { stop(status: nil); return }
        repeatWork?.cancel()
        AVAudioApplication.requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    self.status = "Not identified: microphone access is off (Settings › Elyxar)"
                    return
                }
                self.startListening()
            }
        }
    }

    private func startListening() {
        let audio = AVAudioSession.sharedInstance()
        do {
            // Mix with the music instead of stopping it.
            try audio.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try audio.setActive(true)
        } catch {
            status = "Not identified: the microphone isn't available"
            return
        }
        let session = SHSession()
        session.delegate = self
        self.session = session
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, time in
            session.matchStreamingBuffer(buffer, at: time)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            status = "Not identified: the microphone isn't available"
            return
        }
        isListening = true
        status = "Listening…"
        let work = DispatchWorkItem { [weak self] in self?.stop(status: "Not identified: no match found") }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    func stop(status: String?) {
        timeout?.cancel()
        timeout = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        session = nil
        if isListening { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        isListening = false
        self.status = status
        scheduleRepeat()
    }

    private func scheduleRepeat() {
        repeatWork?.cancel()
        guard keepListening else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.keepListening, !self.isListening else { return }
            self.identify()
        }
        repeatWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    fileprivate func found(title: String, artist: String, offset: TimeInterval, artwork: URL?) {
        guard isListening else { return }
        stop(status: "Identified: \(title)")
        AppModel.shared.applyShazamMatch(title: title, artist: artist, position: offset, artworkURL: artwork)
    }
}

extension ShazamListener: SHSessionDelegate {
    nonisolated func session(_ session: SHSession, didFind match: SHMatch) {
        guard let item = match.mediaItems.first, let title = item.title else { return }
        let artist = item.artist ?? ""
        let offset = item.predictedCurrentMatchOffset
        let artwork = item.artworkURL
        DispatchQueue.main.async {
            ShazamListener.shared.found(title: title, artist: artist, offset: offset, artwork: artwork)
        }
    }

    nonisolated func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        guard let error else { return } // no match yet: keep listening until the timeout
        let message = error.localizedDescription
        DispatchQueue.main.async { ShazamListener.shared.stop(status: "Not identified: \(message)") }
    }
}

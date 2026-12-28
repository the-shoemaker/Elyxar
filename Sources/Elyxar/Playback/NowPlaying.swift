import AppKit
import Foundation

/// Runs the Now Playing bridge (`/usr/bin/perl bridge.pl libElyxarBridge.dylib`)
/// and turns its JSON lines into `Playback` updates. Event driven, no polling.
@MainActor
final class NowPlayingService {
    var onUpdate: ((Playback?) -> Void)?
    var onArtwork: ((NSImage?) -> Void)?
    var onOthers: (([OtherPlayer]) -> Void)?

    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var restartDelay: TimeInterval = 0.5
    private var stopped = false
    private var lastTrackKey = ""
    private var held: Int?

    /// Stays with this player whatever else starts, or goes back to whoever is playing.
    func hold(_ pid: Int?) {
        guard pid != held else { return }
        held = pid
        sendHold()
    }

    private func sendHold() { send(held.map { "hold \($0)" } ?? "release") }

    private var bridgePaths: (script: String, library: String)? {
        let bundle = Bundle.main
        let candidates = [bundle.resourceURL, bundle.privateFrameworksURL, bundle.executableURL?.deletingLastPathComponent()].compactMap { $0 }
        var script: String?, library: String?
        for dir in candidates {
            let s = dir.appendingPathComponent("bridge.pl").path
            let l = dir.appendingPathComponent("libElyxarBridge.dylib").path
            if script == nil, FileManager.default.fileExists(atPath: s) { script = s }
            if library == nil, FileManager.default.fileExists(atPath: l) { library = l }
        }
        guard let script, let library else { return nil }
        return (script, library)
    }

    func start() {
        stopped = false
        guard process == nil, let paths = bridgePaths else {
            if bridgePaths == nil { NSLog("Elyxar: bridge files missing from bundle") }
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [paths.script, paths.library]
        let stdout = Pipe(), stdin = Pipe()
        process.standardOutput = stdout
        process.standardInput = stdin
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.bridgeEnded() }
        }
        do {
            try process.run()
            self.process = process
            self.input = stdin.fileHandleForWriting
            if held != nil { sendHold() } // a restarted bridge doesn't know
        } catch {
            NSLog("Elyxar: could not start bridge: \(error)")
        }
    }

    func stop() {
        stopped = true
        try? input?.close()
        process?.terminate()
        process = nil
    }

    private func bridgeEnded() {
        process = nil
        input = nil
        guard !stopped else { return }
        let delay = restartDelay
        restartDelay = min(restartDelay * 2, 10)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.start() }
    }

    func send(_ command: String) {
        guard let input else { return }
        try? input.write(contentsOf: Data((command + "\n").utf8))
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            handle(object)
        }
        if buffer.count > 40_000_000 { buffer.removeAll() }
    }

    private func handle(_ o: [String: Any]) {
        restartDelay = 0.5
        defer { onOthers?(others(in: o)) }
        guard o["error"] == nil else { onUpdate?(nil); return }
        let title = (o["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            lastTrackKey = ""
            onUpdate?(nil)
            onArtwork?(nil)
            return
        }
        let duration = o["duration"] as? Double ?? 0
        let track = TrackInfo(title: title, artist: (o["artist"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                              album: o["album"] as? String ?? "", duration: duration.isFinite ? duration : 0,
                              bundle: o["bundle"] as? String)
        let playing = o["playing"] as? Bool ?? false
        var rate = o["rate"] as? Double ?? (playing ? 1 : 0)
        if playing && rate <= 0 { rate = 1 }
        if !playing { rate = 0 }
        let now = Date(timeIntervalSince1970: o["now"] as? Double ?? Date().timeIntervalSince1970)
        var sampled = (o["timestamp"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? now
        if sampled > now.addingTimeInterval(1) || now.timeIntervalSince(sampled) > 60 * 60 * 6 { sampled = now }
        var elapsed = o["elapsed"] as? Double ?? 0
        if !playing {
            // Paused: the stored elapsed is the position; freeze at the sample.
            sampled = now
        } else if now.timeIntervalSince(sampled) < 0 {
            sampled = now
        }
        if !elapsed.isFinite { elapsed = 0 }

        let playback = Playback(track: track, elapsed: elapsed, sampledAt: sampled, rate: rate, isPlaying: playing,
                                appName: o["appName"] as? String, bundle: o["bundle"] as? String, pid: o["pid"] as? Int)

        let trackKey = "\(title)|\(track.artist)"
        let changed = trackKey != lastTrackKey
        lastTrackKey = trackKey
        if let base64 = o["artwork"] as? String, let data = Data(base64Encoded: base64), let image = NSImage(data: data) {
            onArtwork?(image)
        } else if changed, o["artworkSame"] == nil {
            onArtwork?(nil)
        }
        onUpdate?(playback)
    }

    private func others(in o: [String: Any]) -> [OtherPlayer] {
        (o["others"] as? [[String: Any]] ?? []).compactMap { other in
            guard let pid = other["pid"] as? Int, let title = (other["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
            let track = TrackInfo(title: title, artist: (other["artist"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                                  album: other["album"] as? String ?? "", duration: other["duration"] as? Double ?? 0,
                                  bundle: (other["bundle"] as? String).flatMap { $0.isEmpty ? nil : $0 })
            return OtherPlayer(track: track, pid: pid, preferred: other["preferred"] as? Bool ?? false)
        }
    }
}

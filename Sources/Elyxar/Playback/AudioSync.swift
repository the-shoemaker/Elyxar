import AppKit
import SwiftUI
import AVFoundation
import CoreAudio
import Foundation
import NaturalLanguage
import Speech

/// Auto-offset by listening: captures system audio output (Core Audio process tap,
/// "System Audio Recording" permission), transcribes a few seconds on-device and
/// aligns the recognised words to the lyric timeline. Runs only briefly, then stops.
@MainActor
final class AudioSync {
    static let shared = AudioSync()

    private var capture: SystemAudioCapture?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var chunkStartPosition: Double?
    private var chunkTimer: Timer?
    private var chunksLeft = 0
    private var deltas: [Double] = []
    private var sessionTrack: String?
    private var pendingStart: DispatchWorkItem?
    private(set) var isListening = false

    private var model: AppModel { AppModel.shared }
    private var heardSignal = false

    enum Permission { case speech, audio }
    /// Set when a permission is missing; the UI offers to open System Settings.
    private(set) var missingPermission: Permission?

    static func openSettings(for permission: Permission) {
        Permissions.shared.openSettings(permission == .speech ? .speech : .audio)
        return
        let anchor = permission == .speech ? "Privacy_SpeechRecognition" : "Privacy_AudioCapture"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Asks for both permissions up front so Elyxar shows up in System Settings.
    func requestPermissions() {
        Permissions.shared.requestAll()
        return
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                if status != .authorized {
                    self.missingPermission = .speech
                    self.model.autoSyncStatus = "Not synced: speech recognition is off"
                    return
                }
                // Creating a tap + starting it triggers the System Audio Recording prompt.
                if let probe = try? SystemAudioCapture(handler: { _ in }) {
                    try? probe.start()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { probe.stop() }
                }
                self.missingPermission = nil
                self.model.objectWillChange.send()
            }
        }
    }

    func trackChanged() {
        stop(status: nil)
        pendingStart?.cancel()
        guard Settings.shared.autoSyncListening else { return }
        // Give the lyrics lookup a moment and let playback settle.
        let work = DispatchWorkItem { [weak self] in self?.start(automatic: true) }
        pendingStart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    /// Starts a listening session (button or automatic).
    func start(automatic: Bool = false) {
        guard !isListening else { return }
        if automatic, let track = model.track {
            // Remembered per song + app: turned off by you, or already measured.
            if TrackMemory.shared.isAutoSyncDisabled(for: track) || abs(TrackMemory.shared.autoOffset(for: track)) > 0.001 { return }
            // You already corrected this song by hand: respect that, don't auto-sync over it.
            if TrackMemory.shared.hasSongOffset(for: track) { return }
        }
        guard let lyrics = model.lyrics, lyrics.isSynced, let playback = model.playback else {
            if !automatic { model.autoSyncStatus = "Not synced: lyrics have no timing" }
            return
        }
        guard playback.isPlaying else {
            if automatic {
                // Try again once playback runs.
                let work = DispatchWorkItem { [weak self] in self?.start(automatic: true) }
                pendingStart = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
            } else { model.autoSyncStatus = "Not synced: play the song first" }
            return
        }
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    self.missingPermission = .speech
                    self.model.autoSyncStatus = "Not synced: speech recognition is off"
                    return
                }
                self.begin(lyrics: lyrics, track: playback.track)
            }
        }
    }

    private func begin(lyrics: Lyrics, track: TrackInfo) {
        let locale = Self.locale(for: lyrics)
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            model.autoSyncStatus = "Not synced: speech recognition unavailable"
            return
        }
        self.recognizer = recognizer
        sessionTrack = track.storageKey
        deltas = []
        chunksLeft = 4
        isListening = true
        listenStarted = Date()
        progressTimer?.invalidate()
        model.listenProgress = 0
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let started = self.listenStarted else { return }
                // ~4 listening rounds of ~10s; ease towards the end so it never looks stuck.
                let x = Date().timeIntervalSince(started) / 40
                self.model.listenProgress = min(1 - exp(-3 * x), 0.97)
            }
        }
        model.autoSyncStatus = "Listening…"
        do {
            let capture = try SystemAudioCapture { [weak self] buffer in
                // Audio thread -> recognizer request (thread-safe append).
                self?.appendFromAudioThread(buffer)
            }
            self.capture = capture
            try capture.start()
        } catch {
            missingPermission = .audio
            stop(status: "Not synced: system audio access is off")
            return
        }
        heardSignal = false
        startChunk()
    }

    private nonisolated func appendFromAudioThread(_ buffer: AVAudioPCMBuffer) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let request = self.request else { return }
            if !self.heardSignal, let data = buffer.floatChannelData?[0] {
                for i in stride(from: 0, to: Int(buffer.frameLength), by: 8) where abs(data[i]) > 0.0005 { self.heardSignal = true; break }
            }
            if self.chunkStartPosition == nil {
                // Position of the first sample of this chunk.
                let duration = Double(buffer.frameLength) / buffer.format.sampleRate
                self.chunkStartPosition = (self.model.playback?.position() ?? 0) - duration
            }
            request.append(buffer)
        }
    }

    private func startChunk() {
        guard isListening, let recognizer else { return }
        guard chunksLeft > 0 else { finish(); return }
        chunksLeft -= 1
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        request.taskHint = .dictation
        self.request = request
        chunkStartPosition = nil
        var startPosition: Double?
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let result, result.isFinal else { return }
            let segments = result.bestTranscription.segments.map { ($0.substring, $0.timestamp) }
            DispatchQueue.main.async {
                guard let self, let start = startPosition else { return }
                self.consume(segments: segments, chunkStart: start)
            }
        }
        chunkTimer?.invalidate()
        chunkTimer = Timer.scheduledTimer(withTimeInterval: 9, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                startPosition = self.chunkStartPosition
                self.request?.endAudio()
                self.request = nil
                // Give the recognizer a moment to deliver the final result.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.evaluate() }
            }
        }
    }

    private func consume(segments: [(String, TimeInterval)], chunkStart: Double) {
        guard let lyrics = model.lyrics else { return }
        let words = Self.timedWords(lyrics)
        for (text, timestamp) in segments {
            let key = TrackMatcher.key(text)
            guard key.count >= 3 else { continue }
            let heardAt = chunkStart + timestamp
            // Candidate lyric words with the same spelling within ±25s.
            for word in words where word.key == key && abs(word.time - (heardAt - model.offset)) < 25 {
                deltas.append(heardAt - word.time)
            }
        }
    }

    private func evaluate() {
        guard isListening else { return }
        if !heardSignal, chunksLeft <= 2 { finish(); return }
        guard sessionTrack == model.track?.storageKey, model.isPlaying else { stop(status: nil); return }
        if let offset = Self.consensus(deltas) {
            model.applyAutoOffset(offset)
            stop(status: String(format: "Synced: %+.2fs", -offset))
            return
        }
        startChunk()
    }

    private func finish() {
        if !heardSignal {
            // Silence while playing almost always means the permission was denied.
            missingPermission = .audio
            stop(status: "Not synced: no audio received")
            return
        }
        stop(status: deltas.isEmpty ? "Not synced: no vocals heard" : "Not synced: not confident enough")
    }

    private var listenStarted: Date?
    private var progressTimer: Timer?

    func stop(status: String?) {
        progressTimer?.invalidate()
        progressTimer = nil
        listenStarted = nil
        if model.listenProgress != nil {
            withAnimation(.easeOut(duration: 0.25)) { model.listenProgress = nil }
        }
        chunkTimer?.invalidate()
        chunkTimer = nil
        task?.cancel()
        task = nil
        request = nil
        capture?.stop()
        capture = nil
        isListening = false
        if let status {
            model.autoSyncStatus = status
            // Finished (synced or not): offer the quick timing control so you can fine-tune.
            if status.hasPrefix("Synced") || status.contains("not confident") || status.contains("no vocals") {
                model.showOffsetPill(for: 2.5)
            }
        }
    }

    // MARK: Alignment helpers

    /// The offset that most recognised words agree on (0.25s bins, needs clear support).
    static func consensus(_ deltas: [Double]) -> Double? {
        guard deltas.count >= 3 else { return nil }
        let bin = 0.25
        var histogram: [Int: [Double]] = [:]
        for d in deltas { histogram[Int((d / bin).rounded()), default: []].append(d) }
        // Merge neighbouring bins for robustness.
        var best: (key: Int, values: [Double])?
        for key in histogram.keys {
            let values = (histogram[key - 1] ?? []) + (histogram[key] ?? []) + (histogram[key + 1] ?? [])
            if values.count > (best?.values.count ?? 0) { best = (key, values) }
        }
        guard let best, best.values.count >= 3, Double(best.values.count) >= Double(deltas.count) * 0.3 else { return nil }
        let sorted = best.values.sorted()
        return sorted[sorted.count / 2]
    }

    private struct TimedWord { let key: String; let time: Double }

    private static func timedWords(_ lyrics: Lyrics) -> [TimedWord] {
        var result: [TimedWord] = []
        for line in lyrics.lines {
            if line.hasWords {
                for word in line.words { result.append(TimedWord(key: TrackMatcher.key(word.text), time: word.start)) }
            } else {
                // Spread words across the line duration.
                let parts = line.text.split(whereSeparator: { $0.isWhitespace })
                let span = max(0.3, min(line.end, line.start + 8) - line.start)
                for (i, part) in parts.enumerated() {
                    result.append(TimedWord(key: TrackMatcher.key(String(part)), time: line.start + span * Double(i) / Double(max(parts.count, 1))))
                }
            }
        }
        return result.filter { $0.key.count >= 3 }
    }

    private static func locale(for lyrics: Lyrics) -> Locale {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(lyrics.lines.prefix(30).map(\.text).joined(separator: " "))
        guard let language = recognizer.dominantLanguage?.rawValue else { return Locale(identifier: "en-US") }
        let supported = SFSpeechRecognizer.supportedLocales()
        if let exact = supported.first(where: { $0.identifier.hasPrefix(language) && $0.identifier.contains("US") }) ?? supported.first(where: { $0.identifier.hasPrefix(language) }) {
            return exact
        }
        return Locale(identifier: "en-US")
    }
}

// MARK: - System audio capture (Core Audio process tap, macOS 14.2+)

final class SystemAudioCapture {
    enum CaptureError: Error { case tap(OSStatus), aggregate(OSStatus), io(OSStatus), format }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "elyxar.audio-capture", qos: .userInitiated)
    private let handler: (AVAudioPCMBuffer) -> Void
    private var converter: AVAudioConverter?
    private var inputFormat: AVAudioFormat?
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    init(handler: @escaping (AVAudioPCMBuffer) -> Void) throws {
        self.handler = handler
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        description.name = "Elyxar Sync"
        var tap = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { throw CaptureError.tap(status) }
        tapID = tap

        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &asbd) == noErr,
              let format = AVAudioFormat(streamDescription: &asbd) else { cleanup(); throw CaptureError.format }
        inputFormat = format
        converter = AVAudioConverter(from: format, to: outputFormat)

        let outputUID = Self.defaultOutputUID() ?? ""
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Elyxar Sync",
            kAudioAggregateDeviceUIDKey: "elyxar-sync-" + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var aggregateDevice = AudioObjectID(kAudioObjectUnknown)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateDevice)
        guard aggregateStatus == noErr else { cleanup(); throw CaptureError.aggregate(aggregateStatus) }
        aggregateID = aggregateDevice
    }

    func start() throws {
        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateID, queue) { [weak self] _, inputData, _, _, _ in
            self?.process(inputData)
        }
        guard status == noErr, let proc else { throw CaptureError.io(status) }
        procID = proc
        let started = AudioDeviceStart(aggregateID, proc)
        guard started == noErr else { throw CaptureError.io(started) }
    }

    private func process(_ list: UnsafePointer<AudioBufferList>) {
        guard let inputFormat, let converter,
              let input = AVAudioPCMBuffer(pcmFormat: inputFormat, bufferListNoCopy: list, deallocator: nil),
              input.frameLength > 0 else { return }
        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio + 32)
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, outStatus in
            if consumed { outStatus.pointee = .noDataNow; return nil }
            consumed = true
            outStatus.pointee = .haveData
            return input
        }
        if error == nil, output.frameLength > 0 { handler(output) }
    }

    func stop() { cleanup() }

    private func cleanup() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
            self.procID = nil
        }
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID); aggregateID = AudioObjectID(kAudioObjectUnknown) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID); tapID = AudioObjectID(kAudioObjectUnknown) }
    }

    deinit { cleanup() }

    private static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let value = uid?.takeRetainedValue() else { return nil }
        return value as String
    }
}

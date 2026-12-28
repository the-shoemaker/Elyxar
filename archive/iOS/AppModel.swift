import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum LyricsState: Equatable {
    case nothingPlaying
    case loading
    case found
    case notFound
}

/// What the shared lyrics views need from the window (on iPhone: just whether we're on screen).
@MainActor
final class WindowState: ObservableObject {
    static let shared = WindowState()
    @Published var isVisible = true
    @Published var isLiveResizing = false
}

/// Central state on iPhone: what's playing (Apple Music, or a song Shazam heard), its lyrics, and where we are.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var playback: Playback?
    @Published private(set) var artwork: UIImage?
    @Published private(set) var lyrics: Lyrics? { didSet { if lyrics != oldValue { rows = LyricsRow.build(lyrics) } } }
    @Published private(set) var rows: [LyricsRow] = []
    @Published private(set) var activeRow: Int = -1
    @Published private(set) var activeIndex: Int = -1
    @Published private(set) var state: LyricsState = .nothingPlaying
    @Published private(set) var offset: Double = 0
    @Published var following = true
    @Published private(set) var lineStep: LineStep?
    @Published private(set) var hasLocalFile = false
    @Published private(set) var lyricsKey: String?
    /// The song came from Shazam (no player reports it): no transport controls, our own clock.
    @Published private(set) var shazamOverride = false
    @Published private(set) var dismissedNotFound: Set<String> = []
    @Published var importError: String?

    let music = AppleMusicSource()
    private var currentTrack: TrackInfo?
    private var lookupTask: Task<Void, Never>?
    private var lookupDebounce: DispatchWorkItem?
    private var artworkTask: Task<Void, Never>?
    private var boundaryTimer: Timer?
    private var overrideBaseline: String?

    var track: TrackInfo? { playback?.track }
    var isPlaying: Bool { playback?.isPlaying ?? false }
    var canControl: Bool { playback != nil && !shazamOverride }

    private init() {
        music.onUpdate = { [weak self] playback in self?.apply(playback) }
        music.onArtwork = { [weak self] image in self?.applyArtwork(image) }
    }

    func start() { music.start() }

    func sceneBecameActive(_ active: Bool) {
        if active { music.resume(); updateActiveIndex() } else { music.pause() }
    }

    // MARK: Time

    func lyricsTime(at date: Date = Date()) -> Double {
        (playback?.position(at: date) ?? 0) - offset
    }

    // MARK: Updates

    private func apply(_ new: Playback?) {
        if shazamOverride {
            // Keep the Shazam song until Apple Music plays something (else).
            guard let new, new.isPlaying, new.track.title != overrideBaseline else { return }
            shazamOverride = false
            overrideBaseline = nil
        }
        guard var new else {
            if playback != nil { clearPlayback() }
            return
        }
        if let old = playback, old.track.title == new.track.title, old.isPlaying == new.isPlaying,
           abs(new.position() - old.position()) < 0.35 {
            // Same song, same state, position within jitter: keep our smooth clock.
            new.elapsed = old.elapsed
            new.sampledAt = old.sampledAt
            if new == old { return }
        }
        let previous = currentTrack
        playback = new
        let sameSong = previous.map { $0.title == new.track.title && $0.artist == new.track.artist } ?? false
        if !sameSong {
            currentTrack = new.track
            trackChanged(new.track)
        }
        updateActiveIndex()
    }

    private func clearPlayback() {
        withAnimation(.easeInOut(duration: 0.45)) {
            playback = nil
            currentTrack = nil
            lookupTask?.cancel()
            lyrics = nil
            lyricsKey = nil
            artwork = nil
            state = .nothingPlaying
            activeIndex = -1
            activeRow = -1
        }
        scheduleBoundary()
    }

    private func applyArtwork(_ image: UIImage?) {
        artworkTask?.cancel()
        withAnimation(.easeInOut(duration: 0.4)) { artwork = image }
        guard let track = currentTrack else { return }
        let settings = Settings.shared
        let wanted = image == nil ? settings.fetchCovers : (settings.upgradeCovers && ArtworkCache.isLowQuality(image!))
        guard wanted else { return }
        artworkTask = Task { [weak self] in
            if let cached = await ArtworkCache.load(track) {
                await MainActor.run { self?.showFoundArtwork(cached, for: track) }
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let found = await ArtworkLookup.find(track), !Task.isCancelled else { return }
            ArtworkCache.save(found.data, for: track)
            await MainActor.run { self?.showFoundArtwork(found.image, for: track) }
        }
    }

    private func showFoundArtwork(_ image: UIImage, for track: TrackInfo) {
        guard currentTrack?.storageKey == track.storageKey else { return }
        withAnimation(.easeInOut(duration: 0.6)) { artwork = image }
    }

    private func trackChanged(_ track: TrackInfo) {
        following = true
        offset = TrackMemory.shared.offset(for: track)
        hasLocalFile = TrackMemory.shared.hasLocalLyrics(for: track)
        activeIndex = -1
        activeRow = -1
        if let local = TrackMemory.shared.localLyrics(for: track) {
            lookupTask?.cancel()
            lyrics = local
            lyricsKey = track.storageKey
            state = .found
            return
        }
        scheduleLookup()
    }

    private func scheduleLookup() {
        lookupDebounce?.cancel()
        lookupTask?.cancel()
        state = .loading
        let work = DispatchWorkItem { [weak self] in
            guard let self, let track = self.currentTrack else { return }
            self.loadLyrics(for: track, bypassCache: false)
        }
        lookupDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func loadLyrics(for track: TrackInfo, bypassCache: Bool) {
        lookupTask?.cancel()
        state = .loading
        lookupTask = Task { [weak self] in
            let result = await LyricsProvider.shared.lyrics(for: track, bypassCache: bypassCache)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.currentTrack?.storageKey == track.storageKey else { return }
                if let result {
                    self.lyrics = result
                    self.lyricsKey = track.storageKey
                    self.state = .found
                    self.updateActiveIndex()
                } else {
                    self.state = .notFound
                }
                self.lookupTask = nil
            }
        }
    }

    func retryLookup() {
        guard let track = currentTrack else { return }
        Task { await LyricsProvider.shared.forget(track) }
        loadLyrics(for: track, bypassCache: true)
    }

    var lyricsAreStale: Bool { lyricsKey != nil && lyricsKey != currentTrack?.storageKey }

    var notFoundDismissed: Bool { currentTrack.map { dismissedNotFound.contains($0.storageKey) } ?? false }

    func dismissNotFound() {
        guard let key = currentTrack?.storageKey else { return }
        withAnimation(.easeInOut(duration: 0.3)) { _ = dismissedNotFound.insert(key) }
    }

    // MARK: Shazam

    func applyShazamMatch(title: String, artist: String, position: Double, artworkURL: URL?) {
        let key = TrackMatcher.key(TrackMatcher.baseTitle(title))
        if let current = playback, TrackMatcher.key(TrackMatcher.baseTitle(current.track.title)) == key {
            if shazamOverride {
                // Same song, our own clock: just correct the position.
                var p = current
                p.elapsed = position; p.sampledAt = Date(); p.isPlaying = true; p.rate = 1
                playback = p
            } else {
                // Apple Music reports it too: Shazam's position gives the exact offset.
                setOffset(current.position() - position)
            }
            updateActiveIndex()
            return
        }
        overrideBaseline = playback?.track.title
        shazamOverride = true
        let track = TrackInfo(title: title, artist: artist, album: "", duration: 0, bundle: nil)
        let virtual = Playback(track: track, elapsed: position, sampledAt: Date(), rate: 1, isPlaying: true, appName: "Shazam", bundle: nil)
        withAnimation(.easeInOut(duration: 0.4)) {
            playback = virtual
            currentTrack = track
            artwork = nil
            trackChanged(track)
        }
        if let artworkURL {
            Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: artworkURL), let image = UIImage(data: data) else { return }
                await MainActor.run {
                    guard self?.currentTrack?.title == title else { return }
                    withAnimation(.easeInOut(duration: 0.4)) { self?.artwork = image }
                }
            }
        }
        updateActiveIndex()
    }

    /// A made-up song with word timing, a duet and backing vocals, to try everything without music playing.
    func startDemo() {
        guard let url = Bundle.main.url(forResource: "leave-it-running", withExtension: "lrc"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let demo = LyricsParser.parse(text, duration: 60) else { return }
        overrideBaseline = playback?.track.title
        shazamOverride = true
        let track = TrackInfo(title: "Leave It Running", artist: "Halden Row", album: "Local Time", duration: 60, bundle: nil)
        withAnimation(.easeInOut(duration: 0.4)) {
            playback = Playback(track: track, elapsed: 4, sampledAt: Date(), rate: 1, isPlaying: true, appName: "Demo", bundle: nil)
            currentTrack = track
            artwork = nil
            offset = 0
            following = true
            hasLocalFile = false
            lyrics = demo
            lyricsKey = track.storageKey
            state = .found
        }
        updateActiveIndex()
    }

    var isDemo: Bool { shazamOverride && playback?.appName == "Demo" }

    /// Stop following the Shazam song (back to Apple Music or the empty screen).
    func endShazamSong() {
        shazamOverride = false
        overrideBaseline = nil
        clearPlayback()
        music.refresh()
    }

    // MARK: Active line

    var activeRowIsGap: Bool {
        guard rows.indices.contains(activeRow) else {
            return activeRow < 0 && rows.first.map { if case .gap = $0 { true } else { false } } == true
        }
        if case .gap = rows[activeRow] { return true }
        return false
    }

    func updateActiveIndex() {
        if lyricsAreStale { scheduleBoundary(); return }
        guard let lyrics, lyrics.isSynced else {
            if activeIndex != -1 { activeIndex = -1 }
            if activeRow != -1 { activeRow = -1 }
            scheduleBoundary()
            return
        }
        let time = lyricsTime()
        let index = lyrics.activeIndex(at: time)
        if index != activeIndex { activeIndex = index }
        let row = LyricsRow.activeRow(in: rows, at: time)
        if row != activeRow { activeRow = row }
        scheduleBoundary()
    }

    private func scheduleBoundary() {
        boundaryTimer?.invalidate()
        boundaryTimer = nil
        guard let playback, playback.isPlaying, let lyrics, lyrics.isSynced, activeRow + 1 < rows.count else { return }
        let delay = max(0.01, (rows[activeRow + 1].start - lyricsTime()) / max(playback.rate, 0.01))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateActiveIndex() }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        boundaryTimer = timer
    }

    // MARK: Controls

    func togglePlayPause() {
        guard var p = playback else { return }
        let position = p.position()
        p.isPlaying.toggle(); p.elapsed = position; p.sampledAt = Date(); p.rate = p.isPlaying ? 1 : 0
        playback = p
        if !shazamOverride { p.isPlaying ? music.play() : music.pausePlayback() }
        updateActiveIndex()
    }

    func nextTrack() { if canControl { music.next() } }
    func previousTrack() { if canControl { music.previous() } }

    func seek(to seconds: Double) {
        guard var p = playback else { return }
        let clamped = max(0, p.track.duration > 0 ? min(seconds, p.track.duration - 0.25) : seconds)
        p.elapsed = clamped
        p.sampledAt = Date()
        playback = p
        if !shazamOverride { music.seek(to: clamped) }
        following = true
        updateActiveIndex()
    }

    func seek(toLine index: Int) {
        guard let lyrics, lyrics.lines.indices.contains(index) else { return }
        seek(to: lyrics.lines[index].start + offset + 0.01)
    }

    func resync() {
        following = true
        updateActiveIndex()
    }

    struct LineStep: Equatable {
        let serial: Int
        let delta: Int
    }

    func stepLine(_ delta: Int) {
        guard let lyrics, !lyricsAreStale, !lyrics.instrumental else { return }
        guard lyrics.isSynced, !Settings.shared.syncOff else {
            lineStep = LineStep(serial: (lineStep?.serial ?? 0) + 1, delta: delta)
            return
        }
        var target: Int
        if activeIndex < 0 { target = 0 }
        else if rows.indices.contains(activeRow), case .gap = rows[activeRow], delta < 0 { target = activeIndex }
        else { target = activeIndex + delta }
        seek(toLine: min(max(target, 0), lyrics.lines.count - 1))
    }

    // MARK: Timing

    func setOffset(_ value: Double) {
        offset = (value * 100).rounded() / 100
        if let track = currentTrack { TrackMemory.shared.setOffset(offset, for: track) }
        updateActiveIndex()
    }

    func resetOffset() {
        guard let track = currentTrack else { return }
        TrackMemory.shared.resetOffset(for: track)
        offset = TrackMemory.shared.offset(for: track)
        updateActiveIndex()
    }

    // MARK: Local files

    func useLyricsFile(_ url: URL) {
        guard let track = currentTrack else { importError = "Play a song first, then add its lyrics."; return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let imported = try TrackMemory.shared.importLyrics(from: url, for: track)
            lookupTask?.cancel()
            lyrics = imported
            lyricsKey = track.storageKey
            state = .found
            hasLocalFile = true
            following = true
            updateActiveIndex()
        } catch {
            importError = "Elyxar understands LRC, enhanced LRC, TTML, SRT and plain text files."
        }
    }

    func removeLocalFile() {
        guard let track = currentTrack else { return }
        TrackMemory.shared.removeLocalLyrics(for: track)
        hasLocalFile = false
        loadLyrics(for: track, bypassCache: false)
    }

    static var lyricsFileTypes: [UTType] {
        var types: [UTType] = [.plainText, .xml, .text]
        for ext in ["lrc", "elrc", "ttml", "srt", "yaml", "yml"] { if let t = UTType(filenameExtension: ext) { types.append(t) } }
        return types
    }
}

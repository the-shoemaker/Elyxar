import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum LyricsState: Equatable {
    case nothingPlaying
    case loading
    case found
    case notFound
}

/// Central state: what's playing, its lyrics, and where we are in them.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var playback: Playback? {
        didSet {
            guard playback?.isPlaying != oldValue?.isPlaying || playback?.pid != oldValue?.pid else { return }
            DispatchQueue.main.async { [weak self] in self?.choosePlayer() }
        }
    }
    @Published private(set) var artwork: NSImage?
    @Published private(set) var lyrics: Lyrics? { didSet { if lyrics != oldValue { rows = LyricsRow.build(lyrics) } } }
    @Published private(set) var rows: [LyricsRow] = []
    /// Index into `rows` of the row being sung (-1 before anything starts).
    @Published private(set) var activeRow: Int = -1
    @Published private(set) var state: LyricsState = .nothingPlaying {
        didSet { if state != oldValue { DispatchQueue.main.async { [weak self] in self?.choosePlayer() } } }
    }
    @Published private(set) var activeIndex: Int = -1
    @Published private(set) var offset: Double = 0
    /// False while the user scrolls freely; the view stops following playback.
    @Published var following = true
    /// Line stepping in the unsynced list (arrow keys / shortcuts); the list view scrolls by it.
    @Published private(set) var lineStep: LineStep?
    @Published private(set) var hasLocalFile = false
    @Published var autoSyncStatus: String?

    let nowPlaying = NowPlayingService()
    private var currentTrack: TrackInfo?
    private var lookupTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var boundaryTimer: Timer?
    private var lookedUpWithoutDuration = false

    var track: TrackInfo? { playback?.track }

    private init() {
        nowPlaying.onUpdate = { [weak self] playback in self?.apply(playback) }
        nowPlaying.onArtwork = { [weak self] image in self?.applyArtwork(image) }
        nowPlaying.onOthers = { [weak self] others in self?.othersChanged(others) }
    }

    func start() { nowPlaying.start() }
    func stop() { nowPlaying.stop() }

    /// Developer snapshots: show given data without the bridge.
    func debugInject(_ playback: Playback?, lyrics: Lyrics?, artwork: NSImage?) {
        self.playback = playback
        currentTrack = playback?.track
        self.lyrics = lyrics
        self.artwork = artwork
        state = playback == nil ? .nothingPlaying : (lyrics == nil ? .notFound : .found)
        following = true
        updateActiveIndex()
    }

    // MARK: Time

    /// Song position adjusted by the lyrics offset (positive offset = lyrics later).
    func lyricsTime(at date: Date = Date()) -> Double {
        (playback?.position(at: date) ?? 0) - offset
    }

    var isPlaying: Bool { playback?.isPlaying ?? false }

    // MARK: Updates

    /// Tracks the user closed the "No lyrics" card for (kept for this session).
    @Published private(set) var dismissedNotFound: Set<String> = []
    private var clearWork: DispatchWorkItem?

    func dismissNotFound() {
        guard let key = currentTrack?.storageKey else { return }
        withAnimation(.easeInOut(duration: 0.3)) { _ = dismissedNotFound.insert(key) }
    }

    var notFoundDismissed: Bool { currentTrack.map { dismissedNotFound.contains($0.storageKey) } ?? false }

    /// Restarts the Now Playing bridge and searches again.
    func rescan() {
        misses = [:]
        nowPlaying.stop()
        nowPlaying.start()
        if currentTrack != nil, state != .found { retryLookup() }
    }

    private func clearPlayback() {
        withAnimation(.easeInOut(duration: 0.45)) {
            playback = nil
            currentTrack = nil
            lookupTask?.cancel()
            lyrics = nil
            lyricsKey = nil
            state = .nothingPlaying
            activeIndex = -1
            activeRow = -1
        }
        scheduleBoundary()
    }

    // MARK: Which player to show

    /// Whoever else is playing. They only take over with lyrics, so a video without any doesn't push away a song.
    private var others: [OtherPlayer] = []
    private var misses: [String: Int] = [:]
    private var otherCheck: Task<Void, Never>?
    /// Lyrics found before switching, so the old ones fade straight into them.
    private var readyLyrics: (key: String, lyrics: Lyrics)?

    private func othersChanged(_ new: [OtherPlayer]) {
        guard new != others else { return }
        // A song that just turned up gets its tries, also when it had none earlier.
        for other in new where !others.contains(where: { $0.track.storageKey == other.track.storageKey }) { misses[other.track.storageKey] = nil }
        others = new
        choosePlayer()
    }

    private static func hasWords(_ lyrics: Lyrics?) -> Bool { lyrics.map { !$0.isEmpty && !$0.instrumental } ?? false }

    /// Stays with a player that has lyrics, and looks whether somebody else has some too.
    private func choosePlayer() {
        guard !shazamOverride else { checkOthers(others.filter { $0.preferred && !overrideBaseline.contains($0.track.title) }); return }
        switch state {
        case .found where !lyricsAreStale && Self.hasWords(lyrics):
            if let pid = playback?.pid { nowPlaying.hold(pid) }
            // While the song runs, only what would normally take over is worth a look.
            checkOthers(isPlaying ? others.filter(\.preferred) : others)
        case .loading:
            break // the next song of the same player, or the first one: wait for its answer
        case .found, .notFound, .nothingPlaying:
            nowPlaying.hold(nil)
            checkOthers(others)
        }
    }

    private func checkOthers(_ list: [OtherPlayer]) {
        otherCheck?.cancel()
        otherCheck = nil
        let open = list.filter { misses[$0.track.storageKey, default: 0] < 3 }
        guard !open.isEmpty else { return }
        otherCheck = Task { [weak self] in
            var delay = 0.5 // players often send title and artist a moment apart
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(delay))
                for other in open {
                    guard !Task.isCancelled, let self else { return }
                    guard self.misses[other.track.storageKey, default: 0] < 3 else { continue }
                    var found = TrackMemory.shared.localLyrics(for: other.track)
                    if found == nil { found = await LyricsProvider.shared.lyrics(for: other.track) }
                    guard !Task.isCancelled else { return }
                    if let found, Self.hasWords(found) { self.switchTo(other, lyrics: found); return }
                    self.misses[other.track.storageKey, default: 0] += 1
                }
                guard let self, open.contains(where: { self.misses[$0.track.storageKey, default: 0] < 3 }) else { return }
                delay = 20 // a miss can be a network hiccup
            }
        }
    }

    private func switchTo(_ other: OtherPlayer, lyrics: Lyrics) {
        guard others.contains(other) else { return }
        shazamOverride = false
        overrideBaseline = []
        readyLyrics = (other.track.storageKey, lyrics)
        nowPlaying.hold(other.pid)
    }

    /// Set while showing a song identified by Shazam that no player reports.
    @Published private(set) var shazamOverride = false
    /// What the players reported when Shazam took over.
    private var overrideBaseline: Set<String> = []

    /// Shazam found `title` at `position` seconds into the recording.
    func applyShazamMatch(title: String, artist: String, position: Double, artworkURL: URL?) {
        let key = TrackMatcher.key(TrackMatcher.baseTitle(title))
        if let current = playback, TrackMatcher.key(TrackMatcher.baseTitle(current.track.title)) == key {
            // Same song the player reports: Shazam's position gives an exact offset.
            let reported = current.position()
            applyAutoOffset(reported - position)
            autoSyncStatus = String(localized: "Synced with Shazam: \(Seconds.text(-offset, digits: 2))")
            showOffsetPill(for: 2.5)
            return
        }
        // Nothing (or something else) reports this song: follow it with our own clock.
        overrideBaseline = Set([playback?.track.title].compactMap { $0 } + others.map(\.track.title))
        shazamOverride = true
        clearWork?.cancel(); clearWork = nil
        let track = TrackInfo(title: title, artist: artist, album: "", duration: 0, bundle: nil)
        let virtual = Playback(track: track, elapsed: position, sampledAt: Date(), rate: 1, isPlaying: true, appName: "Shazam", bundle: nil)
        withAnimation(.easeInOut(duration: 0.4)) {
            playback = virtual
            currentTrack = track
            trackChanged(track)
            offset = 0
        }
        artwork = nil
        if let artworkURL {
            Task { [weak self] in
                guard let (data, _) = try? await URLSession.shared.data(from: artworkURL), let image = NSImage(data: data) else { return }
                await MainActor.run { if self?.currentTrack?.title == title { self?.artwork = image } }
            }
        }
        updateActiveIndex()
    }

    private func apply(_ new: Playback?) {
        if shazamOverride {
            // Keep the Shazam song until a player reports a *different* song than before.
            guard let new, !overrideBaseline.contains(new.track.title) else { return }
            shazamOverride = false
            overrideBaseline = []
        }
        if let guardInfo = seekGuard, let incoming = new, let current = playback,
           incoming.track.title == current.track.title {
            if Date() < guardInfo.until {
                let expected = guardInfo.target + Date().timeIntervalSince(current.sampledAt) * (current.isPlaying ? 1 : 0)
                if abs(incoming.position() - expected) > 1.5 {
                    // Stale echo from before the seek: keep our position, take the rest.
                    var merged = incoming
                    merged.elapsed = current.position()
                    merged.sampledAt = Date()
                    playback = merged
                    return
                }
            }
            seekGuard = nil
        }
        guard let new else {
            // Many players drop their Now Playing info on pause. Keep the song (as paused)
            // for a while so the view doesn't flicker away, then fade to the empty state.
            guard var paused = playback else { clearPlayback(); return }
            paused.elapsed = paused.position()
            paused.sampledAt = Date()
            paused.isPlaying = false
            paused.rate = 0
            playback = paused
            updateActiveIndex()
            if clearWork == nil {
                let work = DispatchWorkItem { [weak self] in self?.clearWork = nil; self?.clearPlayback() }
                clearWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: work)
            }
            return
        }
        clearWork?.cancel()
        clearWork = nil
        let previous = currentTrack
        var adjusted = new
        if let old = playback, old.track.title == new.track.title, old.isPlaying, !new.isPlaying,
           abs(new.elapsed - old.position()) < 2 {
            // Players often report a slightly stale position on pause; keep ours so nothing jumps.
            adjusted.elapsed = old.position()
            adjusted.sampledAt = Date()
        }
        let sameSong = previous.map { $0.title == new.track.title && $0.artist == new.track.artist } ?? false
        if !sameSong, let old = playback, old.pid == new.pid, old.position() > 3, abs(new.elapsed - old.position()) < 1.5 {
            // A new song arriving with the previous song's position (players send the title first):
            // start from 0 until the real position comes in, instead of jumping deep into the lyrics.
            adjusted.elapsed = 0
            adjusted.sampledAt = Date()
        }
        playback = adjusted
        if !sameSong {
            currentTrack = new.track
            trackChanged(new.track)
        } else if let previous, previous.duration <= 0, new.track.duration > 0 {
            currentTrack = new.track
            // Duration arrived late: a second lookup can find the right version.
            if state == .notFound || lookedUpWithoutDuration { loadLyrics(for: new.track, bypassCache: false) }
        }
        updateActiveIndex()
    }

    /// Uses the player's cover; missing or low-quality covers (e.g. video thumbnails) are replaced by a
    /// high-quality one from the cache or the internet (if enabled), crossfading in once it's there.
    private func applyArtwork(_ image: NSImage?) {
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
            try? await Task.sleep(nanoseconds: 400_000_000) // let the metadata settle
            guard !Task.isCancelled, let found = await ArtworkLookup.find(track), !Task.isCancelled else { return }
            ArtworkCache.save(found.data, for: track)
            await MainActor.run { self?.showFoundArtwork(found.image, for: track) }
        }
    }

    private func showFoundArtwork(_ image: NSImage, for track: TrackInfo) {
        guard currentTrack?.storageKey == track.storageKey else { return }
        withAnimation(.easeInOut(duration: 0.6)) { artwork = image }
    }

    /// The song the currently shown `lyrics` belong to (they stay visible, frozen,
    /// while the next song's lyrics load, so the view crossfades instead of blinking).
    @Published private(set) var lyricsKey: String?

    private func trackChanged(_ track: TrackInfo) {
        following = true
        offset = TrackMemory.shared.offset(for: track)
        autoOffset = TrackMemory.shared.autoOffset(for: track)
        hasLocalFile = TrackMemory.shared.hasLocalLyrics(for: track)
        activeIndex = -1
        activeRow = -1
        autoSyncStatus = nil
        if let local = TrackMemory.shared.localLyrics(for: track) {
            lookupTask?.cancel()
            lyrics = local
            lyricsKey = track.storageKey
            state = .found
            AudioSync.shared.trackChanged()
            choosePlayer()
            return
        }
        if let ready = readyLyrics, ready.key == track.storageKey {
            readyLyrics = nil
            lookupDebounce?.cancel()
            lookupTask?.cancel()
            lookedUpWithoutDuration = track.duration <= 0
            lyrics = ready.lyrics
            lyricsKey = track.storageKey
            state = .found
            AudioSync.shared.trackChanged()
            choosePlayer()
            return
        }
        scheduleLookup()
        AudioSync.shared.trackChanged()
    }

    private var lookupDebounce: DispatchWorkItem?
    private var lastLookupKey: String?

    /// Waits a moment for the player's metadata to settle, then searches once.
    private func scheduleLookup() {
        lookupDebounce?.cancel()
        lookupTask?.cancel()
        state = .loading
        let work = DispatchWorkItem { [weak self] in
            guard let self, let track = self.currentTrack else { return }
            self.loadLyrics(for: track, bypassCache: false)
        }
        lookupDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func loadLyrics(for track: TrackInfo, bypassCache: Bool) {
        lookupTask?.cancel()
        lastLookupKey = track.storageKey
        state = .loading
        lookedUpWithoutDuration = track.duration <= 0
        lookupTask = Task { [weak self] in
            let result = await LyricsProvider.shared.lyrics(for: track, bypassCache: bypassCache)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.currentTrack?.title == track.title, self.currentTrack?.artist == track.artist else { return }
                if let result {
                    self.lyrics = result
                    self.lyricsKey = track.storageKey
                    self.state = .found
                    self.updateActiveIndex()
                } else {
                    // Don't flash "not found": players often send title / artist / duration a moment apart,
                    // so a corrected lookup may be on its way. Only show it if it is still the answer.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                        guard let self, self.state == .loading, self.currentTrack?.storageKey == track.storageKey,
                              self.lookupTask == nil || self.lookupTask?.isCancelled == true || self.lastLookupKey == track.storageKey + "|done" else { return }
                        self.state = .notFound
                    }
                    self.lastLookupKey = track.storageKey + "|done"
                    self.lookupTask = nil
                    self.scheduleQuietRetry(for: track, attempt: 0)
                }
            }
        }
    }

    private var quietRetry: DispatchWorkItem?

    /// A miss can be a network hiccup (or a source that was slow to answer). While the same song plays,
    /// search again a few times in the background; the "not found" card stays until lyrics turn up.
    private func scheduleQuietRetry(for track: TrackInfo, attempt: Int) {
        quietRetry?.cancel()
        let delays: [Double] = [4, 15, 45]
        guard attempt < delays.count else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentTrack?.storageKey == track.storageKey, self.state == .notFound || self.state == .loading,
                  self.lookupTask == nil, let current = self.currentTrack else { return }
            Task { [weak self] in
                let result = await LyricsProvider.shared.lyrics(for: current, bypassCache: true)
                await MainActor.run {
                    guard let self, self.currentTrack?.storageKey == track.storageKey, self.lookupTask == nil,
                          self.state == .notFound || self.state == .loading else { return }
                    if let result {
                        self.lyrics = result
                        self.lyricsKey = current.storageKey
                        self.state = .found
                        self.updateActiveIndex()
                    } else {
                        self.scheduleQuietRetry(for: track, attempt: attempt + 1)
                    }
                }
            }
        }
        quietRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt], execute: work)
    }

    func retryLookup() {
        guard let track = currentTrack else { return }
        Task { await LyricsProvider.shared.forget(track) }
        loadLyrics(for: track, bypassCache: true)
    }

    // MARK: Active line tracking (timer fires only at line boundaries)

    var activeRowIsGap: Bool {
        guard rows.indices.contains(activeRow) else { return activeRow < 0 && rows.first.map { if case .gap = $0 { true } else { false } } == true }
        if case .gap = rows[activeRow] { return true }
        return false
    }

    /// True while the shown lyrics still belong to the previous song.
    var lyricsAreStale: Bool { lyricsKey != nil && lyricsKey != currentTrack?.storageKey }

    func updateActiveIndex() {
        if lyricsAreStale { scheduleBoundary(); return } // keep the old view still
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
        guard let playback, playback.isPlaying, let lyrics, lyrics.isSynced else { return }
        let now = lyricsTime()
        guard activeRow + 1 < rows.count else { return }
        let next = rows[activeRow + 1].start
        let delay = max(0.01, (next - now) / max(playback.rate, 0.01))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateActiveIndex() }
        }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        boundaryTimer = timer
    }

    // MARK: Controls

    func togglePlayPause() {
        guard var p = playback else { nowPlaying.send("toggle"); return }
        if shazamOverride {
            let position = p.position()
            p.isPlaying.toggle(); p.elapsed = position; p.sampledAt = Date(); p.rate = p.isPlaying ? 1 : 0
            playback = p
            updateActiveIndex()
            return
        }
        let position = p.position()
        p.isPlaying.toggle()
        p.elapsed = position
        p.sampledAt = Date()
        p.rate = p.isPlaying ? 1 : 0
        playback = p // optimistic
        nowPlaying.send(p.isPlaying ? "play" : "pause")
        updateActiveIndex()
    }

    func nextTrack() { nowPlaying.send("next") }
    func previousTrack() { nowPlaying.send("prev") }

    private var seekGuard: (target: Double, until: Date)?

    func seek(to seconds: Double) {
        guard var p = playback else { return }
        let clamped = max(0, p.track.duration > 0 ? min(seconds, p.track.duration - 0.25) : seconds)
        p.elapsed = clamped
        p.sampledAt = Date()
        playback = p
        nowPlaying.send(String(format: "seek %.3f", clamped))
        // Players often report their old position once more right after a seek; ignore that echo.
        seekGuard = (target: clamped, until: Date().addingTimeInterval(1.5))
        following = true
        updateActiveIndex()
    }

    /// Jump playback to a lyric line (clicking a line).
    func seek(toLine index: Int) {
        guard let lyrics, lyrics.lines.indices.contains(index) else { return }
        seek(to: lyrics.lines[index].start + offset + 0.01)
    }

    /// Measured by auto-sync; the ± control adjusts on top of it.
    @Published private(set) var autoOffset: Double = 0
    /// Shown while listening (0…1).
    @Published var listenProgress: Double?
    var manualOffset: Double { offset - autoOffset }

    /// Auto-sync measured the true offset: it becomes the new baseline (manual part back to 0).
    func applyAutoOffset(_ value: Double) {
        guard let track = currentTrack else { return }
        let replacedManual = abs(manualOffset) > 0.05 ? -manualOffset : nil
        autoOffset = (value * 100).rounded() / 100
        TrackMemory.shared.setAutoOffset(autoOffset, for: track)
        setOffset(autoOffset)
        if let replacedManual {
            // Say what happened to your own correction (the measurement replaces it).
            DispatchQueue.main.async {
                self.autoSyncStatus = String(localized: "Synced: \(Seconds.text(-self.autoOffset, digits: 2)) (replaced your \(Seconds.text(replacedManual)))")
            }
        }
    }

    /// Removes the auto-sync offset and stops automatic syncing for this song from this app.
    func removeAutoSync() {
        guard let track = currentTrack else { return }
        clearAutoOffset()
        TrackMemory.shared.disableAutoSync(for: track)
        AudioSync.shared.stop(status: nil)
        autoSyncStatus = String(localized: "Auto-sync off for this song")
    }

    func clearAutoOffset() {
        guard let track = currentTrack else { return }
        let manual = manualOffset
        autoOffset = 0
        TrackMemory.shared.setAutoOffset(nil, for: track)
        setOffset(manual)
    }

    // MARK: Quick timing control (top right, briefly after syncing or via shortcut)

    @Published private(set) var offsetPillShown = false
    private var offsetPillHide: DispatchWorkItem?
    private var offsetPillHovered = false

    /// Shows the quick − / + timing control for a moment (restarted by every use).
    func showOffsetPill(for seconds: Double = 2.2) {
        guard lyrics?.isSynced == true, !Settings.shared.syncOff else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { offsetPillShown = true }
        offsetPillHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.offsetPillHovered else { return }
            withAnimation(.easeInOut(duration: 0.3)) { self.offsetPillShown = false }
        }
        offsetPillHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func offsetPillHover(_ inside: Bool) {
        offsetPillHovered = inside
        if !inside, offsetPillShown { showOffsetPill(for: 2) }
    }

    /// Clears your manual adjustment (keeps the auto-sync baseline).
    func resetOffset() {
        guard let track = currentTrack else { return }
        if abs(autoOffset) > 0.001 {
            setOffset(autoOffset)
        } else {
            TrackMemory.shared.resetOffset(for: track)
            offset = TrackMemory.shared.offset(for: track)
        }
        updateActiveIndex()
    }

    func setOffset(_ value: Double) {
        offset = (value * 100).rounded() / 100
        if let track = currentTrack { TrackMemory.shared.setOffset(offset, for: track) }
        updateActiveIndex()
    }

    func resync() {
        following = true
        updateActiveIndex()
    }

    struct LineStep: Equatable {
        let serial: Int
        let delta: Int
    }

    /// Previous / next line (arrow keys, shortcuts). Synced: playback jumps there and following picks up.
    /// Not synced: the list moves by one line.
    func stepLine(_ delta: Int) {
        guard let lyrics, !lyricsAreStale, !lyrics.instrumental else { return }
        guard lyrics.isSynced, !Settings.shared.syncOff else {
            lineStep = LineStep(serial: (lineStep?.serial ?? 0) + 1, delta: delta)
            return
        }
        let lines = lyrics.lines
        var target: Int
        if activeIndex < 0 {
            target = 0
        } else if rows.indices.contains(activeRow), case .gap = rows[activeRow], delta < 0 {
            // In a break after a line: "back" means that line again.
            target = activeIndex
        } else {
            target = activeIndex + delta
        }
        target = min(max(target, 0), lines.count - 1)
        seek(toLine: target)
    }

    // MARK: Local files

    func importLyricsFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        var types: [UTType] = [.plainText, .xml, .text]
        for ext in ["lrc", "elrc", "ttml", "srt", "yaml", "yml"] { if let t = UTType(filenameExtension: ext) { types.append(t) } }
        panel.allowedContentTypes = types
        panel.allowsOtherFileTypes = true
        panel.message = currentTrack.map { String(localized: "Choose lyrics for “\($0.title)”") } ?? String(localized: "Choose a lyrics file")
        panel.prompt = String(localized: "Use Lyrics")
        if let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK, let url = panel.url else { return }
                self?.useLyricsFile(url)
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            useLyricsFile(url)
        }
    }

    func useLyricsFile(_ url: URL) {
        guard let track = currentTrack else { NSSound.beep(); return }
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
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn’t read lyrics")
            alert.informativeText = String(localized: "Elyxar understands LRC, enhanced LRC, TTML, SRT and plain text files.")
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    /// Saves the current lyrics as a file (enhanced LRC, or text when unsynced), e.g. to reuse them
    /// for a version Elyxar can't find, or to edit them.
    func exportLyricsFile() {
        guard let lyrics, !lyricsAreStale, !lyrics.isEmpty else { NSSound.beep(); return }
        let file = LyricsExporter.fileContents(lyrics, track: currentTrack)
        let panel = NSSavePanel()
        let base = [currentTrack?.artist, currentTrack?.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " - ")
        panel.nameFieldStringValue = (base.isEmpty ? String(localized: "Lyrics") : base.replacingOccurrences(of: "/", with: "-")) + "." + file.fileExtension
        if let type = UTType(filenameExtension: file.fileExtension) { panel.allowedContentTypes = [type] }
        panel.message = String(localized: "Save the lyrics shown for this song")
        panel.prompt = String(localized: "Save")
        let write: (URL) -> Void = { url in
            do { try file.text.write(to: url, atomically: true, encoding: .utf8) } catch { NSSound.beep() }
        }
        if let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { write(url) }
            }
        } else if panel.runModal() == .OK, let url = panel.url {
            write(url)
        }
    }

    func removeLocalFile() {
        guard let track = currentTrack else { return }
        TrackMemory.shared.removeLocalLyrics(for: track)
        hasLocalFile = false
        loadLyrics(for: track, bypassCache: false)
    }
}

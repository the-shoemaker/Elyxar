import MediaPlayer
import UIKit

/// Apple Music (the Music app) is the one player iOS lets other apps follow:
/// song, position, play state and artwork, plus play / pause / skip / seek.
@MainActor
final class AppleMusicSource {
    var onUpdate: ((Playback?) -> Void)?
    var onArtwork: ((UIImage?) -> Void)?

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var lastItemID: MPMediaEntityPersistentID?
    private var started = false

    static var authorization: MPMediaLibraryAuthorizationStatus { MPMediaLibrary.authorizationStatus() }

    func requestAccess(_ done: @escaping (Bool) -> Void) {
        MPMediaLibrary.requestAuthorization { status in
            DispatchQueue.main.async { done(status == .authorized) }
        }
    }

    func start() {
        guard !started, Self.authorization == .authorized else { refresh(); return }
        started = true
        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange, .MPMusicPlayerControllerPlaybackStateDidChange] {
            observers.append(center.addObserver(forName: name, object: player, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        // Positions aren't pushed: a light check every 2 s catches seeks made in the Music app.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func pause() { timer?.fireDate = .distantFuture }
    func resume() { timer?.fireDate = Date(); refresh() }

    func refresh() {
        guard Self.authorization == .authorized, let item = player.nowPlayingItem else {
            lastItemID = nil
            onUpdate?(nil)
            return
        }
        let playing = player.playbackState == .playing
        let time = player.currentPlaybackTime
        let track = TrackInfo(title: item.title ?? "", artist: item.artist ?? "", album: item.albumTitle ?? "",
                              duration: item.playbackDuration, bundle: "com.apple.Music")
        let playback = Playback(track: track, elapsed: time.isFinite ? time : 0, sampledAt: Date(),
                                rate: playing ? 1 : 0, isPlaying: playing, appName: "Music", bundle: "com.apple.Music")
        if item.persistentID != lastItemID {
            lastItemID = item.persistentID
            onArtwork?(item.artwork?.image(at: CGSize(width: 600, height: 600)))
        }
        onUpdate?(playback)
    }

    func play() { player.play() }
    func pausePlayback() { player.pause() }
    func next() { player.skipToNextItem() }
    func previous() { player.skipToPreviousItem() }
    func seek(to seconds: Double) { player.currentPlaybackTime = seconds }
}

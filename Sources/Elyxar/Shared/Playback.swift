import Foundation

/// Another player that's playing while a different one is shown.
struct OtherPlayer: Equatable {
    let track: TrackInfo
    let pid: Int
    /// It would be shown if Elyxar didn't stay with the current one.
    let preferred: Bool
}

struct Playback: Equatable {
    var track: TrackInfo
    var elapsed: Double
    var sampledAt: Date
    var rate: Double
    var isPlaying: Bool
    var appName: String?
    var bundle: String?
    /// The process that plays it.
    var pid: Int?

    func position(at date: Date = Date()) -> Double {
        guard isPlaying else { return elapsed }
        let p = elapsed + date.timeIntervalSince(sampledAt) * max(rate, 0)
        return track.duration > 0 ? min(p, track.duration) : p
    }
}

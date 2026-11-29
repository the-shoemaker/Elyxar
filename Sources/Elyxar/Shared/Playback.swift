import Foundation

struct Playback: Equatable {
    var track: TrackInfo
    var elapsed: Double
    var sampledAt: Date
    var rate: Double
    var isPlaying: Bool
    var appName: String?
    var bundle: String?

    func position(at date: Date = Date()) -> Double {
        guard isPlaying else { return elapsed }
        let p = elapsed + date.timeIntervalSince(sampledAt) * max(rate, 0)
        return track.duration > 0 ? min(p, track.duration) : p
    }
}

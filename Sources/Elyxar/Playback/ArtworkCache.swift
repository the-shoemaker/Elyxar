import Foundation

/// Covers found online, cached on disk per song so they're instant next time.
/// Elyxar's whole cache folder (covers + lyrics) is kept under 1 GB, dropping least recently used files first.
enum ArtworkCache {
    static let limitBytes: Int64 = 1_000_000_000
    private static let queue = DispatchQueue(label: "elyxar.cache", qos: .utility)

    static var root: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Elyxar", isDirectory: true)
    }

    private static var directory: URL {
        let dir = root.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func url(for track: TrackInfo) -> URL {
        let hash = track.storageKey.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return directory.appendingPathComponent(String(hash, radix: 36) + ".img")
    }

    static func load(_ track: TrackInfo) async -> PlatformImage? {
        await withCheckedContinuation { continuation in
            queue.async {
                let file = url(for: track)
                guard let data = try? Data(contentsOf: file), let image = PlatformImage(data: data) else { continuation.resume(returning: nil); return }
                touch(file)
                continuation.resume(returning: image)
            }
        }
    }

    static func save(_ data: Data, for track: TrackInfo) {
        queue.async {
            try? data.write(to: url(for: track), options: .atomic)
            schedulePrune()
        }
    }

    /// Marks a cache file as recently used (LRU order = modification date).
    static func touch(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
    }

    private static var pruneScheduled = false
    static func schedulePrune() {
        queue.async {
            guard !pruneScheduled else { return }
            pruneScheduled = true
            queue.asyncAfter(deadline: .now() + 5) { pruneScheduled = false; prune() }
        }
    }

    /// Deletes least recently used files until the cache folder is under the limit.
    private static func prune() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) else { return }
        var files: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = Int64(values.fileSize ?? 0)
            total += size
            files.append((file, size, values.contentModificationDate ?? .distantPast))
        }
        guard total > limitBytes else { return }
        for file in files.sorted(by: { $0.date < $1.date }) {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
            if total <= Int64(Double(limitBytes) * 0.9) { break } // leave some headroom
        }
    }

    static func sizeOnDisk() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator { total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return total
    }

    static func clear() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Small (< 500 px) or clearly non-square covers (e.g. video thumbnails) count as low quality.
    static func isLowQuality(_ image: PlatformImage) -> Bool {
        let w = image.pixelSize.width
        let h = image.pixelSize.height
        guard w > 0, h > 0 else { return true }
        return max(w, h) < 500 || abs(w / h - 1) > 0.12
    }
}

/// Cover art from the iTunes catalog (free, high quality, no key), matched by title *and* artist.
enum ArtworkLookup {
    static func find(_ track: TrackInfo) async -> (image: PlatformImage, data: Data)? {
        var candidates = [(TrackMatcher.baseTitle(track.title), TrackMatcher.primaryArtist(track.artist))]
        for variant in TrackMatcher.browserVariants(track) {
            candidates.append((TrackMatcher.baseTitle(variant.title), TrackMatcher.primaryArtist(variant.artist)))
        }
        for (title, artist) in candidates where !title.isEmpty {
            if let found = await search(title: title, artist: artist) { return found }
        }
        return nil
    }

    private static func search(title: String, artist: String) async -> (image: PlatformImage, data: Data)? {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [URLQueryItem(name: "term", value: "\(artist) \(title)".precomposedStringWithCanonicalMapping),
                                 URLQueryItem(name: "entity", value: "song"), URLQueryItem(name: "limit", value: "10")]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = object["results"] as? [[String: Any]] else { return nil }
        let wantTitle = TrackMatcher.key(title)
        let wantArtist = TrackMatcher.key(artist)
        let match = results.first { r in
            let t = TrackMatcher.key(TrackMatcher.baseTitle(r["trackName"] as? String ?? ""))
            let a = TrackMatcher.key(r["artistName"] as? String ?? "")
            return t == wantTitle && (wantArtist.isEmpty || a.contains(wantArtist) || wantArtist.contains(a))
        }
        guard let match, let small = match["artworkUrl100"] as? String,
              let artURL = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")),
              let (imageData, _) = try? await URLSession.shared.data(from: artURL),
              let image = PlatformImage(data: imageData) else { return nil }
        return (image, imageData)
    }
}

// Elyxar Now Playing bridge.
//
// Since macOS 15.4, MediaRemote only answers processes signed by Apple.
// `/usr/bin/perl` is such a platform binary, so `bridge.pl` loads this library
// into perl and calls `elyxar_bridge_run`. The bridge then:
//   • enumerates every app registered with Now Playing (not only the system's
//     "current" one — Electron players like Chromatix often never become current)
//   • reads each player directly and follows the one that is actually playing,
//     or the one Elyxar asked to stay with, and names the others that are playing
//   • prints one JSON line whenever that state changes
//   • reads text commands from stdin (play, pause, toggle, next, prev, seek <s>)
//     and sends them to the followed player; hold <pid> / release choose it
//   • exits as soon as stdin closes (i.e. when Elyxar quits)
// Event driven, plus a light 5s safety refresh; near zero CPU while idle.

import AppKit
import Foundation
import ObjectiveC

private let mediaRemote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)

private func symbol<T>(_ name: String, as _: T.Type) -> T? {
    guard let mediaRemote, let pointer = dlsym(mediaRemote, name) else { return nil }
    return unsafeBitCast(pointer, to: T.self)
}

private func stringConstant(_ name: String) -> String? {
    guard let mediaRemote, let pointer = dlsym(mediaRemote, name) else { return nil }
    return pointer.assumingMemoryBound(to: NSString?.self).pointee as String?
}

private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (NSDictionary?) -> Void) -> Void
private typealias GetClient = @convention(c) (DispatchQueue, @escaping @convention(block) (AnyObject?) -> Void) -> Void
private typealias GetClients = @convention(c) (DispatchQueue, @escaping @convention(block) (NSArray?) -> Void) -> Void
private typealias ClientPID = @convention(c) (AnyObject) -> Int32
private typealias ClientString = @convention(c) (AnyObject) -> Unmanaged<CFString>?
private typealias InfoForPlayer = @convention(c) (AnyObject, Bool, DispatchQueue, @escaping @convention(block) (NSDictionary?, UnsafeRawPointer?) -> Void) -> Void
private typealias StateForPlayer = @convention(c) (AnyObject, DispatchQueue, @escaping @convention(block) (UInt32) -> Void) -> Void
private typealias CopyArtwork = @convention(c) (UnsafeRawPointer) -> Unmanaged<CFData>?
private typealias Register = @convention(c) (DispatchQueue) -> Void
private typealias SendCommand = @convention(c) (Int32, NSDictionary?) -> Bool
private typealias SendToPlayer = @convention(c) (Int32, CFDictionary?, AnyObject, UInt32, DispatchQueue, @escaping @convention(block) (UInt32, NSArray?) -> Void) -> Bool
private typealias SetElapsed = @convention(c) (Double) -> Void

private let output = FileHandle.standardOutput
private let outputLock = NSLock()
private let worker = DispatchQueue(label: "elyxar.bridge")
private let callbacks = DispatchQueue(label: "elyxar.bridge.callbacks", attributes: .concurrent)
private var lastArtworkKey: String?
private var lastPayload: Data?

/// The player we currently follow (for commands).
private var followed: (pid: Int32, path: NSObject)?
/// The player Elyxar wants to stay with, whatever else starts playing.
private var held: Int32?

private func emit(_ object: [String: Any]) {
    let clean = object.filter { ($0.value as? Double)?.isFinite != false }
    guard JSONSerialization.isValidJSONObject(clean),
          let data = try? JSONSerialization.data(withJSONObject: clean, options: [.sortedKeys]) else { return }
    outputLock.lock(); defer { outputLock.unlock() }
    output.write(data)
    output.write(Data([0x0A]))
}

// MARK: Players

private struct Player {
    let pid: Int32
    let client: AnyObject
    let path: NSObject
    let name: String?
    let bundle: String?
}

/// A private MRPlayerPath for one client (copy of the local path; never mutate the shared one).
private func playerPath(for client: AnyObject) -> NSObject? {
    guard let pathClass = NSClassFromString("MRPlayerPath"),
          class_getClassMethod(pathClass, NSSelectorFromString("localPlayerPath")) != nil,
          let local = (pathClass as AnyObject).perform(NSSelectorFromString("localPlayerPath"))?.takeUnretainedValue() as? NSObject,
          let path = local.copy() as? NSObject,
          path.responds(to: NSSelectorFromString("setClient:")), path.responds(to: NSSelectorFromString("setPlayer:")) else { return nil }
    path.perform(NSSelectorFromString("setClient:"), with: client)
    path.perform(NSSelectorFromString("setPlayer:"), with: nil) // nil = the app's active player
    return path
}

private func players() -> (all: [Player], currentPID: Int32?) {
    guard let getPID = symbol("MRNowPlayingClientGetProcessIdentifier", as: ClientPID.self) else { return ([], nil) }
    let getName = symbol("MRNowPlayingClientGetDisplayName", as: ClientString.self)
    let getBundle = symbol("MRNowPlayingClientGetBundleIdentifier", as: ClientString.self)
    let getParent = symbol("MRNowPlayingClientGetParentAppBundleIdentifier", as: ClientString.self)
    let group = DispatchGroup()
    let lock = NSLock()
    var clients: [AnyObject] = []
    var current: AnyObject?
    if let getClients = symbol("MRMediaRemoteGetNowPlayingClients", as: GetClients.self) {
        group.enter()
        getClients(callbacks) { list in lock.withLock { clients = Array((list as? [AnyObject] ?? []).prefix(16)) }; group.leave() }
    }
    if let getClient = symbol("MRMediaRemoteGetNowPlayingClient", as: GetClient.self) {
        group.enter()
        getClient(callbacks) { client in lock.withLock { current = client }; group.leave() }
    }
    _ = group.wait(timeout: .now() + 0.6)
    lock.lock(); let list = clients; let currentClient = current; lock.unlock()

    var result: [Player] = []
    var seen = Set<Int32>()
    for client in ([currentClient].compactMap { $0 } + list) {
        let pid = getPID(client)
        guard pid > 0, seen.insert(pid).inserted, let path = playerPath(for: client) else { continue }
        let bundle = getParent?(client)?.takeUnretainedValue() as String? ?? getBundle?(client)?.takeUnretainedValue() as String?
        result.append(Player(pid: pid, client: client, path: path, name: getName?(client)?.takeUnretainedValue() as String?, bundle: bundle))
    }
    return (result, currentClient.map(getPID))
}

private struct Reading {
    let player: Player
    let info: [String: Any]
    let state: Bool? // true playing, false paused/stopped, nil unknown
}

private func read(_ players: [Player]) -> [Reading] {
    guard let readInfo = symbol("MRMediaRemoteGetNowPlayingInfoForPlayer", as: InfoForPlayer.self) else { return [] }
    let readState = symbol("MRMediaRemoteGetPlaybackStateForPlayer", as: StateForPlayer.self)
    let copyArtwork = symbol("MRNowPlayingArtworkCopyImageData", as: CopyArtwork.self)
    let group = DispatchGroup()
    let lock = NSLock()
    var infos: [Int32: [String: Any]] = [:]
    var states: [Int32: Bool] = [:]
    for player in players {
        group.enter()
        readInfo(player.path, true, callbacks) { info, artwork in
            var dict = (info as? [String: Any]) ?? [:]
            if let artwork, let copyArtwork, let data = copyArtwork(artwork)?.takeRetainedValue() {
                dict["kMRMediaRemoteNowPlayingInfoArtworkData"] = data as Data
            }
            lock.withLock { infos[player.pid] = dict }
            group.leave()
        }
        if let readState {
            group.enter()
            readState(player.path, callbacks) { state in
                // 1 playing; 2 paused; 3 stopped; 4 interrupted.
                lock.withLock {
                    switch state {
                    case 1: states[player.pid] = true
                    case 2, 3, 4: states[player.pid] = false
                    default: break
                    }
                }
                group.leave()
            }
        }
    }
    _ = group.wait(timeout: .now() + 1.2)
    lock.lock(); defer { lock.unlock() }
    return players.map { Reading(player: $0, info: infos[$0.pid] ?? [:], state: states[$0.pid]) }
}

private func isPlaying(_ r: Reading) -> Bool {
    if let state = r.state { return state }
    return ((r.info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0) > 0
}

private func hasTitle(_ r: Reading) -> Bool {
    !((r.info["kMRMediaRemoteNowPlayingInfoTitle"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
}

/// Fallback when per-player reads are unavailable: the system's current player.
private func readSystem() -> [String: Any] {
    guard let getInfo = symbol("MRMediaRemoteGetNowPlayingInfo", as: GetInfo.self) else { return [:] }
    let group = DispatchGroup()
    var info: [String: Any] = [:]
    group.enter()
    getInfo(callbacks) { dict in info = (dict as? [String: Any]) ?? [:]; group.leave() }
    _ = group.wait(timeout: .now() + 1)
    return info
}

// MARK: State

private func readState() {
    let (all, currentPID) = players()
    let readings = read(all).filter(hasTitle)
    // Prefer: a playing player (the system's current one first), then the
    // player we already follow, then the current one, then anything with a title.
    // A different app is only followed once it actually plays. When nothing plays we stay with
    // the app we followed (paused); only at launch do we pick up a paused player.
    let pausedFallback: Reading? = followed != nil
        ? readings.first { $0.player.pid == followed?.pid }
        : (readings.first { $0.player.pid == currentPID } ?? readings.first)
    let natural = readings.first { isPlaying($0) && $0.player.pid == currentPID }
        ?? readings.first { isPlaying($0) && $0.player.pid == followed?.pid }
        ?? readings.first(where: isPlaying)
        ?? pausedFallback
    // An app that was quit can't be held. One that only dropped its song (many do on pause) is reported as empty,
    // so Elyxar can decide how long to wait for it.
    if let pid = held, kill(pid, 0) != 0 { held = nil }
    let chosen = held != nil ? readings.first { $0.player.pid == held } : natural

    var info: [String: Any]
    var playing: Bool
    var pid: Int32 = 0
    var appName: String?
    var bundle: String?
    if let chosen {
        info = chosen.info
        playing = isPlaying(chosen)
        pid = chosen.player.pid
        followed = (chosen.player.pid, chosen.player.path)
        let app = NSRunningApplication(processIdentifier: pid)
        bundle = chosen.player.bundle ?? app?.bundleIdentifier
        appName = chosen.player.name ?? app?.localizedName
        if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            appName = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
    } else {
        info = all.isEmpty && held == nil ? readSystem() : [:]
        playing = ((info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0) > 0
        if held == nil { followed = nil }
    }

    func str(_ key: String) -> String? { info["kMRMediaRemoteNowPlayingInfo" + key] as? String }
    func num(_ key: String) -> Double? { (info["kMRMediaRemoteNowPlayingInfo" + key] as? NSNumber)?.doubleValue }

    var reply: [String: Any] = [:]
    reply["title"] = str("Title")
    reply["artist"] = str("Artist")
    reply["album"] = str("Album")
    reply["duration"] = num("Duration")
    reply["elapsed"] = num("ElapsedTime")
    reply["rate"] = num("PlaybackRate")
    if let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date { reply["timestamp"] = timestamp.timeIntervalSince1970 }
    reply["playing"] = playing
    reply["pid"] = Int(pid)
    reply["bundle"] = bundle
    reply["appName"] = appName

    // Whoever else is playing, first the one that would be followed if none was held.
    let others = readings.filter { isPlaying($0) && $0.player.pid != pid }
        .sorted { a, b in a.player.pid == natural?.player.pid && b.player.pid != natural?.player.pid }
    reply["others"] = others.map { other -> [String: Any] in
        func text(_ key: String) -> String { other.info["kMRMediaRemoteNowPlayingInfo" + key] as? String ?? "" }
        let duration = (other.info["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue ?? 0
        return ["pid": Int(other.player.pid), "title": text("Title"), "artist": text("Artist"), "album": text("Album"),
                "duration": duration.isFinite ? duration : 0, "bundle": other.player.bundle ?? "",
                "preferred": other.player.pid == natural?.player.pid]
    }

    // Artwork only travels when the track changed (and the app keeps the last one).
    let artKey = "\(pid)|\(reply["title"] ?? "")|\(reply["artist"] ?? "")"
    if let art = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data, !art.isEmpty, art.count < 8_000_000 {
        if artKey != lastArtworkKey {
            lastArtworkKey = artKey
            reply["artwork"] = art.base64EncodedString()
        } else {
            reply["artworkSame"] = true
        }
    } else if artKey != lastArtworkKey {
        lastArtworkKey = nil
    } else {
        reply["artworkSame"] = true
    }
    reply["now"] = Date().timeIntervalSince1970

    // Skip exact duplicates (several notifications fire per change).
    var comparable = reply
    comparable["now"] = nil
    comparable["timestamp"] = nil
    comparable["artwork"] = nil
    let fingerprint = try? JSONSerialization.data(withJSONObject: comparable.filter { ($0.value as? Double)?.isFinite != false }, options: [.sortedKeys])
    if reply["artwork"] == nil, let fingerprint, fingerprint == lastPayload { return }
    lastPayload = fingerprint
    emit(reply)
}

// MARK: Commands

private func send(_ command: Int32, options: [String: Any]? = nil) {
    if let target = followed, let sendTo = symbol("MRMediaRemoteSendCommandToPlayer", as: SendToPlayer.self) {
        let group = DispatchGroup()
        group.enter()
        let accepted = sendTo(command, options as CFDictionary?, target.path, 0, callbacks) { _, _ in group.leave() }
        if accepted { _ = group.wait(timeout: .now() + 1.5); return }
    }
    // Fallback: the system's current player.
    if command == 24, let seconds = options?.values.first as? Double {
        symbol("MRMediaRemoteSetElapsedTime", as: SetElapsed.self)?(seconds)
    } else {
        _ = symbol("MRMediaRemoteSendCommand", as: SendCommand.self)?(command, options as NSDictionary?)
    }
}

private func perform(_ line: String) {
    let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
    guard let verb = parts.first else { return }
    switch verb {
    case "play": send(0)
    case "pause": send(1)
    case "toggle": send(2)
    case "next": send(4)
    case "prev": send(5)
    case "seek":
        if parts.count > 1, let seconds = Double(parts[1]), seconds.isFinite {
            let key = stringConstant("kMRMediaRemoteOptionPlaybackPosition") ?? "kMRMediaRemoteOptionPlaybackPosition"
            send(24, options: [key: max(0, seconds)])
        }
    case "hold": held = parts.count > 1 ? Int32(parts[1]) : nil
    case "release": held = nil
    case "refresh":
        lastPayload = nil
        lastArtworkKey = nil
    default: return
    }
    if verb == "hold" || verb == "release" { readState(); return }
    worker.asyncAfter(deadline: .now() + 0.2) { readState() }
}

// MARK: Entry point

@_cdecl("elyxar_bridge_run")
public func elyxarBridgeRun() {
    guard let register = symbol("MRMediaRemoteRegisterForNowPlayingNotifications", as: Register.self) else {
        emit(["error": "MediaRemote unavailable"]); return
    }
    register(.main)

    var pending: DispatchWorkItem?
    func scheduleRead() {
        pending?.cancel()
        let work = DispatchWorkItem { readState() }
        pending = work
        worker.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    var names = [
        "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
        "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
        "kMRMediaRemotePlayerNowPlayingInfoDidChangeNotification",
        "kMRMediaRemotePlayerIsPlayingDidChangeNotification",
        "kMRMediaRemoteNowPlayingPlayerStateDidChange",
        "kMRMediaRemoteNowPlayingApplicationClientStateDidChange",
    ]
    if let extra = stringConstant("kMRMediaRemotePlayerPlaybackStateDidChangeNotification") { names.append(extra) }
    let observers = names.map {
        NotificationCenter.default.addObserver(forName: Notification.Name($0), object: nil, queue: .main) { _ in scheduleRead() }
    }
    let termination = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { _ in scheduleRead() }

    var buffer = Data()
    FileHandle.standardInput.readabilityHandler = { handle in
        let data = handle.availableData
        if data.isEmpty { exit(0) } // Elyxar went away.
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self).trimmingCharacters(in: .whitespaces)
            buffer.removeSubrange(buffer.startIndex...newline)
            worker.async { perform(line) }
        }
    }

    // Some players (web apps) don't always notify; a cheap safety refresh catches them.
    // Duplicates are dropped, so this sends nothing when nothing changed.
    let safety = DispatchSource.makeTimerSource(queue: .main)
    safety.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
    let parent = getppid()
    safety.setEventHandler {
        if getppid() != parent || kill(parent, 0) != 0 { exit(0) }
        scheduleRead()
    }
    safety.resume()

    worker.async { readState() }
    withExtendedLifetime((observers, termination, safety)) { RunLoop.main.run() }
}

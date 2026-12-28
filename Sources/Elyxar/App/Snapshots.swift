import AppKit
import SwiftUI

/// Developer aid: `ELYXAR_SNAPSHOT_DIR=/tmp/x Elyxar` renders the main states to PNGs and quits.
@MainActor
enum Snapshots {
    static func run(controller: WindowController, directory: String) {
        // Developer renders must never change the user's real settings: restore them on exit.
        let domain = Bundle.main.bundleIdentifier ?? "app.elyxar.Elyxar"
        let savedDefaults = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            UserDefaults.standard.setPersistentDomain(savedDefaults, forName: domain)
            UserDefaults.standard.synchronize()
        }
        let settings = Settings.shared
        let model = AppModel.shared
        let lyricsPath = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_LYRICS"] ?? ""
        let lyrics = (try? String(contentsOfFile: lyricsPath, encoding: .utf8)).flatMap { LyricsParser.parse($0, duration: 216) }
        // A made-up song (assets/demo/leave-it-running.lrc, with its cover beside it), so renders never contain anyone's real lyrics.
        let track = TrackInfo(title: "Leave It Running", artist: "Halden Row", album: "Local Time", duration: 216, bundle: nil)
        let position = Double(ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_TIME"] ?? "") ?? 24.9
        let playback = Playback(track: track, elapsed: position, sampledAt: Date(), rate: 0, isPlaying: false, appName: "Music", bundle: nil)
        let art = lyricsPath.isEmpty ? nil : NSImage(contentsOf: URL(fileURLWithPath: lyricsPath).deletingPathExtension().appendingPathExtension("png"))
        let readme = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_STYLE"] == "readme"
        let window = controller.window
        let original = (settings.displayMode, settings.syncMode, settings.backgroundOpacity, settings.showPlayer, settings.widgetMode, settings.autoTextSize)

        let originalHover = settings.trafficLightsOnHover
        settings.trafficLightsOnHover = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_LIGHTS"] == nil
        typealias Step = (name: String, size: NSSize, setup: () -> Void)
        let readmeSteps: [Step] = [
            ("hero", NSSize(width: 1060, height: 560), { settings.displayMode = .scroll; settings.syncMode = .word; settings.showPlayer = true
                settings.backgroundOpacity = 1; settings.backgroundBlur = 0; settings.autoTextSize = false; settings.textSize = 35
                model.debugInject(playback, lyrics: lyrics, artwork: art) }),
            ("scroll", NSSize(width: 560, height: 560), { settings.textSize = 25 }),
            ("karaoke", NSSize(width: 690, height: 380), { settings.displayMode = .karaoke; settings.textSize = 32 }),
            ("not-synced", NSSize(width: 560, height: 560), { settings.displayMode = .scroll; settings.syncMode = .off; settings.textSize = 25 }),
            ("player", NSSize(width: 560, height: 420), { settings.syncMode = .word; settings.textSize = 26; controller.state.mouseInside = true }),
            ("translucent", NSSize(width: 560, height: 420), { controller.state.mouseInside = false; settings.backgroundOpacity = 0.3 }),
            ("widget", NSSize(width: 440, height: 150), { settings.widgetMode = true; settings.widgetOpacity = 0.5; settings.widgetBlur = 0
                settings.widgetAutoTextSize = false; settings.widgetTextSize = 22 }),
        ]
        let steps: [Step] = readme ? readmeSteps : [
            ("scroll-word", NSSize(width: 520, height: 640), { settings.displayMode = .scroll; settings.syncMode = .word; model.debugInject(playback, lyrics: lyrics, artwork: art) }),
            ("scroll-line-wide", NSSize(width: 900, height: 560), { settings.syncMode = .line }),
            ("karaoke", NSSize(width: 700, height: 420), { settings.displayMode = .karaoke; settings.syncMode = .word }),
            ("translucent-textonly", NSSize(width: 520, height: 420), { settings.displayMode = .scroll; settings.showPlayer = false; settings.backgroundOpacity = 0.25 }),
            ("small", NSSize(width: 320, height: 220), { settings.showPlayer = true; settings.backgroundOpacity = 1 }),
            ("small-hover", NSSize(width: 520, height: 300), { controller.state.mouseInside = true }),
            ("not-found", NSSize(width: 520, height: 640), { controller.state.mouseInside = false; model.debugInject(playback, lyrics: nil, artwork: nil) }),
            ("nothing", NSSize(width: 520, height: 640), { model.debugInject(nil, lyrics: nil, artwork: nil) }),
            ("not-found-wide-short", NSSize(width: 900, height: 250), { model.debugInject(playback, lyrics: nil, artwork: art) }),
            ("not-found-short", NSSize(width: 620, height: 235), {}),
            ("hover-short", NSSize(width: 420, height: 235), { controller.state.mouseInside = true; model.debugInject(playback, lyrics: lyrics, artwork: art) }),
            ("not-synced", NSSize(width: 520, height: 560), { controller.state.mouseInside = false; settings.syncMode = .off }),
            ("duet-scroll", NSSize(width: 560, height: 560), { settings.syncMode = .word; settings.displayMode = .scroll }),
            ("karaoke-blocks", NSSize(width: 640, height: 420), { settings.displayMode = .karaoke }),
            ("widget", NSSize(width: 380, height: 150), { settings.displayMode = .scroll; model.debugInject(playback, lyrics: lyrics, artwork: art); settings.widgetMode = true }),
            ("widget-karaoke", NSSize(width: 380, height: 150), { settings.displayMode = .karaoke }),
        ]

        /// README style: the window on a plain, flat colour with a soft shadow.
        func composeReadme(_ rep: NSBitmapImageRep, size: NSSize, seeThrough: Bool) -> NSImage {
            let pad: CGFloat = 56
            let canvas = NSSize(width: size.width + pad * 2, height: size.height + pad * 2)
            let image = NSImage(size: canvas)
            image.lockFocus()
            let whole = NSRect(origin: .zero, size: canvas)
            NSColor(red: 0.91, green: 0.894, blue: 0.863, alpha: 1).setFill()
            whole.fill()
            if seeThrough {
                // Broad bands, so that there is something to see behind the lyrics.
                NSColor(red: 0.6, green: 0.26, blue: 0.16, alpha: 1).setFill()
                whole.fill()
                NSColor(red: 0.45, green: 0.18, blue: 0.11, alpha: 1).setFill()
                for y in stride(from: CGFloat(0), to: canvas.height, by: 88) { NSRect(x: 0, y: y, width: canvas.width, height: 44).fill() }
            }
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = 30
            shadow.shadowOffset = NSSize(width: 0, height: -10)
            NSGraphicsContext.saveGraphicsState()
            shadow.set()
            rep.draw(in: NSRect(x: pad, y: pad, width: size.width, height: size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            image.unlockFocus()
            return image
        }

        func shootPanel() {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.backgroundColor = NSColor(white: 0.16, alpha: 1)
            let host = NSHostingView(rootView: OptionsPanel().environmentObject(model).environmentObject(settings).background(Color(white: 0.16)))
            panel.contentView = host
            panel.setContentSize(host.fittingSize)
            panel.orderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("options.png"))
                }
                panel.orderOut(nil)
                // The settings window too.
                SettingsWindow.show()
                guard let settingsWindow = SettingsWindow.current, let settingsHost = settingsWindow.contentView?.superview else { NSApp.terminate(nil); return }
                settingsWindow.appearance = NSAppearance(named: .darkAqua)
                settingsWindow.setContentSize(NSSize(width: 800, height: 600))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    if let rep = settingsHost.bitmapImageRepForCachingDisplay(in: settingsHost.bounds) {
                        settingsHost.cacheDisplay(in: settingsHost.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: directory).appendingPathComponent("settings.png"))
                    }
                    NSApp.terminate(nil)
                }
            }
        }

        func shoot(_ index: Int) {
            guard index < steps.count else {
                (settings.displayMode, settings.syncMode, settings.backgroundOpacity, settings.showPlayer, settings.widgetMode, settings.autoTextSize) = original
                settings.trafficLightsOnHover = originalHover
                model.debugInject(playback, lyrics: lyrics, artwork: art)
                shootPanel(); return
            }
            let step = steps[index]
            step.setup()
            window.setContentSize(step.size)
            // Start the song again once the window has its size: it stands still, so the lyrics wouldn't find their line by themselves.
            if readme { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                model.debugInject(nil, lyrics: nil, artwork: nil)
                model.debugInject(playback, lyrics: lyrics, artwork: art)
            } }
            // Where the real pointer happens to be doesn't matter, only what the picture is meant to show.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { controller.state.mouseInside = ["player", "small-hover", "hover-short"].contains(step.name) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (readme ? 2.4 : 1.6)) {
                guard let view = window.contentView?.superview ?? window.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { shoot(index + 1); return }
                view.cacheDisplay(in: view.bounds, to: rep)
                // Composite over a mid-grey "desktop" so translucency is visible.
                let image = readme ? composeReadme(rep, size: view.bounds.size, seeThrough: ["translucent", "widget"].contains(step.name)) : NSImage(size: view.bounds.size)
                if !readme {
                    image.lockFocus()
                    NSColor(calibratedRed: 0.35, green: 0.42, blue: 0.5, alpha: 1).setFill()
                    NSRect(origin: .zero, size: view.bounds.size).fill()
                    rep.draw(in: NSRect(origin: .zero, size: view.bounds.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                    image.unlockFocus()
                }
                if let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                   let png = bitmap.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(step.name).png"))
                }
                shoot(index + 1)
            }
        }
        shoot(0)
    }
}

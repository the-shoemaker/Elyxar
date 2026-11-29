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
        // A made-up song (assets/demo/neon-tides.lrc), so renders never contain anyone's real lyrics.
        let track = TrackInfo(title: "Neon Tides", artist: "The Paper Lanterns", album: "Night Signals", duration: 216, bundle: nil)
        let position = Double(ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_TIME"] ?? "") ?? 21.9
        let playback = Playback(track: track, elapsed: position, sampledAt: Date(), rate: 0, isPlaying: false, appName: "Music", bundle: nil)
        let art = NSImage(size: NSSize(width: 600, height: 600), flipped: false) { rect in
            // An original cover for the made-up album: night gradient, a neon sun, water lines.
            NSGradient(colors: [NSColor(red: 0.06, green: 0.04, blue: 0.2, alpha: 1), NSColor(red: 0.42, green: 0.1, blue: 0.45, alpha: 1),
                                NSColor(red: 0.98, green: 0.45, blue: 0.4, alpha: 1)])!.draw(in: rect, angle: -90)
            let sun = NSRect(x: rect.midX - 130, y: rect.midY - 70, width: 260, height: 260)
            NSGradient(colors: [NSColor(red: 1, green: 0.85, blue: 0.4, alpha: 1), NSColor(red: 1, green: 0.3, blue: 0.55, alpha: 1)])!
                .draw(in: NSBezierPath(ovalIn: sun), angle: -90)
            NSColor(red: 0.06, green: 0.04, blue: 0.2, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: rect.midY - 20).fill()
            for i in 0..<7 {
                let y = rect.midY - 40 - CGFloat(i) * 34
                let inset = CGFloat(i) * 18 + 60
                NSColor(red: 1, green: 0.45, blue: 0.6, alpha: 0.7 - CGFloat(i) * 0.08).setFill()
                NSBezierPath(roundedRect: NSRect(x: inset, y: y, width: rect.width - inset * 2, height: 7), xRadius: 3.5, yRadius: 3.5).fill()
            }
            return true
        }
        let readme = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_STYLE"] == "readme"
        let window = controller.window
        let original = (settings.displayMode, settings.syncMode, settings.backgroundOpacity, settings.showPlayer, settings.widgetMode, settings.autoTextSize)

        let originalHover = settings.trafficLightsOnHover
        settings.trafficLightsOnHover = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_LIGHTS"] == nil
        typealias Step = (name: String, size: NSSize, setup: () -> Void)
        let readmeSteps: [Step] = [
            ("hero", NSSize(width: 980, height: 560), { settings.displayMode = .scroll; settings.syncMode = .word; settings.showPlayer = true
                settings.backgroundOpacity = 1; settings.backgroundBlur = 0; settings.autoTextSize = true
                model.debugInject(playback, lyrics: lyrics, artwork: art) }),
            ("scroll", NSSize(width: 520, height: 600), {}),
            ("karaoke", NSSize(width: 680, height: 420), { settings.displayMode = .karaoke }),
            ("not-synced", NSSize(width: 520, height: 560), { settings.displayMode = .scroll; settings.syncMode = .off }),
            ("player", NSSize(width: 560, height: 420), { settings.syncMode = .word; controller.state.mouseInside = true }),
            ("translucent", NSSize(width: 560, height: 420), { controller.state.mouseInside = false; settings.backgroundOpacity = 0.3 }),
            ("widget", NSSize(width: 400, height: 150), { settings.widgetMode = true; settings.widgetOpacity = 0.45 }),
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

        /// README style: the window floating on a colourful "desktop" with a soft shadow.
        func composeReadme(_ rep: NSBitmapImageRep, size: NSSize) -> NSImage {
            let pad: CGFloat = 56
            let canvas = NSSize(width: size.width + pad * 2, height: size.height + pad * 2)
            let image = NSImage(size: canvas)
            image.lockFocus()
            NSGradient(colors: [NSColor(red: 0.16, green: 0.2, blue: 0.45, alpha: 1), NSColor(red: 0.55, green: 0.25, blue: 0.55, alpha: 1),
                                NSColor(red: 0.95, green: 0.55, blue: 0.45, alpha: 1)])!.draw(in: NSRect(origin: .zero, size: canvas), angle: -35)
            for (x, y, r, a) in [(0.2, 0.75, 260.0, 0.22), (0.85, 0.3, 320.0, 0.18), (0.6, 0.9, 180.0, 0.15)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                NSColor.white.withAlphaComponent(a).setFill()
                NSBezierPath(ovalIn: NSRect(x: canvas.width * x - r, y: canvas.height * y - r, width: r * 2, height: r * 2)).fill()
            }
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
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
                // Settings window content too.
                let settingsHost = NSHostingView(rootView: SettingsView().padding(.top, 30).background(Color(white: 0.08)))
                let settingsWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
                settingsWindow.appearance = NSAppearance(named: .darkAqua)
                settingsWindow.contentView = settingsHost
                settingsWindow.setContentSize(settingsHost.fittingSize)
                settingsWindow.orderFront(nil)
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
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                guard let view = window.contentView?.superview ?? window.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { shoot(index + 1); return }
                view.cacheDisplay(in: view.bounds, to: rep)
                // Composite over a mid-grey "desktop" so translucency is visible.
                let image = readme ? composeReadme(rep, size: view.bounds.size) : NSImage(size: view.bounds.size)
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

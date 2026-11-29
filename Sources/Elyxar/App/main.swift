import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    private var windowController: WindowController?
    private var settingsWindow: NSWindow?

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let controller = WindowController()
        windowController = controller
        controller.show()
        if let dir = ProcessInfo.processInfo.environment["ELYXAR_SNAPSHOT_DIR"] {
            Snapshots.run(controller: controller, directory: dir)
            return
        }
        AppModel.shared.start()
        Updater.shared.start()
        ArtworkCache.schedulePrune()
        if !UserDefaults.standard.bool(forKey: "onboardingDone") { showOnboarding() }
        HotKeyCenter.shared.handler = { [weak self] action in self?.perform(action) }
        HotKeyCenter.shared.install()
        installArrowKeys()
    }

    /// ↑ / ↓ in the lyrics window step through the lines (no shortcut needed).
    private func installArrowKeys() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window is LyricsWindow,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            switch event.keyCode {
            case 126: AppModel.shared.stepLine(-1); return nil
            case 125: AppModel.shared.stepLine(1); return nil
            default: return event
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController?.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowController?.persistState()
        AudioSync.shared.stop(status: nil)
        AppModel.shared.stop()
    }

    private func perform(_ action: HotKeyAction) {
        let settings = Settings.shared
        switch action {
        case .togglePin: HotKeyCenter.shared.toggleTemporarily(action) { settings.alwaysOnTop.toggle() }
        case .toggleClickThrough: HotKeyCenter.shared.toggleTemporarily(action) { settings.clickThrough.toggle() }
        case .toggleWidget: HotKeyCenter.shared.toggleTemporarily(action) { settings.widgetMode.toggle() }
        case .playPause: AppModel.shared.togglePlayPause()
        case .resync: AppModel.shared.resync()
        case .timing: AppModel.shared.showOffsetPill(for: max(action.duration, 1))
        case .previousLine: AppModel.shared.stepLine(-1)
        case .nextLine: AppModel.shared.stepLine(1)
        }
    }

    private var onboardingWindow: NSWindow?

    func showOnboarding() {
        if onboardingWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(white: 0.07, alpha: 1)
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: OnboardingView { [weak self] in
                UserDefaults.standard.set(true, forKey: "onboardingDone")
                self?.onboardingWindow?.close()
            }.padding(.top, 14))
            hosting.sizingOptions = [.preferredContentSize]
            window.contentView = hosting
            window.level = .floating
            window.center()
            onboardingWindow = window
        }
        Permissions.shared.refresh()
        onboardingWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 600),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Elyxar Settings"
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(white: 0.08, alpha: 1)
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: SettingsView().padding(.top, 2))
            window.contentView = hosting
            window.level = .floating
            window.center()
            settingsWindow = window
        }
        Permissions.shared.refresh()
        // Size the window to its content (title bar included), so nothing scrolls or hides under it.
        if let window = settingsWindow, let view = window.contentView {
            view.layoutSubtreeIfNeeded()
            var size = view.fittingSize
            if size.width < 200 || size.height < 200 { size = NSSize(width: 440, height: 800) } // never collapse to nothing
            if let screen = (window.screen ?? NSScreen.main)?.visibleFrame { size.height = min(size.height, screen.height - 40) }
            let top = window.frame.maxY
            window.setContentSize(size)
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top))
            // Keep it fully on screen.
            if let screen = (window.screen ?? NSScreen.main)?.visibleFrame, !screen.contains(window.frame) {
                window.center()
            }
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSettings() { showSettings() }
    @objc private func checkForUpdates() { Updater.shared.checkForUpdates() }
    @objc private func importLyrics() { AppModel.shared.importLyricsFile() }
    @objc private func exportLyrics() { AppModel.shared.exportLyricsFile() }
    @objc private func togglePlay() { AppModel.shared.togglePlayPause() }
    @objc private func toggleKaraoke() {
        Settings.shared.displayMode = Settings.shared.displayMode == .karaoke ? .scroll : .karaoke
    }
    @objc private func toggleSyncMode() {
        Settings.shared.syncMode = Settings.shared.syncMode == .word ? .line : .word
    }
    @objc private func togglePin() { Settings.shared.alwaysOnTop.toggle() }
    @objc private func toggleWidget() { Settings.shared.widgetMode.toggle() }
    @objc private func toggleClickThrough() { Settings.shared.clickThrough.toggle() }
    @objc private func resync() { AppModel.shared.resync() }
    @objc private func earlier() { AppModel.shared.setOffset(AppModel.shared.offset - 0.1) }
    @objc private func resetTiming() { AppModel.shared.resetOffset() }
    @objc private func later() { AppModel.shared.setOffset(AppModel.shared.offset + 0.1) }

    private func buildMenu() {
        let main = NSMenu()
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            if let action, action != #selector(NSApplication.terminate(_:)), action != #selector(NSApplication.hide(_:)),
               action != #selector(NSApplication.orderFrontStandardAboutPanel(_:)) {
                item.target = self
            }
            return item
        }

        let appMenu = NSMenu()
        appMenu.addItem(item("About Elyxar", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        appMenu.addItem(item("Check for Updates…", #selector(checkForUpdates)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Settings…", #selector(openSettings), ","))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Hide Elyxar", #selector(NSApplication.hide(_:)), "h"))
        appMenu.addItem(item("Quit Elyxar", #selector(NSApplication.terminate(_:)), "q"))
        let appItem = NSMenuItem(); appItem.submenu = appMenu; main.addItem(appItem)

        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(item("Import Lyrics File…", #selector(importLyrics), "o"))
        fileMenu.addItem(item("Save Lyrics File…", #selector(exportLyrics), "s"))
        fileMenu.addItem(.separator())
        let close = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(close)
        let fileItem = NSMenuItem(); fileItem.submenu = fileMenu; main.addItem(fileItem)

        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        let editItem = NSMenuItem(); editItem.submenu = editMenu; main.addItem(editItem)

        let controls = NSMenu(title: "Controls")
        controls.addItem(item("Play / Pause", #selector(togglePlay), " ", []))
        controls.addItem(item("Resync", #selector(resync), "r"))
        controls.addItem(.separator())
        controls.addItem(item("Lyrics Earlier", #selector(earlier), "[", [.command]))
        controls.addItem(item("Lyrics Later", #selector(later), "]", [.command]))
        controls.addItem(item("Reset Timing", #selector(resetTiming), "0", [.command]))
        let controlsItem = NSMenuItem(); controlsItem.submenu = controls; main.addItem(controlsItem)

        let view = NSMenu(title: "View")
        view.addItem(item("Toggle Karaoke Mode", #selector(toggleKaraoke), "k"))
        view.addItem(item("Toggle Word / Line Sync", #selector(toggleSyncMode), "l"))
        view.addItem(.separator())
        view.addItem(item("Keep on Top", #selector(togglePin), "p", [.command, .shift]))
        view.addItem(item("Widget Mode", #selector(toggleWidget), "w", [.command, .shift]))
        view.addItem(item("Click-Through", #selector(toggleClickThrough), "c", [.command, .shift]))
        view.addItem(.separator())
        let fullscreen = NSMenuItem(title: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullscreen.keyEquivalentModifierMask = [.command, .control]
        view.addItem(fullscreen)
        let viewItem = NSMenuItem(); viewItem.submenu = view; main.addItem(viewItem)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenu.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
        let windowItem = NSMenuItem(); windowItem.submenu = windowMenu; main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }
}

// Developer aid: `Elyxar --lookup "Title" "Artist" [duration] [album]` prints what Elyxar would show.
if CommandLine.arguments.count >= 4, CommandLine.arguments[1] == "--lookup" {
    let args = CommandLine.arguments
    let track = TrackInfo(title: args[2], artist: args[3], album: args.count > 5 ? args[5] : "",
                          duration: args.count > 4 ? Double(args[4]) ?? 0 : 0, bundle: nil)
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        let lyrics = await LyricsProvider.shared.lyrics(for: track, bypassCache: true)
        if let lyrics {
            print("source: \(lyrics.sourceName) synced: \(lyrics.isSynced) words: \(lyrics.hasWordTiming) duet: \(lyrics.hasDuet) lines: \(lyrics.lines.count) rows: \(LyricsRow.build(lyrics).count)")
            for line in lyrics.lines.prefix(6) {
                print(String(format: "%7.2f-%7.2f ", line.start, line.end) + line.text + (line.background.map { "  [bg: \($0)]" } ?? "") + (line.hasWords ? "  {\(line.words.count)w: " + line.words.prefix(3).map { "\($0.text)@\(String(format: "%.2f", $0.start))" }.joined(separator: "|") + "}" : ""))
            }
        } else { print("not found") }
        semaphore.signal()
    }
    semaphore.wait()
    exit(0)
}
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--parse" {
    let text = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
    if let lyrics = LyricsParser.parse(text) {
        print("synced: \(lyrics.isSynced) words: \(lyrics.hasWordTiming) duet: \(lyrics.hasDuet) lines: \(lyrics.lines.count)")
        for line in lyrics.lines.prefix(8) {
            print(String(format: "%7.2f-%7.2f %@ ", line.start, line.end, line.voice.rawValue) + "\"" + line.text + "\"" + (line.background.map { "  [bg: \($0)]" } ?? "") + (line.hasWords ? "  {" + line.words.map { "\($0.text)@\(String(format: "%.2f", $0.start))" }.joined(separator: "|") + "}" : ""))
        }
    } else { print("parse failed") }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()

import AppKit
import Combine
import SwiftUI

/// Window-level state the SwiftUI views react to.
@MainActor
final class WindowState: ObservableObject {
    @Published var mouseInside = false
    /// Mouse over the top-right corner area (where the pin / options / timing controls live).
    @Published var mouseInTopRight = false
    @Published var isLiveResizing = false
    @Published var isFullScreen = false
    @Published var isVisible = true
    @Published var isKey = true
}

final class LyricsWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Root view that never lets a click start a window drag on interactive areas,
/// but lets empty areas move the window.
final class HostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    let window: LyricsWindow
    let state = WindowState()
    private let settings = Settings.shared
    private var cancellables = Set<AnyCancellable>()
    private var trackingArea: NSTrackingArea?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var trafficLightsShown = true
    private var snapWork: DispatchWorkItem?
    private var isApplyingFrame = false

    private static let normalMinSize = NSSize(width: 330, height: 235)
    private static let widgetMinSize = NSSize(width: 240, height: 96)
    private static let widgetSize = NSSize(width: 380, height: 150)
    private static let widgetMargin: CGFloat = 12

    override init() {
        window = LyricsWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init()
        window.title = "Elyxar"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = Self.normalMinSize
        window.collectionBehavior = [.fullScreenPrimary, .managed]
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.isRestorable = false // our own per-mode frames are the source of truth
        window.animationBehavior = .documentWindow
        window.delegate = self
        // Each mode has its own saved frame (size + position); see "Frames per mode".
        window.contentMinSize = Self.normalMinSize
        if settings.widgetMode {
            window.minSize = Self.widgetMinSize
            window.contentMinSize = Self.widgetMinSize
            window.setFrame(restoredFrame(widget: true), display: false)
        } else {
            window.setFrame(restoredFrame(widget: false), display: false)
        }
        if !settings.widgetMode, window.frame.width < Self.normalMinSize.width || window.frame.height < Self.normalMinSize.height {
            window.setContentSize(NSSize(width: max(window.frame.width, Self.normalMinSize.width),
                                         height: max(window.frame.height, Self.normalMinSize.height)))
        }

        let root = RootView()
            .environmentObject(AppModel.shared)
            .environmentObject(settings)
            .environmentObject(state)
        let hosting = HostingView(rootView: root)
        hosting.sizingOptions = []
        window.contentView = hosting
        installTracking(on: hosting)

        bindSettings()
        applyTitlebar()
        if settings.widgetMode { applyLevel(); applyShadow(); updateTrafficLights(animated: false) }
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        applyBlur(settings.backgroundBlur)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Settings binding

    private func bindSettings() {
        settings.$widgetMode.dropFirst().sink { [weak self] on in
            DispatchQueue.main.async { on ? self?.enterWidgetMode(animated: true) : self?.exitWidgetMode() }
        }.store(in: &cancellables)
        // Per-mode behaviour: re-apply only what actually changed (any setting or a mode switch).
        settings.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.applyModeBehaviour() } }.store(in: &cancellables)
        applyModeBehaviour()
        Publishers.Merge(settings.$backgroundOpacity, settings.$widgetOpacity)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyShadow() } }.store(in: &cancellables)
        settings.$backgroundBlur.sink { [weak self] value in DispatchQueue.main.async { self?.applyBlur(value) } }.store(in: &cancellables)
        applyLevel()
        applyShadow()
    }

    // MARK: Background blur

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetBlur = @convention(c) (Int32, Int32, Int32) -> Int32

    /// Real blur of whatever is behind the window, done by the window server
    /// (CGSSetWindowBackgroundBlurRadius, as used by iTerm2). 0 turns it off.
    private func applyBlur(_ amount: Double) {
        let amount = 0.0 // blur now lives in the view (PureBlurView); keep the window-server blur cleared
        guard window.windowNumber > 0,
              let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let connection = dlsym(handle, "CGSMainConnectionID") ?? dlsym(handle, "_CGSDefaultConnection"),
              let setter = dlsym(handle, "CGSSetWindowBackgroundBlurRadius") else { return }
        let cid = unsafeBitCast(connection, to: MainConnection.self)()
        let x = max(0, min(amount, 1))
        // Curved: fine control at the low end, a very wide blur at the top (radius up to 120).
        let radius = Int32((pow(x, 1.6) * 120).rounded())
        _ = unsafeBitCast(setter, to: SetBlur.self)(cid, Int32(window.windowNumber), radius)
    }

    /// Plain transparent title bar: the traffic lights stay in their usual spot.
    private func applyTitlebar() {
        window.toolbar = nil
        window.titlebarSeparatorStyle = .none
        trafficLightsShown = !trafficLightsShown // force re-apply
        updateTrafficLights(animated: false)
    }

    private var appliedBehaviour: (onTop: Bool, clickThrough: Bool, lightsOnHover: Bool, widget: Bool)?

    private func applyModeBehaviour() {
        let now = (settings.alwaysOnTop, settings.clickThrough, settings.trafficLightsOnHover, settings.widgetMode)
        if let last = appliedBehaviour, last == now { return }
        let clickThroughChanged = appliedBehaviour?.clickThrough != now.1
        appliedBehaviour = now
        applyLevel()
        if clickThroughChanged { applyClickThrough() }
        updateTrafficLights(animated: true)
    }

    private func applyLevel() {
        let floating = settings.alwaysOnTop
        window.level = floating ? .floating : .normal
        var behavior: NSWindow.CollectionBehavior = [.fullScreenPrimary, .managed]
        if floating { behavior.insert(.fullScreenAuxiliary) }
        if settings.widgetMode { behavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .managed] }
        window.collectionBehavior = behavior
    }

    /// No system shadow: it also draws the light outline around the window edge.
    private func applyShadow() {
        window.hasShadow = false
    }

    // MARK: Click-through (traffic lights keep working)

    private func applyClickThrough() {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        globalMouseMonitor = nil
        if settings.clickThrough {
            window.ignoresMouseEvents = true
            // While ignoring events we can't get local events, so watch globally (no permission needed).
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                MainActor.assumeIsolated { self?.mouseMoved(to: NSEvent.mouseLocation) }
            }
        } else {
            window.ignoresMouseEvents = false
        }
        mouseMoved(to: NSEvent.mouseLocation)
    }

    // MARK: Mouse tracking / traffic lights

    private func installTracking(on view: NSView) {
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        view.addTrackingArea(area)
        trackingArea = area
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved(to: NSEvent.mouseLocation) }
            return event
        }
        window.acceptsMouseMovedEvents = true
        updateTrafficLights(animated: false)
    }

    @objc func mouseEntered(with event: NSEvent) { mouseMoved(to: NSEvent.mouseLocation) }
    @objc func mouseExited(with event: NSEvent) { mouseMoved(to: NSEvent.mouseLocation) }
    @objc func mouseMoved(with event: NSEvent) { mouseMoved(to: NSEvent.mouseLocation) }

    private var trafficLightRect: NSRect {
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        guard let first = buttons.first, let superview = first.superview else {
            return NSRect(x: window.frame.minX, y: window.frame.maxY - 30, width: 80, height: 30)
        }
        let local = buttons.reduce(NSRect.null) { $0.union($1.frame) }
        let inWindow = superview.convert(local, to: nil)
        return window.convertToScreen(inWindow)
    }

    private func mouseMoved(to point: NSPoint) {
        let inside = window.frame.contains(point)
        if state.mouseInside != inside { state.mouseInside = inside }
        let f = window.frame
        let topRight = inside && point.y > f.maxY - 52 && point.x > f.maxX - min(340, f.width * 0.75)
        if state.mouseInTopRight != topRight { state.mouseInTopRight = topRight }
        // ~2 cm around the buttons.
        let nearButtons = trafficLightRect.insetBy(dx: -70, dy: -55).contains(point)
        if settings.clickThrough, NSEvent.pressedMouseButtons & 1 == 0 {
            // Clicks pass through the lyrics, but the controls stay usable (and the top strip still drags the window).
            let wantsEvents = clickThroughInteractiveRects.contains { $0.contains(point) }
            if window.ignoresMouseEvents == wantsEvents { window.ignoresMouseEvents = !wantsEvents }
        }
        setTrafficLights(visible: shouldShowTrafficLights(near: nearButtons), animated: true)
    }

    /// Screen rects that stay clickable in click-through mode.
    private var clickThroughInteractiveRects: [NSRect] {
        let f = window.frame
        // Top strip: traffic lights, pin/options, the click-through pill, and dragging.
        var rects = [NSRect(x: f.minX, y: f.maxY - 40, width: f.width, height: 40)]
        guard settings.showPlayer else { return rects }
        if !settings.widgetMode, f.width >= 720, f.width >= f.height * 1.2 {
            // Side player panel.
            rects.append(NSRect(x: f.minX, y: f.minY, width: min(max(f.width * 0.34, 260), 380), height: f.height))
        } else {
            // Floating player card at the bottom (appears on hover).
            rects.append(NSRect(x: f.minX, y: f.minY, width: f.width, height: min(96, f.height * 0.4)))
        }
        return rects
    }

    private func shouldShowTrafficLights(near: Bool) -> Bool {
        if state.isFullScreen { return true }
        if settings.trafficLightsOnHover || settings.clickThrough { return near }
        return true
    }

    private func updateTrafficLights(animated: Bool) {
        let near = trafficLightRect.insetBy(dx: -70, dy: -55).contains(NSEvent.mouseLocation)
        setTrafficLights(visible: shouldShowTrafficLights(near: near), animated: animated)
    }

    private func setTrafficLights(visible: Bool, animated: Bool) {
        guard visible != trafficLightsShown else { return }
        trafficLightsShown = visible
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? (visible ? 0.15 : 0.35) : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for button in buttons { button.animator().alphaValue = visible ? 1 : 0 }
        }
    }

    // MARK: Widget mode

    // MARK: Frames per mode (size + position, saved continuously, restored on launch and on switch)

    private static func frameKey(widget: Bool) -> String { widget ? "frame.widget" : "frame.window" }

    private func saveFrame(widget: Bool? = nil) {
        guard !isApplyingFrame, !window.styleMask.contains(.fullScreen) else { return }
        let mode = widget ?? settings.widgetMode
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: Self.frameKey(widget: mode))
    }

    private var pendingFrameSave: DispatchWorkItem?
    private func scheduleFrameSave() {
        pendingFrameSave?.cancel()
        let mode = settings.widgetMode
        let work = DispatchWorkItem { [weak self] in self?.saveFrame(widget: mode) }
        pendingFrameSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// The saved frame for a mode, kept on a connected screen; otherwise a sensible default.
    private func restoredFrame(widget: Bool) -> NSRect {
        let minSize = widget ? Self.widgetMinSize : Self.normalMinSize
        var frame = UserDefaults.standard.string(forKey: Self.frameKey(widget: widget)).map(NSRectFromString)
        if frame == nil, !widget {
            // Older versions saved these; ignore them if they are really a widget-sized frame.
            frame = [UserDefaults.standard.string(forKey: "normalFrame").map(NSRectFromString),
                     UserDefaults.standard.string(forKey: "NSWindow Frame ElyxarMainWindow").flatMap(Self.parseAutosave)]
                .compactMap { $0 }
                .first { $0.width >= 420 && $0.height >= 320 }
        }
        if var frame, frame.width > 0, frame.height > 0 {
            frame.size.width = max(frame.width, minSize.width)
            frame.size.height = max(frame.height, minSize.height)
            if let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(frame) }) {
                // Pull it fully onto that screen.
                let v = screen.visibleFrame
                frame.size.width = min(frame.width, v.width); frame.size.height = min(frame.height, v.height)
                frame.origin.x = min(max(frame.minX, v.minX), v.maxX - frame.width)
                frame.origin.y = min(max(frame.minY, v.minY), v.maxY - frame.height)
                return frame
            }
        }
        if widget { return widgetFrame(on: NSScreen.main) }
        let v = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 520, height: 640)
        return NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// "x y w h sx sy sw sh" (NSWindow autosave format).
    private static func parseAutosave(_ value: String) -> NSRect? {
        let n = value.split(separator: " ").compactMap { Double($0) }
        guard n.count >= 4 else { return nil }
        return NSRect(x: n[0], y: n[1], width: n[2], height: n[3])
    }

    private func widgetFrame(on screen: NSScreen?) -> NSRect {
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        var size = UserDefaults.standard.string(forKey: "widgetSize").map(NSSizeFromString) ?? Self.widgetSize
        size.width = max(size.width, Self.widgetMinSize.width)
        size.height = max(size.height, Self.widgetMinSize.height)
        return NSRect(x: visible.minX + Self.widgetMargin, y: visible.maxY - size.height - Self.widgetMargin, width: size.width, height: size.height)
    }

    private func enterWidgetMode(animated: Bool) {
        if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        saveFrame(widget: false) // remember the window exactly as it was
        applyTitlebar()
        window.minSize = Self.widgetMinSize
        window.contentMinSize = Self.widgetMinSize
        applyLevel()
        applyShadow()
        isApplyingFrame = true
        window.setFrame(restoredFrame(widget: true), display: true, animate: animated)
        isApplyingFrame = false
        updateTrafficLights(animated: true)
    }

    private func exitWidgetMode() {
        saveFrame(widget: true)
        applyTitlebar()
        window.minSize = Self.normalMinSize
        window.contentMinSize = Self.normalMinSize
        applyLevel()
        applyShadow()
        isApplyingFrame = true
        window.setFrame(restoredFrame(widget: false), display: true, animate: true)
        isApplyingFrame = false
        updateTrafficLights(animated: true)
    }

    /// Called on quit (and safe to call any time).
    func persistState() {
        pendingFrameSave?.cancel()
        saveFrame()
        UserDefaults.standard.synchronize()
    }

    // MARK: Corner snapping (widget mode)

    private lazy var snapGuide: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.cornerCurve = .continuous
        view.layer?.borderWidth = 2
        view.layer?.borderColor = NSColor(white: 1, alpha: 0.55).cgColor
        view.layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        panel.contentView = view
        panel.alphaValue = 0
        return panel
    }()
    private var snapTarget: NSRect?
    private var snapPoll: Timer?

    /// Nearest corner slot for the current size, if the window is close enough to it.
    private func cornerTarget(for frame: NSRect) -> NSRect? {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return nil }
        let m = Self.widgetMargin
        let xs = [visible.minX + m, visible.maxX - frame.width - m]
        let ys = [visible.minY + m, visible.maxY - frame.height - m]
        var best: (NSRect, CGFloat)?
        for x in xs { for y in ys {
            let d = hypot(frame.minX - x, frame.minY - y)
            if d < (best?.1 ?? .infinity) { best = (NSRect(x: x, y: y, width: frame.width, height: frame.height), d) }
        } }
        guard let best, best.1 < 140 else { return nil }
        return best.0
    }

    private func setGuide(_ target: NSRect?) {
        snapTarget = target
        if let target {
            snapGuide.setFrame(target, display: true)
            snapGuide.level = window.level
            snapGuide.order(.below, relativeTo: window.windowNumber)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            snapGuide.animator().alphaValue = target == nil ? 0 : 1
        }
    }

    private func scheduleSnap() {
        guard settings.widgetMode, !isApplyingFrame else { return }
        // While the mouse is down this is a user drag: show/hide the guide as it nears a corner.
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return }
        setGuide(cornerTarget(for: window.frame))
        guard snapPoll == nil else { return }
        snapPoll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, NSEvent.pressedMouseButtons & 1 == 0 else { return }
                timer.invalidate()
                self.snapPoll = nil
                let target = self.snapTarget
                self.setGuide(nil)
                guard let target, target != self.window.frame else { return }
                // Settle into the slot.
                self.isApplyingFrame = true
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.28
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.05)
                    self.window.animator().setFrame(target, display: true)
                }, completionHandler: { MainActor.assumeIsolated { self.isApplyingFrame = false; self.saveFrame() } })
            }
        }
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        scheduleSnap()
        scheduleFrameSave()
    }

    func windowDidResize(_ notification: Notification) { scheduleFrameSave() }

    /// Hard minimum for every resize path (live resize, zoom, restored frames).
    private var currentMinSize: NSSize { settings.widgetMode ? Self.widgetMinSize : Self.normalMinSize }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(width: max(frameSize.width, currentMinSize.width), height: max(frameSize.height, currentMinSize.height))
    }

    func windowWillStartLiveResize(_ notification: Notification) { state.isLiveResizing = true }
    func windowDidEndLiveResize(_ notification: Notification) {
        state.isLiveResizing = false
        saveFrame()
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        state.isFullScreen = true
        if settings.widgetMode { settings.widgetMode = false }
        updateTrafficLights(animated: false)
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        state.isFullScreen = false
        updateTrafficLights(animated: false)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        state.isVisible = window.occlusionState.contains(.visible)
    }
    func windowDidBecomeKey(_ notification: Notification) { state.isKey = true }
    func windowDidResignKey(_ notification: Notification) { state.isKey = false }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect { newFrame }
}

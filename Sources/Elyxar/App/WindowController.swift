import AppKit
import Combine
import SwiftUI

/// Window-level state the SwiftUI views react to.
@MainActor
final class WindowState: ObservableObject {
    @Published var mouseInside = false
    /// Mouse over the top-right corner area (where the pin / options / timing controls live).
    @Published var mouseInTopRight = false
    /// The window changes its size, by hand or by itself. Animations that start meanwhile must not carry places along,
    /// or what they move trails behind the window.
    @Published var isResizing = false
    @Published var isFullScreen = false
    @Published var isVisible = true
    @Published var isKey = true
}

final class LyricsWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// Before anything else gets a press of the mouse.
    var pressed: (() -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { pressed?() }
        super.sendEvent(event)
    }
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
        window.pressed = { [weak self] in self?.holdSnap() }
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
        settings.$widgetMode.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.changeMode() }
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
        // In full screen it would keep macOS from ever leaving it. `windowDidExitFullScreen` makes up for it.
        if !state.isFullScreen { window.collectionBehavior = behavior }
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

    /// What the window's frame is right now. `settings.widgetMode` is already ahead of it while the change is still to come.
    private var frameIsWidget = Settings.shared.widgetMode

    private func saveFrame() {
        // On its way into a corner, the corner counts.
        let corner = isSnapping ? snapTarget : nil
        guard corner != nil || !isApplyingFrame, !state.isFullScreen, !window.styleMask.contains(.fullScreen) else { return }
        UserDefaults.standard.set(NSStringFromRect(corner ?? window.frame), forKey: Self.frameKey(widget: frameIsWidget))
    }

    private var pendingFrameSave: DispatchWorkItem?
    private func scheduleFrameSave() {
        pendingFrameSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveFrame() }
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

    private func changeMode() {
        saveFrame() // remember it exactly as it was
        stopSnap()
        // Out of full screen first. macOS moves the window itself on the way, and stays there if anything changes meanwhile.
        if state.isFullScreen {
            modeWaits = true
            if settings.widgetMode, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            return
        }
        applyTitlebar()
        window.minSize = currentMinSize
        window.contentMinSize = currentMinSize
        applyLevel()
        applyShadow()
        frameIsWidget = settings.widgetMode
        let frame = restoredFrame(widget: frameIsWidget)
        glide(to: frame, duration: window.animationResizeTime(frame))
        updateTrafficLights(animated: true)
    }

    /// Window or widget was chosen in full screen, and comes once that is over.
    private var modeWaits = false

    private var glideTimer: Timer?
    /// Moves the window without holding anything up: clicks work on the way, and the next call turns it round where it is.
    /// (`setFrame(_:display:animate:)` stops the whole app until the window is there.)
    private func glide(to target: NSRect, duration: TimeInterval, curve: UnitCurve? = nil) {
        // Turned round halfway, it doesn't start from rest.
        let curve = curve ?? (isApplyingFrame ? .easeOut : .easeInOut)
        let from = window.frame, start = CACurrentMediaTime()
        glideTimer?.invalidate()
        isApplyingFrame = true
        if target.size != from.size, !state.isResizing { state.isResizing = true }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let time = duration > 0 ? (CACurrentMediaTime() - start) / duration : 1
                guard time < 1 else {
                    self.window.setFrame(target, display: true)
                    self.stopGlide()
                    self.saveFrame()
                    return
                }
                let way = curve.value(at: time)
                func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * way }
                self.window.setFrame(NSRect(x: between(from.minX, target.minX), y: between(from.minY, target.minY),
                                            width: between(from.width, target.width), height: between(from.height, target.height)), display: true)
            }
        }
        glideTimer = timer
        RunLoop.main.add(timer, forMode: .common) // also while a menu is open
    }

    private func stopGlide() {
        glideTimer?.invalidate()
        glideTimer = nil
        isApplyingFrame = false
        isSnapping = false
        if state.isResizing { state.isResizing = false }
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
        snapOnRelease()
    }

    private func snapOnRelease() {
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
                self.beginSnap(to: target)
            }
        }
    }

    private var isSnapping = false
    private func beginSnap(to target: NSRect) {
        isSnapping = true
        snapTarget = target
        glide(to: target, duration: 0.28, curve: .bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.9), endControlPoint: UnitPoint(x: 0.25, y: 1.05)))
    }

    /// Taken hold of while it settles into its corner: it stays in the hand. A click alone lets it go on afterwards.
    private func holdSnap() {
        guard isSnapping else { return }
        stopGlide()
        snapOnRelease()
    }

    private func stopSnap() {
        isSnapping = false
        snapPoll?.invalidate()
        snapPoll = nil
        if snapTarget != nil { setGuide(nil) }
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

    func windowWillStartLiveResize(_ notification: Notification) {
        stopGlide() // the hand on the edge wins
        state.isResizing = true
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        state.isResizing = false
        saveFrame()
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        saveFrame()
        state.isFullScreen = true
        if settings.widgetMode { settings.widgetMode = false }
        updateTrafficLights(animated: false)
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        state.isFullScreen = false
        updateTrafficLights(animated: false)
        applyLevel()
        if modeWaits { modeWaits = false; changeMode() }
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        // Widget chosen while still on the way in, where macOS doesn't turn round.
        if settings.widgetMode { DispatchQueue.main.async { self.window.toggleFullScreen(nil) } }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        state.isVisible = window.occlusionState.contains(.visible)
    }
    func windowDidBecomeKey(_ notification: Notification) { state.isKey = true }
    func windowDidResignKey(_ notification: Notification) { state.isKey = false }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect { newFrame }
}

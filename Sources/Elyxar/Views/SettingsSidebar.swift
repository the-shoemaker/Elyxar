import AppKit
import SwiftUI

/// The Settings sidebar, like viebTune's: quiet rows over the desktop's colours, About at the bottom.
/// Drag its edge to make it wider or narrower, double-click the edge for the usual width.
struct SettingsSidebar: View {
    static let width: CGFloat = 200, narrowest: CGFloat = 170, widest: CGFloat = 300
    /// The width it was last dragged to.
    static var remembered: CGFloat {
        get { let kept = UserDefaults.standard.double(forKey: "settingsSidebarWidth"); return kept > 0 ? min(max(kept, narrowest), widest) : width }
        set { UserDefaults.standard.set(newValue, forKey: "settingsSidebarWidth") }
    }
    private static let rowHeight: CGFloat = 30
    @ObservedObject private var nav = SettingsNavigation.shared
    @ObservedObject private var updater = Updater.shared
    @FocusState private var focused: Bool

    private let order = SettingsPane.allCases

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(order.filter { $0 != .about }) { row($0) }
            }
            .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) { row(.about).padding(.horizontal, 10).padding(.vertical, 10) }
        .background { SettingsSidebarMaterial().ignoresSafeArea() }
        .focusable().focused($focused).focusEffectDisabled()
        .onMoveCommand { direction in
            guard let now = order.firstIndex(of: nav.pane) else { return }
            if direction == .up, now > 0 { nav.pane = order[now - 1] }
            if direction == .down, now < order.count - 1 { nav.pane = order[now + 1] }
        }
    }

    private func row(_ pane: SettingsPane) -> some View {
        let chosen = nav.pane == pane
        return Button { nav.pane = pane; focused = true } label: {
            HStack(spacing: 9) {
                // Every icon gets the same width, so wide ones don't run into the text.
                Image(systemName: pane.symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
                Text(pane.title).lineLimit(1)
                Spacer(minLength: 4)
                if pane == .about, updater.available != nil {
                    Circle().fill(.red).frame(width: 7, height: 7).accessibilityLabel("Update available")
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, maxHeight: Self.rowHeight, alignment: .leading)
            .background(.primary.opacity(chosen ? 0.1 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The desktop's colours, denser at the outer edge and thinner toward the page.
private struct SettingsSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = StableSidebarMaterialView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        (view as? StableSidebarMaterialView)?.preserveSidebar()
    }

    private static let mask: NSImage = {
        let image = NSImage(size: NSSize(width: 220, height: 4), flipped: false) { rect in
            let steps = 10
            // Eased, so no edge shows.
            let colors = (0...steps).map { i in
                let x = CGFloat(i) / CGFloat(steps), t = x * x * (3 - 2 * x)
                return NSColor.black.withAlphaComponent(0.72 - 0.30 * t)
            }
            NSGradient(colors: colors)?.draw(in: rect, angle: 0)
            return true
        }
        image.resizingMode = .stretch
        return image
    }()
}

/// Keeps the sidebar's toggle and animation native, never collapses it just because the window got narrower,
/// and brings back the usual width when its edge is double-clicked (the system would make it as wide as it may get).
private final class StableSidebarMaterialView: NSVisualEffectView {
    private weak var splitController: NSSplitViewController?
    private var clicks: Any?
    private var glide: Task<Void, Never>?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let clicks { NSEvent.removeMonitor(clicks); self.clicks = nil }
        guard window != nil else { return }
        clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true ? nil : event }
        }
        DispatchQueue.main.async { [weak self] in self?.preserveSidebar() }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // While it collapses it is narrower than it can be dragged: not a width to remember.
        guard splitController != nil, size.width >= SettingsSidebar.narrowest, size.width <= SettingsSidebar.widest,
              abs(size.width - SettingsSidebar.remembered) > 0.5 else { return }
        SettingsSidebar.remembered = size.width
    }

    func preserveSidebar() {
        if let splitController { configure(splitController); return }
        guard let root = window?.contentView else { return }
        func find(in view: NSView) -> NSSplitViewController? {
            if let split = view as? NSSplitView, let owner = split.delegate as? NSSplitViewController { return owner }
            for child in view.subviews { if let found = find(in: child) { return found } }
            return nil
        }
        if let owner = find(in: root) { configure(owner) }
    }

    private func configure(_ controller: NSSplitViewController) {
        splitController = controller
        for item in controller.splitViewItems where item.behavior == .sidebar {
            item.minimumThickness = SettingsSidebar.narrowest
            item.maximumThickness = SettingsSidebar.widest
            item.canCollapse = true
            item.canCollapseFromWindowResize = false
            item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
        }
    }

    private func takes(_ event: NSEvent) -> Bool {
        glide?.cancel()
        guard event.clickCount == 2, let window, event.window === window, let split = splitController?.splitView,
              let side = split.arrangedSubviews.first, !split.isSubviewCollapsed(side) else { return false }
        let at = split.convert(event.locationInWindow, from: nil), edge = side.frame.maxX
        // Only where the pointer turns into the arrows, and not up in the title bar.
        guard abs(at.x - edge) <= 5, window.contentLayoutRect.contains(event.locationInWindow) else { return false }
        let from = side.frame.width, to = SettingsSidebar.width
        guard abs(from - to) > 1 else { return true }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { split.setPosition(to, ofDividerAt: 0); return true }
        glide = Task { @MainActor in
            let start = CACurrentMediaTime(), length = 0.28
            while !Task.isCancelled {
                let t = min((CACurrentMediaTime() - start) / length, 1), eased = 1 - pow(1 - t, 3)
                split.setPosition(from + (to - from) * eased, ofDividerAt: 0)
                if t >= 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
        return true
    }
}

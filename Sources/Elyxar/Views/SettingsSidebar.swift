import AppKit
import SwiftUI

/// Whether the sidebar is open and how wide it is, kept between launches.
@MainActor
final class SettingsSidebarState: ObservableObject {
    static let usualWidth: CGFloat = 200
    static let widths: ClosedRange<CGFloat> = 170...280 // the widest still leaves the pages 440 pt in the smallest window
    private let defaults = UserDefaults.standard
    @Published var isOpen: Bool { didSet { defaults.set(!isOpen, forKey: "settingsSidebarClosed") } }
    @Published var width: CGFloat { didSet { defaults.set(Double(width), forKey: "settingsSidebarWidth") } }

    init() {
        isOpen = !defaults.bool(forKey: "settingsSidebarClosed")
        let kept = defaults.double(forKey: "settingsSidebarWidth")
        width = kept > 0 ? min(max(kept, Self.widths.lowerBound), Self.widths.upperBound) : Self.usualWidth
    }

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    func toggle() { withAnimation(calm ? nil : .smooth(duration: 0.3)) { isOpen.toggle() } }
    func restoreUsualWidth() { withAnimation(calm ? nil : .smooth(duration: 0.28)) { width = Self.usualWidth } }
}

/// Sidebar and page side by side. While the system's split view slides open it keeps the page at its old width,
/// which covers half the sidebar until the end and then jumps. Here both follow every frame.
struct SettingsSplit<Page: View>: View {
    @ObservedObject var state: SettingsSidebarState
    @ViewBuilder var page: Page

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(search: .shared)
                .disabled(!state.isOpen)
                .frame(width: state.width)
                .overlay(alignment: .trailing) { Rectangle().fill(.separator).frame(width: 1).ignoresSafeArea() }
                .frame(width: state.isOpen ? state.width : 0, alignment: .trailing)
                .allowsHitTesting(state.isOpen).accessibilityHidden(!state.isOpen)
            page
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                .overlay(alignment: .leading) {
                    if state.isOpen { SettingsSidebarEdge(state: state).frame(width: 9).offset(x: -5).accessibilityHidden(true) }
                }
        }
        // Here and not in the sidebar, so it also works while that is closed.
        .background {
            Button("Search settings") {
                if !state.isOpen { state.toggle() }
                SettingsSearch.shared.focus()
            }
            .keyboardShortcut("f").buttonStyle(.plain).opacity(0).accessibilityHidden(true)
        }
    }
}

/// Search, then quiet rows over the desktop's colours, About at the bottom.
struct SettingsSidebar: View {
    @ObservedObject var search: SettingsSearch
    @ObservedObject private var nav = SettingsNavigation.shared
    @FocusState private var focused: Bool

    private let order = SettingsPane.allCases

    var body: some View {
        VStack(spacing: 8) {
            SettingsSearchField(search: search)
            VStack(spacing: 8) {
                ScrollViewReader { proxy in
                    ScrollView {
                        if search.isOn {
                            SettingsHits(search: search)
                        } else {
                            VStack(spacing: 2) { ForEach(order.filter { $0 != .about }) { row($0) } }
                        }
                    }
                    .scrollIndicators(.never)
                    .onChange(of: search.chosen) { _, id in if search.isOn, let id { proxy.scrollTo(id) } }
                }
                row(.about)
            }
            .focusable().focused($focused).focusEffectDisabled()
            .onMoveCommand { direction in
                guard let now = order.firstIndex(of: nav.pane) else { return }
                if direction == .up, now > 0 { nav.open(order[now - 1]) }
                if direction == .down, now < order.count - 1 { nav.open(order[now + 1]) }
            }
        }
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SettingsSidebarMaterial().ignoresSafeArea() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings pages")
    }

    private func row(_ pane: SettingsPane) -> some View {
        SettingsSidebarRow(pane: pane, chosen: nav.pane == pane) { nav.open(pane); focused = true }
    }
}

private struct SettingsSidebarRow: View {
    let pane: SettingsPane
    let chosen: Bool
    let open: () -> Void
    @ObservedObject private var updater = Updater.shared
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 9) {
                // Every icon gets the same width, so wide ones don't run into the text.
                Image(systemName: pane.symbol).font(.system(size: 13)).foregroundStyle(chosen ? .primary : .secondary).frame(width: 20)
                Text(pane.title).lineLimit(1)
                Spacer(minLength: 4)
                if pane == .about, updater.available != nil {
                    Circle().fill(.red).frame(width: 7, height: 7).accessibilityLabel("Update available")
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .leading)
            .background(.primary.opacity(chosen ? 0.1 : hovering ? 0.045 : 0), in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

// MARK: - Top of a page

/// The page's title stands in the page, and rows fade out beneath it.
struct SettingsHeading: ViewModifier {
    let title: String
    /// For a page that was opened from another one.
    var back: (() -> Void)?

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).keyboardShortcut("[").help("Back (⌘[)").accessibilityLabel("Back")
                    .padding(.leading, -8)
                }
                Text(title).font(.system(size: 20, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 26).padding(.bottom, 6)
            .background { SettingsTopFade().padding(.bottom, -18).ignoresSafeArea(edges: .top) }
        }
    }
}

/// The window's own colour, fading out downward.
struct SettingsTopFade: View {
    var body: some View {
        let base = Color(nsColor: .windowBackgroundColor)
        LinearGradient(stops: (0...8).map { i in
            let x = Double(i) / 8 // eased, so no edge shows
            return .init(color: base.opacity(1 - x * x * (3 - 2 * x)), location: 0.6 + 0.4 * x)
        }, startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: - AppKit parts

/// The desktop's colours, denser at the outer edge and thinner toward the page.
private struct SettingsSidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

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

/// Drag to resize; a double-click brings back the usual width.
private struct SettingsSidebarEdge: NSViewRepresentable {
    let state: SettingsSidebarState
    func makeNSView(context: Context) -> Handle { Handle(state: state) }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        private let state: SettingsSidebarState
        private var start: (pointer: CGFloat, width: CGFloat)?

        init(state: SettingsSidebarState) { self.state = state; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

        override func mouseDown(with event: NSEvent) {
            guard event.clickCount < 2 else {
                start = nil
                state.restoreUsualWidth()
                return
            }
            start = (event.locationInWindow.x, state.width)
        }
        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let range = SettingsSidebarState.widths
            state.width = min(max(start.width + event.locationInWindow.x - start.pointer, range.lowerBound), range.upperBound)
        }
        override func mouseUp(with event: NSEvent) { start = nil }
    }
}

/// The sidebar button, at a fixed place beside the window buttons. The system's own one sits in the toolbar
/// and jumps to the other side whenever the sidebar slides open.
final class SettingsSidebarToggle: NSTitlebarAccessoryViewController {
    private let state: SettingsSidebarState

    init(state: SettingsSidebarState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
        layoutAttribute = .leading
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let button = NSButton(image: NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Toggle Sidebar") ?? NSImage(),
                              target: self, action: #selector(toggle))
        button.isBordered = false
        button.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        button.contentTintColor = .secondaryLabelColor
        button.keyEquivalent = "s"
        button.keyEquivalentModifierMask = [.command, .control]
        button.toolTip = "Show or hide the sidebar (⌃⌘S)"
        button.frame = NSRect(x: 6, y: 0, width: 32, height: 28)
        let container = Container(frame: NSRect(x: 0, y: 0, width: 44, height: 28))
        container.addSubview(button)
        view = container
    }

    @objc private func toggle() { state.toggle() }

    /// Level with the window buttons, whatever height the title bar has.
    private final class Container: NSView {
        override func layout() {
            super.layout()
            guard let button = subviews.first, let close = window?.standardWindowButton(.closeButton) else { return }
            button.frame.origin.y = convert(NSPoint(x: 0, y: close.bounds.midY), from: close).y - button.frame.height / 2
        }
    }
}

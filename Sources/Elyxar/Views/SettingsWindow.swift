import AppKit
import SwiftUI

/// The panes in the Settings sidebar.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, lyrics, appearance, shortcuts, covers, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .lyrics: "Lyrics"
        case .appearance: "Appearance"
        case .shortcuts: "Shortcuts"
        case .covers: "Covers"
        case .permissions: "Permissions"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .lyrics: "music.note.list"
        case .appearance: "paintbrush"
        case .shortcuts: "command"
        case .covers: "photo.on.rectangle"
        case .permissions: "hand.raised"
        case .about: "info.circle"
        }
    }
}

/// Which page is showing, shared by the sidebar, the search and the window.
@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    /// A page opened from About, in its place.
    enum AboutPage { case privacy, credits, releases }
    @Published private(set) var pane: SettingsPane {
        didSet { UserDefaults.standard.set(pane.rawValue, forKey: "settingsPane") }
    }
    @Published var aboutPage: AboutPage?

    private init() {
        pane = SettingsPane(rawValue: UserDefaults.standard.string(forKey: "settingsPane") ?? "") ?? .general
    }

    func open(_ pane: SettingsPane) {
        if aboutPage != nil { aboutPage = nil }
        if self.pane != pane { self.pane = pane }
    }
}

/// Settings window: sidebar and page from SettingsSidebar.swift reach up to the top edge, the titles stand in the pages.
@MainActor
final class SettingsWindowController: NSWindowController {
    static let size = CGSize(width: 760, height: 580)
    static let minSize = CGSize(width: 720, height: 440)
    static let maxSize = CGSize(width: 1200, height: CGFloat.greatestFiniteMagnitude)

    init() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Elyxar Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        // An empty toolbar gives the window buttons their usual room beside the sidebar.
        window.toolbar = NSToolbar(identifier: "settings")
        window.toolbarStyle = .unifiedCompact
        window.isReleasedWhenClosed = false
        window.level = .floating // stays above a lyrics window that is kept on top
        window.collectionBehavior.insert(.fullScreenNone)
        window.contentMinSize = Self.minSize
        window.contentMaxSize = Self.maxSize
        let sidebar = SettingsSidebarState()
        let host = NSHostingView(rootView: SettingsView(sidebar: sidebar))
        host.sizingOptions = [.minSize, .maxSize]
        host.sceneBridgingOptions = [] // title and toolbar are the window's own
        window.contentView = host
        super.init(window: window)
        window.addTitlebarAccessoryViewController(SettingsSidebarToggle(state: sidebar))
        if !window.setFrameUsingName("ElyxarSettings") { window.center() }
        window.setFrameAutosaveName("ElyxarSettings")
    }

    required init?(coder: NSCoder) { fatalError() }
}

struct SettingsView: View {
    static let size = SettingsWindowController.size
    @ObservedObject var sidebar: SettingsSidebarState
    @ObservedObject private var nav = SettingsNavigation.shared

    var body: some View {
        SettingsSplit(state: sidebar) {
            Group {
                switch nav.pane {
                case .general: GeneralPane()
                case .lyrics: LyricsPane()
                case .appearance: AppearancePane()
                case .shortcuts: ShortcutsPane()
                case .covers: CoversPane()
                case .permissions: PermissionsPane()
                case .about: AboutPane()
                }
            }
            .modifier(SettingsLanding(target: SettingsSearch.shared.target, pane: nav.pane))
        }
        .frame(minWidth: SettingsWindowController.minSize.width, maxWidth: SettingsWindowController.maxSize.width,
               minHeight: SettingsWindowController.minSize.height)
        .animation(nil, value: nav.pane)
    }
}

// MARK: - Building blocks

/// A scrolling page of cards.
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ pane: SettingsPane, @ViewBuilder content: () -> Content) {
        title = pane.title
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle(title).padding(.horizontal, 6).padding(.bottom, -8)
                content
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.always) // rubber band like every native page, even when it all fits
        .pageTop(title)
    }
}

/// Rounded group with its heading inside, rows separated by inset hairlines.
private struct SettingsCard<Content: View, Accessory: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: String? = nil, footer: String? = nil,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if let title {
                    HStack {
                        Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        Spacer()
                        accessory
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 13)
                    .padding(.bottom, 4)
                }
                _VariadicView.Tree(DividedRows()) { content }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            if let footer {
                Text(footer)
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
    }
}

/// Puts an inset hairline between rows (macOS 14 has no public subview API).
private struct DividedRows: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last { Divider().padding(.leading, 16) }
        }
    }
}

/// One line in a card: tinted icon, title (and a quiet subtitle), control on the right.
private struct SettingsRow<Trailing: View>: View {
    var symbol: String?
    var tint: Color = .primary
    let title: String
    var subtitle: String?
    /// The row's name for the search, when its title changes.
    var spot: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .symbolVariant(.fill)
                    .foregroundStyle(tint)
                    .frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false) // titles never wrap; the control gives way
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 46)
        .spot(spot ?? title)
    }
}

private struct ToggleRow: View {
    var symbol: String?
    var tint: Color = .primary
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var body: some View {
        SettingsRow(symbol: symbol, tint: tint, title: title, subtitle: subtitle) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
    }
}

private struct SliderRow: View {
    var symbol: String?
    var tint: Color = .primary
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var format: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
    var body: some View {
        SettingsRow(symbol: symbol, tint: tint, title: title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range).accessibilityLabel(title).frame(minWidth: 110, idealWidth: 220, maxWidth: 220)
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
            }
        }
    }
}

/// Native segmented control, sized to its content.
private struct SegmentedPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var body: some View {
        // Segmented while there's room, a compact pop-up menu when the window is narrow.
        ViewThatFits(in: .horizontal) {
            picker.pickerStyle(.segmented).fixedSize()
            picker.pickerStyle(.menu).fixedSize()
        }
    }

    private var picker: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
        }
        .labelsHidden()
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject private var login = LoginItem.shared

    var body: some View {
        SettingsPage(.general) {
            SettingsCard {
                SettingsRow(symbol: "power", title: "Open at Login",
                            subtitle: login.needsApproval ? "Still off in System Settings, under Login Items." : login.problem) {
                    if login.needsApproval { Button("Open Settings") { login.openSystemSettings() } }
                    Toggle("Open at Login", isOn: Binding(get: { login.isOn }, set: { login.set($0) })).toggleStyle(.switch).labelsHidden()
                }
                SettingsRow(symbol: "hand.wave", tint: .yellow, title: "Show Welcome Again") {
                    Button("Show") { Screens.shared.show(.welcome) }
                }
            }
        }
        .onAppear { login.refresh() }
    }
}

// MARK: - Lyrics

private struct LyricsPane: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        SettingsPage(.lyrics) {
            SettingsCard(footer: "Not Synced shows the lyrics as a plain list you scroll yourself. Duets keep each singer on their own side.") {
                SettingsRow(symbol: "waveform", title: "Sync") {
                    SegmentedPicker(selection: $settings.syncMode, options: SyncMode.allCases.map { ($0, $0.title) })
                }
                SettingsRow(symbol: "text.line.first.and.arrowtriangle.forward", title: "Display",
                            subtitle: settings.syncOff ? "Only while the lyrics are synced." : nil) {
                    SegmentedPicker(selection: $settings.displayMode, options: DisplayMode.allCases.map { ($0, $0.title) })
                        .disabled(settings.syncOff)
                }
                SettingsRow(symbol: "text.aligncenter", title: "Alignment") {
                    SegmentedPicker(selection: $settings.alignment, options: LyricsAlignment.allCases.map { ($0, $0.title) })
                }
            }

            SettingsCard("Timing") {
                ToggleRow(symbol: "ear", tint: .orange, title: "Listen & Sync New Songs",
                          subtitle: "Listens for a few seconds when a song starts and lines the lyrics up. Never overrides a timing you set yourself.",
                          isOn: Binding(get: { settings.autoSyncListening }, set: { on in
                              settings.autoSyncListening = on
                              if on { AudioSync.shared.requestPermissions() }
                          }))
            }
        }
    }
}

// MARK: - Appearance

/// The window and the widget each remember their own look and behaviour.
private struct AppearancePane: View {
    @ObservedObject private var settings = Settings.shared
    @AppStorage("settingsEditsWidget") private var widget = false

    private func bind<T>(_ window: ReferenceWritableKeyPath<Settings, T>, _ widgetPath: ReferenceWritableKeyPath<Settings, T>) -> Binding<T> {
        let path = widget ? widgetPath : window
        return Binding(get: { settings[keyPath: path] }, set: { settings[keyPath: path] = $0 })
    }

    var body: some View {
        SettingsPage(.appearance) {
            SettingsCard(accessory: { EmptyView() }) {
                SettingsRow(symbol: widget ? "rectangle.inset.topleft.filled" : "macwindow", title: widget ? "Widget" : "Window",
                            subtitle: widget ? "A small floating strip that snaps to screen corners."
                                             : "The regular lyrics window, with the player beside wide windows.",
                            spot: "Look") {
                    SegmentedPicker(selection: $widget, options: [(false, "Window"), (true, "Widget")])
                }
                SettingsRow(symbol: settings.widgetMode == widget ? "checkmark.circle.fill" : "arrow.left.arrow.right",
                            tint: settings.widgetMode == widget ? .green : .accentColor,
                            title: settings.widgetMode == widget ? "In use now" : "Not in use", spot: "In Use") {
                    if settings.widgetMode != widget {
                        Button(widget ? "Switch to Widget" : "Switch to Window") { settings.widgetMode = widget }
                    }
                }
            }

            SettingsCard("Background") {
                SliderRow(symbol: "circle.lefthalf.filled", title: "Darkness", value: bind(\.backgroundOpacity, \.widgetOpacity))
                SliderRow(symbol: "drop", title: "Blur", value: bind(\.backgroundBlur, \.widgetBlur))
            }

            SettingsCard("Text") {
                ToggleRow(symbol: "textformat.size", title: "Automatic Size", subtitle: "Fits the text to the window.",
                          isOn: bind(\.autoTextSize, \.widgetAutoTextSize))
                SliderRow(symbol: "textformat", title: "Size", value: bind(\.textSize, \.widgetTextSize), range: 12...80,
                          format: { "\(Int($0.rounded())) pt" })
                    .disabled(bind(\.autoTextSize, \.widgetAutoTextSize).wrappedValue)
                    .opacity(bind(\.autoTextSize, \.widgetAutoTextSize).wrappedValue ? 0.5 : 1)
            }

            SettingsCard("Show") {
                ToggleRow(symbol: "photo", title: "Artwork", isOn: bind(\.windowShowArtwork, \.widgetShowArtwork))
                ToggleRow(symbol: "playpause", title: "Player",
                          subtitle: widget ? "While the pointer is over the widget." : "Beside wide windows, on hover in narrow ones.",
                          isOn: bind(\.windowShowPlayer, \.widgetShowPlayer))
                ToggleRow(symbol: "minus", title: "Progress Line", isOn: bind(\.windowShowProgress, \.widgetShowProgress))
            }

            SettingsCard("Behaviour") {
                ToggleRow(symbol: "pin", tint: .orange, title: "Keep on Top", isOn: bind(\.windowOnTop, \.widgetOnTop))
                ToggleRow(symbol: "cursorarrow.slash", tint: .orange, title: "Click-Through",
                          subtitle: "Clicks pass through the lyrics. Buttons and player stay usable.",
                          isOn: bind(\.windowClickThrough, \.widgetClickThrough))
                ToggleRow(symbol: "circle.grid.2x1", title: "Window Buttons Only on Hover", isOn: bind(\.windowLightsOnHover, \.widgetLightsOnHover))
                ToggleRow(symbol: "ellipsis.circle", title: "Top Buttons Only on Hover", isOn: bind(\.windowButtonsOnHover, \.widgetButtonsOnHover))
                ToggleRow(symbol: "plusminus", title: "Timing Control on Hover", isOn: bind(\.windowTimingOnHover, \.widgetTimingOnHover))
            }
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutsPane: View {
    var body: some View {
        SettingsPage(.shortcuts) {
            SettingsCard("Global Shortcuts",
                         footer: "Click a shortcut and press the keys, then Return to save or Esc to cancel. Hover to remove one. A time like “5 s” switches back by itself; pressing the shortcut again switches back right away.") {
                ForEach(HotKeyAction.allCases) { action in
                    SettingsRow(symbol: action.symbol, title: action.title) {
                        HStack(spacing: 10) {
                            if action.supportsDuration { ShortcutDurationMenu(action: action) }
                            ShortcutRecorder(action: action)
                        }
                    }
                }
            }
            SettingsCard("In the Lyrics Window") {
                SettingsRow(symbol: "arrow.up.arrow.down", title: "Previous / Next Line") { KeyCaps(keys: ["↑", "↓"]) }
                SettingsRow(symbol: "square.and.arrow.down", title: "Save Lyrics File") { KeyCaps(keys: ["⌘", "S"]) }
                SettingsRow(symbol: "gearshape", title: "Settings") { KeyCaps(keys: ["⌘", ","]) }
            }
        }
    }
}

private struct KeyCaps: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// "Stays" or "for 5s": a shortcut can switch something on only for a while (then it switches back).
private struct ShortcutDurationMenu: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared

    private var options: [Double] { action == .timing ? [2, 3, 5, 10] : [0, 3, 5, 10, 30, 60] }

    private func label(_ seconds: Double) -> String {
        if seconds == 0 { return "Stays" }
        return seconds < 60 ? "\(Int(seconds)) s" : "\(Int(seconds / 60)) min"
    }

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { seconds in
                Button { center.setDuration(seconds, for: action) } label: {
                    if seconds == action.duration { Label(label(seconds), systemImage: "checkmark") } else { Text(label(seconds)) }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(label(action.duration))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(action == .timing ? "How long the timing control stays visible" : "Switch back automatically after a while")
    }
}

// MARK: - Covers

private struct CoversPane: View {
    @ObservedObject private var settings = Settings.shared
    @State private var cacheSize: Int64 = ArtworkCache.sizeOnDisk()

    var body: some View {
        SettingsPage(.covers) {
            SettingsCard("Artwork", footer: "High-quality covers come from the iTunes catalog.") {
                ToggleRow(symbol: "photo.badge.arrow.down", tint: .pink, title: "Find Missing Covers Online",
                          subtitle: "When a player doesn’t provide artwork.", isOn: $settings.fetchCovers)
                ToggleRow(symbol: "sparkles", tint: .pink, title: "Replace Low-Quality Covers",
                          subtitle: "Swaps small or blurry artwork for a sharp version.", isOn: $settings.upgradeCovers)
            }
            SettingsCard("Cache") {
                SettingsRow(symbol: "internaldrive", tint: .secondary,
                            title: ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file) + " of 1 GB",
                            subtitle: "The oldest covers are removed first.", spot: "Cache") {
                    Button("Clear Cache") {
                        ArtworkCache.clear()
                        cacheSize = ArtworkCache.sizeOnDisk()
                    }
                    .disabled(cacheSize == 0)
                }
            }
        }
        .onAppear { cacheSize = ArtworkCache.sizeOnDisk() }
    }
}

// MARK: - Permissions

/// Two buttons side by side, or on top of each other where the page is too narrow for their titles.
private struct ButtonPair<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { content }.fixedSize()
            VStack(alignment: .trailing, spacing: 6) { content }.fixedSize()
        }
        .layoutPriority(1)
    }
}

private struct PermissionsPane: View {
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        SettingsPage(.permissions) {
            SettingsCard("Listen & Sync", footer: "Only needed to line lyrics up automatically. Audio is processed on this Mac and never stored.") {
                ForEach(Permissions.Kind.allCases) { kind in
                    let state = permissions.states[kind] ?? .notAsked
                    SettingsRow(symbol: kind.symbol, tint: state == .granted ? .green : state == .denied ? .red : .accentColor,
                                title: kind.title,
                                subtitle: state == .denied ? "Off. Ask again, or turn it on in System Settings." : kind.detail) {
                        switch state {
                        case .granted:
                            Text("Allowed").foregroundStyle(.secondary)
                        case .notAsked:
                            Button("Allow") { permissions.request(kind) }
                        case .denied:
                            ButtonPair {
                                Button("Ask Again") { permissions.resetAndRequest(kind) }
                                Button("Open Settings") { permissions.openSettings(kind) }
                            }
                        }
                    }
                }
            }
            SettingsCard {
                SettingsRow(symbol: "arrow.clockwise", tint: .secondary, title: "Just Changed Something?",
                            subtitle: permissions.restartSuggested ? "Permission granted. Restart Elyxar so macOS applies it." : nil) {
                    ButtonPair {
                        Button("Recheck") { permissions.refresh() }
                        Button("Restart Elyxar") { Permissions.relaunch() }
                    }
                }
            }
        }
        .onAppear { permissions.refresh() }
    }
}

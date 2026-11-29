import AppKit
import SwiftUI

/// The panes in the Settings sidebar.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, appearance, shortcuts, covers, permissions, about
    var id: String { rawValue }

    /// Pinned to the bottom of the sidebar.
    static let main: [SettingsPane] = [.general, .appearance, .shortcuts, .covers, .permissions]

    var title: String {
        switch self {
        case .general: "General"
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
        case .appearance: "paintbrush"
        case .shortcuts: "command"
        case .covers: "photo.on.rectangle"
        case .permissions: "hand.raised"
        case .about: "info.circle"
        }
    }
}

/// Which pane is showing (shared by the sidebar, the detail and the window title).
@MainActor
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var pane: SettingsPane {
        didSet { UserDefaults.standard.set(pane.rawValue, forKey: "settingsPane") }
    }
    private init() {
        pane = SettingsPane(rawValue: UserDefaults.standard.string(forKey: "settingsPane") ?? "") ?? .general
    }
}

/// Settings window: an AppKit split view with a classic full-height sidebar (solid sidebar material and a
/// hairline divider, not the floating glass panel), a unified toolbar and the pane's title over the content.
@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    static let size = CGSize(width: 760, height: 580)
    static let minSize = CGSize(width: 660, height: 440)
    static let maxSize = CGSize(width: 1100, height: 1000)
    private var titleWatch: Any?
    private let split = SettingsSplitViewController()
    private static let separatorID = NSToolbarItem.Identifier("ElyxarSettings.separator")
    private static let titleID = NSToolbarItem.Identifier("ElyxarSettings.title")
    /// The pane title, drawn as a toolbar item right after the sidebar (the window's own title would sit by the
    /// window buttons, since the sidebar here is a plain split item and not the floating glass one).
    private let titleLabel: NSTextField = {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 15, weight: .bold)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        return label
    }()

    init() {
        let split = self.split
        let sidebarHost = NSHostingController(rootView: SettingsSidebar())
        sidebarHost.sizingOptions = []
        let sidebar = NSSplitViewItem(viewController: SidebarMaterialController(content: sidebarHost))
        sidebar.canCollapse = true
        sidebar.allowsFullHeightLayout = true   // the sidebar runs up behind the toolbar, no band over it
        sidebar.titlebarSeparatorStyle = .none  // the toolbar's hairline only spans the pane
        sidebar.holdingPriority = .init(260)
        sidebar.minimumThickness = 210
        sidebar.maximumThickness = 210
        let detailHost = NSHostingController(rootView: SettingsDetail())
        detailHost.sizingOptions = []
        split.addSplitViewItem(sidebar)
        let detail = NSSplitViewItem(viewController: detailHost)
        detail.titlebarSeparatorStyle = .line
        split.addSplitViewItem(detail)

        let window = NSWindow(contentViewController: split)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.contentMinSize = Self.minSize
        window.contentMaxSize = Self.maxSize
        window.collectionBehavior.insert(.fullScreenNone)
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .line
        window.isReleasedWhenClosed = false
        window.level = .floating // stays above a lyrics window that is kept on top
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "ElyxarSettings")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar

        // Opens at the size it was left at (within the limits), centred the first time.
        window.setContentSize(Self.size)
        if !window.setFrameUsingName("ElyxarSettings") { window.center() }
        window.setFrameAutosaveName("ElyxarSettings")

        let nav = SettingsNavigation.shared
        window.title = nav.pane.title
        titleWatch = nav.$pane.sink { [weak window, titleLabel] pane in
            window?.title = pane.title
            titleLabel.stringValue = pane.title
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // The tracking separator follows the sidebar's divider, so the title sits over the pane.
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, .toggleSidebar, Self.separatorID, Self.titleID, .flexibleSpace]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case Self.separatorID:
            return NSTrackingSeparatorToolbarItem(identifier: id, splitView: split.splitView, dividerIndex: 0)
        case Self.titleID:
            let item = NSToolbarItem(itemIdentifier: id)
            // Inset from the divider like the system's own titles, lined up with the cards below.
            let container = NSStackView(views: [titleLabel])
            container.edgeInsets = NSEdgeInsets(top: 0, left: 15.5, bottom: 0, right: 0)
            item.view = container
            item.isBordered = false
            item.label = ""
            return item
        default:
            return nil
        }
    }
}

/// Collapses and expands the sidebar with a soft animation. While the sidebar opens, its part of the toolbar
/// is briefly too narrow for the sidebar button, and AppKit would flash the overflow chevron; the button is
/// hidden for those moments (a hidden item never overflows) and comes back when the sidebar is open.
private final class SettingsSplitViewController: NSSplitViewController {
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(toggleSidebar(_:)) ? true : super.validateUserInterfaceItem(item)
    }

    override func toggleSidebar(_ sender: Any?) {
        guard let sidebar = splitViewItems.first else { return }
        let expanding = sidebar.isCollapsed
        guard #available(macOS 15, *),
              let button = view.window?.toolbar?.items.first(where: { $0.itemIdentifier == .toggleSidebar }) else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                context.allowsImplicitAnimation = false
                sidebar.isCollapsed.toggle()
            }
            return
        }
        if expanding { button.isHidden = true }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)
            context.allowsImplicitAnimation = true
            sidebar.animator().isCollapsed = !expanding
        }, completionHandler: {
            button.isHidden = false
        })
    }
}

/// Classic sidebar background: the system sidebar material, full height, dimming with the window.
private final class SidebarMaterialController: NSViewController {
    private let content: NSViewController
    init(content: NSViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let material = NSVisualEffectView()
        material.material = .sidebar
        material.blendingMode = .behindWindow
        material.state = .followsWindowActiveState
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        material.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.leadingAnchor.constraint(equalTo: material.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: material.trailingAnchor),
            content.view.topAnchor.constraint(equalTo: material.topAnchor),
            content.view.bottomAnchor.constraint(equalTo: material.bottomAnchor),
        ])
        view = material
    }
}

/// The sidebar: items start right under the toolbar and scroll (with the usual rubber band); About sits at the bottom.
private struct SettingsSidebar: View {
    @ObservedObject private var nav = SettingsNavigation.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsPane.main) { SidebarRow(pane: $0, selected: nav.pane == $0) { nav.pane = $0 } }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
        .scrollBounceBehavior(.always)
        .scrollIndicators(.never)
        // Rows fade out softly as they scroll up under the window buttons, like a system sidebar.
        .mask {
            // Measured from the window's top edge: hidden behind the toolbar (52 pt), soft fade just below it.
            VStack(spacing: 0) {
                Color.clear.frame(height: 38)
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 20)
                Color.black
            }
            .ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarRow(pane: .about, selected: nav.pane == .about) { nav.pane = $0 }
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct SidebarRow: View {
    let pane: SettingsPane
    let selected: Bool
    let select: (SettingsPane) -> Void
    @State private var hovering = false

    var body: some View {
        Button { select(pane) } label: {
            HStack(spacing: 10) {
                Image(systemName: pane.symbol)
                    .font(.system(size: 17, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 26)
                Text(pane.title)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(selected ? 0.1 : hovering ? 0.05 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct SettingsDetail: View {
    @ObservedObject private var nav = SettingsNavigation.shared

    var body: some View {
        Group {
            switch nav.pane {
            case .general: GeneralPane()
            case .appearance: AppearancePane()
            case .shortcuts: ShortcutsPane()
            case .covers: CoversPane()
            case .permissions: PermissionsPane()
            case .about: AboutPane()
            }
        }
        .id(nav.pane)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Both columns side by side, for snapshots.
struct SettingsView: View {
    static let size = SettingsWindowController.size
    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar().frame(width: 210)
            Divider()
            SettingsDetail()
        }
    }
}

// MARK: - Building blocks

/// A scrolling page of cards.
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 20) // the pane title in the toolbar lines up with this edge
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.always) // rubber band like every native page, even when it all fits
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
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden()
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
                Slider(value: $value, in: range).frame(minWidth: 110, idealWidth: 220, maxWidth: 220)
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
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        SettingsPage {
            SettingsCard("Lyrics", footer: "Not Synced shows the lyrics as a plain list you scroll yourself. Duets keep each singer on their own side.") {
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

            SettingsCard("Updates") {
                if updater.isAvailable {
                    ToggleRow(symbol: "arrow.down.circle", tint: .green, title: "Check Automatically", isOn: $updater.automaticallyChecks)
                }
                SettingsRow(symbol: "shippingbox", tint: .secondary, title: "Version \(AboutPane.version)",
                            subtitle: updater.isAvailable ? nil : "Builds from source don’t update themselves.") {
                    Button("Check Now") { updater.checkForUpdates() }.disabled(!updater.isAvailable)
                }
            }

            SettingsCard {
                SettingsRow(symbol: "hand.wave", tint: .yellow, title: "Welcome Screen") {
                    Button("Show Again") { AppDelegate.shared?.showOnboarding() }
                }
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
        SettingsPage {
            SettingsCard(accessory: { EmptyView() }) {
                SettingsRow(symbol: widget ? "rectangle.inset.topleft.filled" : "macwindow", title: widget ? "Widget" : "Window",
                            subtitle: widget ? "A small floating strip that snaps to screen corners."
                                             : "The regular lyrics window, with the player beside wide windows.") {
                    SegmentedPicker(selection: $widget, options: [(false, "Window"), (true, "Widget")])
                }
                SettingsRow(symbol: settings.widgetMode == widget ? "checkmark.circle.fill" : "arrow.left.arrow.right",
                            tint: settings.widgetMode == widget ? .green : .accentColor,
                            title: settings.widgetMode == widget ? "In use now" : "Not in use") {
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
        SettingsPage {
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
        SettingsPage {
            SettingsCard("Artwork", footer: "High-quality covers come from the iTunes catalog.") {
                ToggleRow(symbol: "photo.badge.arrow.down", tint: .pink, title: "Find Missing Covers Online",
                          subtitle: "When a player doesn’t provide artwork.", isOn: $settings.fetchCovers)
                ToggleRow(symbol: "sparkles", tint: .pink, title: "Replace Low-Quality Covers",
                          subtitle: "Swaps small or blurry artwork for a sharp version.", isOn: $settings.upgradeCovers)
            }
            SettingsCard("Cache") {
                SettingsRow(symbol: "internaldrive", tint: .secondary,
                            title: ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file) + " of 1 GB",
                            subtitle: "The oldest covers are removed first.") {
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

private struct PermissionsPane: View {
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        SettingsPage {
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
                            HStack {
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
                    HStack {
                        Button("Recheck") { permissions.refresh() }
                        Button("Restart Elyxar") { Permissions.relaunch() }
                    }
                }
            }
        }
        .onAppear { permissions.refresh() }
    }
}

// MARK: - About

private struct AboutPane: View {
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String
        return build.map { $0 == short ? short : "\(short) (\($0))" } ?? short
    }

    private var repo: URL {
        if let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
           let range = feed.range(of: "/releases/"), let url = URL(string: String(feed[..<range.lowerBound])) { return url }
        return URL(string: "https://github.com/the-shoemaker/Elyxar")!
    }

    var body: some View {
        SettingsPage {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                Text("Elyxar").font(.system(size: 22, weight: .semibold))
                Text("Version \(Self.version)").foregroundStyle(.secondary)
                Text("Lyrics for whatever is playing on your Mac.").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

            SettingsCard("Lyrics Come From") {
                SettingsRow(symbol: "music.note.list", title: "LRCLIB", subtitle: "A free, open lyrics database.") {
                    Link("lrclib.net", destination: URL(string: "https://lrclib.net")!)
                }
                SettingsRow(symbol: "cloud", title: "NetEase Cloud Music", subtitle: "Fallback when LRCLIB has nothing.") { EmptyView() }
                SettingsRow(symbol: "doc.text", title: "Your Files", subtitle: "Imported or dropped on the window.") { EmptyView() }
            }
            SettingsCard {
                SettingsRow(symbol: "chevron.left.forwardslash.chevron.right", title: "Source Code", subtitle: "Free and open source, MIT license.") {
                    Link("GitHub", destination: repo)
                }
            }
        }
    }
}

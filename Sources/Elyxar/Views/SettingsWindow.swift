import AppKit
import SwiftUI

/// The settings window. Window, sidebar, search, cards and About come from `Parts/`; here is what's in them.
/// What the search finds is in SettingsSearch.swift, the texts of About in App/About.swift.
@MainActor
enum SettingsWindow {
    static let nav = PartNav(start: "general") { settingsEntries() }
    /// Appearance shows either the window's settings or the widget's.
    static let editsWidget = "settingsEditsWidget"
    private static let window = PartWindow(title: String(localized: "Elyxar Settings"), nav: nav, level: .floating) { SettingsRoot() } // above a lyrics window that is kept on top

    /// `page` as in `SettingsRoot`, or nil for where it was left.
    static func show(_ page: String? = nil) {
        Permissions.shared.refresh()
        window.show(page)
    }
    static var current: NSWindow? { window.window }
}

struct SettingsRoot: View {
    /// One plain list, without gaps or titles.
    private let pages = [[
        PartTab("general", "General", "gearshape"), PartTab("lyrics", "Lyrics", "music.note.list"),
        PartTab("appearance", "Appearance", "paintbrush"), PartTab("shortcuts", "Shortcuts", "command"),
        PartTab("covers", "Covers", "photo.on.rectangle"), PartTab("permissions", "Permissions", "hand.raised"),
    ]]

    var body: some View {
        PartSettings(nav: SettingsWindow.nav, groups: pages) { id in
            switch id {
            case "lyrics": LyricsPage()
            case "appearance": AppearancePage()
            case "shortcuts": ShortcutsPage()
            case "covers": CoversPage()
            case "permissions": PermissionsPage()
            case _ where PartAbout.pages.contains(id): AboutPage(page: id)
            default: GeneralPage()
            }
        }
    }
}

// MARK: - Building blocks

/// Two buttons side by side, or on top of each other where the page is too narrow for their titles.
private struct ButtonPair<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { content }.fixedSize()
            VStack(alignment: .trailing, spacing: 6) { content }.fixedSize()
        }
    }
}

// MARK: - General

private struct GeneralPage: View {
    @ObservedObject private var login = LoginItem.shared

    var body: some View {
        PartPage("General") {
            PartCard {
                Toggle(isOn: Binding(get: { login.isOn }, set: { login.set($0) })) {
                    Text("Open at Login")
                    if let problem = login.problem { Text(verbatim: problem) }
                }
                .partSpot("login")
                if login.needsApproval {
                    LabeledContent("Still off in System Settings, under Login Items.") { Button("Open Settings") { login.openSystemSettings() } }
                }
                LabeledContent("Show Welcome Again") { Button("Show") { Screens.shared.show(.welcome) } }.partSpot("welcome")
            }
        }
        .onAppear { login.refresh() }
    }
}

// MARK: - Lyrics

private struct LyricsPage: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        PartPage("Lyrics") {
            PartCard(note: "Not Synced shows the lyrics as a plain list you scroll yourself. Duets keep each singer on their own side.") {
                PartPicker("Sync", segmented: true, selection: $settings.syncMode) { ForEach(SyncMode.allCases) { Text(verbatim: $0.title).tag($0) } }.partSpot("sync")
                PartPicker("Display", note: settings.syncOff ? "Only while the lyrics are synced." : nil, segmented: true, selection: $settings.displayMode) { ForEach(DisplayMode.allCases) { Text(verbatim: $0.title).tag($0) } }
                    .disabled(settings.syncOff).partSpot("display")
                PartPicker("Alignment", segmented: true, selection: $settings.alignment) { ForEach(LyricsAlignment.allCases) { Text(verbatim: $0.title).tag($0) } }.partSpot("alignment")
            }
            PartCard("Timing") {
                Toggle(isOn: Binding(get: { settings.autoSyncListening }, set: { on in
                    settings.autoSyncListening = on
                    if on { AudioSync.shared.requestPermissions() }
                })) {
                    Text("Listen & Sync New Songs")
                    Text("Listens for a few seconds when a song starts and lines the lyrics up. Never overrides a timing you set yourself.")
                }
                .partSpot("listen")
            }
        }
    }
}

// MARK: - Appearance

/// The window and the widget each remember their own look and behaviour.
private struct AppearancePage: View {
    @ObservedObject private var settings = Settings.shared
    @AppStorage(SettingsWindow.editsWidget) private var widget = false

    private func bind<T>(_ window: ReferenceWritableKeyPath<Settings, T>, _ widgetPath: ReferenceWritableKeyPath<Settings, T>) -> Binding<T> {
        let path = widget ? widgetPath : window
        return Binding(get: { settings[keyPath: path] }, set: { settings[keyPath: path] = $0 })
    }
    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
    private var isAutomatic: Bool { bind(\.autoTextSize, \.widgetAutoTextSize).wrappedValue }

    var body: some View {
        PartPage("Appearance") {
            PartCard {
                PartPicker(widget ? "Widget" : "Window",
                           note: widget ? "A small floating strip that snaps to screen corners." : "The regular lyrics window, with the player beside wide windows.",
                           segmented: true, selection: $widget) { Text("Window").tag(false); Text("Widget").tag(true) }
                    .partSpot("look")
                LabeledContent(settings.widgetMode == widget ? "In Use Now" : "Not in Use") {
                    if settings.widgetMode != widget {
                        Button(widget ? "Switch to Widget" : "Switch to Window") { settings.widgetMode = widget }
                    }
                }
                .partSpot("in use")
            }

            PartCard("Background") {
                PartSlider("Darkness", value: bind(\.backgroundOpacity, \.widgetOpacity), in: 0...1, text: percent).partSpot("darkness")
                PartSlider("Blur", value: bind(\.backgroundBlur, \.widgetBlur), in: 0...1, text: percent).partSpot("blur")
            }

            PartCard("Text") {
                Toggle(isOn: bind(\.autoTextSize, \.widgetAutoTextSize)) { Text("Automatic Size"); Text("Fits the text to the window.") }.partSpot("automatic size")
                PartSlider("Size", value: bind(\.textSize, \.widgetTextSize), in: 12...80) { "\(Int($0.rounded())) pt" }
                    .disabled(isAutomatic).opacity(isAutomatic ? 0.5 : 1).partSpot("size")
            }

            PartCard("Show") {
                Toggle("Artwork", isOn: bind(\.windowShowArtwork, \.widgetShowArtwork)).partSpot("artwork")
                Toggle(isOn: bind(\.windowShowPlayer, \.widgetShowPlayer)) {
                    Text("Player")
                    Text(widget ? "While the pointer is over the widget." : "Beside wide windows, on hover in narrow ones.")
                }
                .partSpot("player")
                Toggle("Progress Line", isOn: bind(\.windowShowProgress, \.widgetShowProgress)).partSpot("progress")
            }

            PartCard("Behaviour") {
                Toggle("Keep on Top", isOn: bind(\.windowOnTop, \.widgetOnTop)).partSpot("on top")
                Toggle(isOn: bind(\.windowClickThrough, \.widgetClickThrough)) {
                    Text("Click-Through")
                    Text("Clicks pass through the lyrics. Buttons and player stay usable.")
                }
                .partSpot("click-through")
                Toggle("Window Buttons Only on Hover", isOn: bind(\.windowLightsOnHover, \.widgetLightsOnHover)).partSpot("window buttons")
                Toggle("Top Buttons Only on Hover", isOn: bind(\.windowButtonsOnHover, \.widgetButtonsOnHover)).partSpot("top buttons")
                Toggle("Timing Control on Hover", isOn: bind(\.windowTimingOnHover, \.widgetTimingOnHover)).partSpot("timing control")
            }
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutsPage: View {
    var body: some View {
        PartPage("Shortcuts") {
            PartCard("Global Shortcuts",
                     note: "Click a shortcut and press the keys, then Return to save or Esc to cancel. Hover to remove one. A time like “5 s” switches back by itself; pressing the shortcut again switches back right away.") {
                ForEach(HotKeyAction.allCases) { action in
                    LabeledContent(action.title) {
                        HStack(spacing: 10) {
                            if action.supportsDuration { ShortcutDurationMenu(action: action) }
                            ShortcutRecorder(action: action)
                        }
                    }
                    .partSpot("shortcut " + action.rawValue)
                }
            }
            PartCard("In the Lyrics Window") {
                LabeledContent("Previous / Next Line") { KeyCaps(keys: ["↑", "↓"]) }.partSpot("arrows")
                LabeledContent("Save Lyrics File") { KeyCaps(keys: ["⌘", "S"]) }.partSpot("save")
                LabeledContent("Settings") { KeyCaps(keys: ["⌘", ","]) }.partSpot("settings")
            }
        }
    }
}

private struct KeyCaps: View {
    let keys: [String]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(verbatim: key)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .frame(minWidth: 22, minHeight: 22)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// "Stays" or "5 s": a shortcut can switch something on only for a while (then it switches back).
private struct ShortcutDurationMenu: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared

    private var options: [Double] { action == .timing ? [2, 3, 5, 10] : [0, 3, 5, 10, 30, 60] }

    private func label(_ seconds: Double) -> String {
        if seconds == 0 { return String(localized: "Stays") }
        return seconds < 60 ? "\(Int(seconds)) s" : "\(Int(seconds / 60)) min"
    }

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { seconds in
                Button { center.setDuration(seconds, for: action) } label: {
                    if seconds == action.duration { Label(label(seconds), systemImage: "checkmark") } else { Text(verbatim: label(seconds)) }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(verbatim: label(action.duration))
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

private struct CoversPage: View {
    @ObservedObject private var settings = Settings.shared
    @State private var cacheSize: Int64 = ArtworkCache.sizeOnDisk()

    var body: some View {
        PartPage("Covers") {
            PartCard(note: "High-quality covers come from the iTunes catalog.") {
                Toggle(isOn: $settings.fetchCovers) { Text("Find Missing Covers Online"); Text("When a player doesn’t provide artwork.") }.partSpot("missing")
                Toggle(isOn: $settings.upgradeCovers) { Text("Replace Low-Quality Covers"); Text("Swaps small or blurry artwork for a sharp version.") }.partSpot("quality")
            }
            PartCard("Cache") {
                LabeledContent {
                    Button("Clear Cache") {
                        ArtworkCache.clear()
                        cacheSize = ArtworkCache.sizeOnDisk()
                    }
                    .disabled(cacheSize == 0)
                } label: {
                    Text("\(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file)) of 1 GB")
                    Text("The oldest covers are removed first.")
                }
                .partSpot("cache")
            }
        }
        .onAppear { cacheSize = ArtworkCache.sizeOnDisk() }
    }
}

// MARK: - Permissions

private struct PermissionsPage: View {
    @ObservedObject private var permissions = Permissions.shared

    var body: some View {
        PartPage("Permissions") {
            PartCard("Listen & Sync", note: "Only needed to line lyrics up automatically. Audio is processed on this Mac and never stored.") {
                ForEach(Permissions.Kind.allCases) { kind in
                    let state = permissions.states[kind] ?? .notAsked
                    LabeledContent {
                        switch state {
                        case .granted:
                            Text("Allowed")
                        case .notAsked:
                            Button("Allow") { permissions.request(kind) }
                        case .denied:
                            ButtonPair {
                                Button("Ask Again") { permissions.resetAndRequest(kind) }
                                Button("Open Settings") { permissions.openSettings(kind) }
                            }
                        }
                    } label: {
                        Text(verbatim: kind.title)
                        Text(verbatim: state == .denied ? String(localized: "Off. Ask again, or turn it on in System Settings.") : kind.detail)
                    }
                    .partSpot("permission " + kind.rawValue)
                }
            }
            PartCard {
                LabeledContent {
                    ButtonPair {
                        Button("Recheck") { permissions.refresh() }
                        Button("Restart Elyxar") { Permissions.relaunch() }
                    }
                } label: {
                    Text("Just Changed Something?")
                    if permissions.restartSuggested { Text("Permission granted. Restart Elyxar so macOS applies it.") }
                }
                .partSpot("recheck")
            }
        }
        .onAppear { permissions.refresh() }
    }
}

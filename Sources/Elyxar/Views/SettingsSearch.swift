import SwiftUI

// MARK: - What can be found

/// One thing the search in Settings can lead to: a page, or a single setting on it.
struct SettingsEntry: Identifiable, Equatable {
    let title: String
    let pane: SettingsPane
    /// The name its row has on the page, which is its title unless the row says otherwise. Nil for a whole page.
    let spot: String?
    /// Only for settings that belong to the widget (true) or the window (false).
    var widget: Bool?
    /// Other words for it, each a phrase of its own.
    let also: [String]
    var id: String { pane.rawValue + "/" + (spot ?? "") }
    var place: String { spot == nil ? "" : pane.title }

    /// Everything there is, in the order of the pages. A new setting gets a line here too.
    @MainActor static var all: [SettingsEntry] {
        var all: [SettingsEntry] = []
        func words(_ text: String) -> [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
        func page(_ pane: SettingsPane, _ also: String) {
            all.append(SettingsEntry(title: pane.title, pane: pane, spot: nil, also: words(also)))
        }
        func add(_ pane: SettingsPane, _ title: String, spot: String? = nil, widget: Bool? = nil, _ also: String) {
            all.append(SettingsEntry(title: title, pane: pane, spot: spot ?? title, widget: widget, also: words(also)))
        }

        page(.general, "app settings, preferences, options")
        add(.general, "Open at Login", "start at login, autostart, launch at startup, start automatically, login items, boot")
        add(.general, "Show Welcome Again", "welcome screen, onboarding, introduction, first start, setup, tutorial")

        page(.lyrics, "words, text, songs")
        add(.lyrics, "Sync", "by line, by word, not synced, unsynced, plain, word by word, timing")
        add(.lyrics, "Display", "scroll, karaoke, sing along, mode")
        add(.lyrics, "Alignment", "left, centered, center, middle, duet, position")
        add(.lyrics, "Listen & Sync New Songs", "microphone, listen, automatic timing, out of sync, too early, too late, delay, offset, align")

        page(.appearance, "look, design, theme, style, dark mode, light mode, colors, colours")
        add(.appearance, "Window", spot: "Look", widget: false, "lyrics window, big, normal mode")
        add(.appearance, "Widget", spot: "Look", widget: true, "small, mini, floating, corner, compact, picture in picture")
        add(.appearance, "Switch Between Window and Widget", spot: "In Use", "widget mode, change mode, in use")
        add(.appearance, "Darkness", "opacity, transparency, transparent, see through, translucent, background, dark, brightness")
        add(.appearance, "Blur", "background, glass, frosted, transparency")
        add(.appearance, "Automatic Size", "auto text size, fit text, font size")
        add(.appearance, "Text Size", spot: "Size", "font size, bigger, smaller, larger, zoom, letters")
        add(.appearance, "Artwork", "cover, album art, picture, image, hide cover")
        add(.appearance, "Player", "playback controls, play, pause, skip, buttons")
        add(.appearance, "Progress Line", "bar, progress bar, position, time")
        add(.appearance, "Keep on Top", "always on top, pin, float, in front, above other windows")
        add(.appearance, "Click-Through", "ignore mouse, ignore clicks, pass through")
        add(.appearance, "Window Buttons Only on Hover", "traffic lights, close, minimize, hide buttons, red yellow green")
        add(.appearance, "Top Buttons Only on Hover", "options button, hide buttons, toolbar")
        add(.appearance, "Timing Control on Hover", "offset, earlier, later, delay, plus minus")

        page(.shortcuts, "keyboard, hotkeys, hot keys, key combination, keys")
        for action in HotKeyAction.allCases {
            add(.shortcuts, action.title, "hotkey, change shortcut, global shortcut" + (action.supportsDuration ? ", switch back, seconds" : ""))
        }
        add(.shortcuts, "Previous / Next Line", "arrow keys, up, down, jump, step")
        add(.shortcuts, "Save Lyrics File", "export, download, lrc")
        add(.shortcuts, "Settings", "open settings, comma")

        page(.covers, "artwork, album art, images, pictures")
        add(.covers, "Find Missing Covers Online", "download artwork, no cover, album art, itunes, internet")
        add(.covers, "Replace Low-Quality Covers", "blurry, sharp, hd, high quality, resolution, itunes, pixelated")
        add(.covers, "Clear Cache", spot: "Cache", "storage, disk space, delete covers, free up, memory")

        page(.permissions, "privacy, access, allow, security")
        for kind in Permissions.Kind.allCases {
            add(.permissions, kind.title, kind == .speech ? "voice, words, allow, access, listen & sync" : "sound, microphone, allow, access, listen & sync")
        }
        add(.permissions, "Recheck", spot: "Just Changed Something?", "refresh, restart, relaunch, not working, granted")

        page(.about, "app info, build")
        if Updater.shared.isAvailable {
            add(.about, "Updates", "check now, new version, upgrade, last checked, sparkle")
            add(.about, "Check Automatically", "automatic updates, auto update")
            add(.about, "Download and Install Automatically", "automatic updates, auto update")
        }
        add(.about, "Privacy", "data, tracking, analytics, network, what is sent")
        add(.about, "Acknowledgements", "licenses, licences, open source, credits, lrclib, netease, sparkle, mit")
        add(.about, "Help and Feedback", "support, bug, report a problem, contact, issue")
        add(.about, "Source Code", "github, repository, open source")
        add(.about, "Quit Elyxar", "exit, close app, stop, end")
        add(.about, "What’s New", "release notes, changelog, new features, versions, history")
        add(.about, "All Release Notes", "changelog, older versions, history")
        return all
    }
}

struct SettingsHit: Identifiable, Equatable {
    let entry: SettingsEntry
    let score: Double
    var id: String { entry.id + entry.title }

    static func find(_ text: String, in entries: [SettingsEntry]) -> [SettingsHit] {
        let asked = SearchWords(text)
        // "how do I turn off the …" is about the rest of it.
        let rest = asked.all.filter { !fillers.contains($0) }
        let words = Array((rest.isEmpty ? asked.all : rest).prefix(8))
        guard !words.isEmpty else { return [] }
        func hits(typos: Bool) -> [SettingsHit] { entries.compactMap { hit($0, words, whole: asked.joined, typos: typos) } }
        // Only when nothing is spelled like that: what comes close.
        let exact = hits(typos: false)
        let found = exact.isEmpty ? hits(typos: true) : exact
        // Equal ones stay in the order of the pages.
        let ranked = found.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
        // What only just fits says little next to one that clearly does.
        guard let best = ranked.first?.score else { return [] }
        return Array(ranked.filter { $0.score > best * 0.34 }.prefix(24))
    }

    private static let fillers: Set<String> = ["a", "an", "the", "my", "i", "do", "to", "of", "for", "in", "on", "is", "how", "can", "turn", "set",
                                               "setting", "settings", "change", "enable", "disable", "off"]

    private static func hit(_ entry: SettingsEntry, _ words: [String], whole: String, typos: Bool) -> SettingsHit? {
        let title = SearchWords(entry.title), also = entry.also.map(SearchWords.init), around = SearchWords(entry.place)
        var score = 0.0, direct = false
        for word in words {
            let own = max(title.match(word, typos: typos) * 10, (also.map { $0.match(word, typos: typos) }.max() ?? 0) * 7.5)
            let best = max(own, around.match(word, typos: typos) * 4)
            guard best > 0 else { return nil }
            score += best
            if own > 0 { direct = true }
        }
        // A setting isn't found by the name of its page alone: the page is.
        guard direct else { return nil }
        score /= Double(words.count)
        if title.joined.hasPrefix(whole) { score += title.joined == whole ? 8 : 4 }
        if also.contains(where: { $0.joined == whole }) { score += 5 }
        if entry.spot == nil { score += 1.5 }
        return SettingsHit(entry: entry, score: score)
    }
}

/// A text as its words, small and without accents.
private struct SearchWords {
    let all: [String]
    var joined: String { all.joined(separator: " ") }
    init(_ text: String) {
        all = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// How well a word being typed fits: 1 is the word itself.
    func match(_ word: String, typos: Bool) -> Double {
        var best = 0.0
        for (i, one) in all.enumerated() {
            if one == word { return 1 }
            if one.hasPrefix(word) { best = max(best, 0.7 + 0.25 * Double(word.count) / Double(one.count)) }
            // "clickthrough" for Click-Through.
            else if i + 1 < all.count, word.count > 3, (one + all[i + 1]).hasPrefix(word) { best = max(best, 0.85) }
            else if word.count >= 4, one.contains(word) { best = max(best, 0.5) }
            // "covers" finds "cover".
            else if one.count >= 4, word.hasPrefix(one), word.count - one.count <= 3 { best = max(best, 0.7) }
            else if typos, word.count >= 4 {
                let typed = Array(word.prefix(24)), part = Array(one.prefix(typed.count + 1)), most = word.count >= 8 ? 2 : 1
                let off = min(Self.distance(typed, part), Self.distance(typed, Array(part.prefix(typed.count))))
                if off <= most { best = max(best, 0.6 - 0.12 * Double(off)) }
            }
        }
        return best
    }

    /// Letters to change, add, leave out or swap.
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        var rows = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { rows[i][0] = i }
        for j in 0...b.count { rows[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                rows[i][j] = min(rows[i - 1][j] + 1, rows[i][j - 1] + 1, rows[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { rows[i][j] = min(rows[i][j], rows[i - 2][j - 2] + 1) }
            }
        }
        return rows[a.count][b.count]
    }
}

// MARK: - Searching

/// What's typed into the search field and what it found.
@MainActor
final class SettingsSearch: ObservableObject {
    static let shared = SettingsSearch()
    let target = SettingsTarget()
    @Published var text = "" {
        didSet { if text != oldValue { hits = SettingsHit.find(text, in: SettingsEntry.all); chosen = hits.first?.id } }
    }
    @Published private(set) var hits: [SettingsHit] = []
    /// The one the arrow keys are at, or that was last opened.
    @Published private(set) var chosen: String?
    /// Raised to put the cursor into the field.
    @Published private(set) var focusRequest = 0
    var isOn: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    func focus() { focusRequest += 1 }

    func move(_ step: Int) {
        guard !hits.isEmpty else { return }
        let at = hits.firstIndex { $0.id == chosen } ?? (step > 0 ? -1 : hits.count)
        chosen = hits[min(max(at + step, 0), hits.count - 1)].id
    }

    func openChosen() { if let hit = hits.first(where: { $0.id == chosen }) ?? hits.first { open(hit) } }

    func open(_ hit: SettingsHit) {
        chosen = hit.id
        target.aim(at: hit.entry)
    }
}

/// Where a search result leads. Apart from the search, so the page stays still while you type.
@MainActor
final class SettingsTarget: ObservableObject {
    struct Aim: Equatable { let entry: SettingsEntry, turn: Int }
    @Published private(set) var aim: Aim?
    /// The row that's shining right now.
    @Published fileprivate(set) var lit: String?
    private var done = 0

    func aim(at entry: SettingsEntry) {
        aim = Aim(entry: entry, turn: (aim?.turn ?? 0) + 1)
        if let widget = entry.widget { UserDefaults.standard.set(widget, forKey: "settingsEditsWidget") }
        SettingsNavigation.shared.open(entry.pane)
    }

    /// The page is there: go to the row and let it shine once.
    fileprivate func land(on proxy: ScrollViewProxy, pane: SettingsPane, calm: Bool) async {
        guard let aim, aim.turn != done, aim.entry.pane == pane else { return }
        done = aim.turn
        lit = nil
        guard let spot = aim.entry.spot else { return }
        do {
            // A new page needs a moment before it can be scrolled.
            try await Task.sleep(for: .milliseconds(120))
            withAnimation(calm ? nil : .smooth(duration: 0.35)) { proxy.scrollTo(spot, anchor: .center) }
            try await Task.sleep(for: .milliseconds(calm ? 50 : 300))
            withAnimation(.easeOut(duration: 0.25)) { lit = spot }
            try await Task.sleep(for: .milliseconds(1300))
        } catch { return }
        withAnimation(.easeInOut(duration: 0.8)) { lit = nil }
    }
}

/// Goes around the pages and brings a search result into view.
struct SettingsLanding: ViewModifier {
    @ObservedObject var target: SettingsTarget
    let pane: SettingsPane
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Trigger: Equatable { let aim: SettingsTarget.Aim?, pane: SettingsPane }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.environment(\.litSetting, target.lit)
                .task(id: Trigger(aim: target.aim, pane: pane)) { await target.land(on: proxy, pane: pane, calm: calm) }
        }
    }
}

private struct LitSettingKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    fileprivate(set) var litSetting: String? {
        get { self[LitSettingKey.self] }
        set { self[LitSettingKey.self] = newValue }
    }
}

extension View {
    /// A row the search can lead to, by the name it has in `SettingsEntry.all`.
    /// `inset`: how far the light stays inside the row's edges. Negative goes past them.
    func spot(_ name: String, inset: CGFloat = 5) -> some View { modifier(SettingsSpot(name: name, inset: inset)).id(name) }
}

private struct SettingsSpot: ViewModifier {
    let name: String
    let inset: CGFloat
    @Environment(\.litSetting) private var lit

    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.primary.opacity(0.14))
                .padding(inset).opacity(lit == name ? 1 : 0).allowsHitTesting(false)
        }
    }
}

// MARK: - In the sidebar

/// Above the list of pages. The arrow keys go through what was found, Return opens it, Esc empties the field.
struct SettingsSearchField: View {
    @ObservedObject var search: SettingsSearch
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            TextField("Search", text: $search.text)
                .textFieldStyle(.plain).font(.system(size: 13)).focused($focused).autocorrectionDisabled()
                .onKeyPress(.downArrow) { search.move(1); return .handled }
                .onKeyPress(.upArrow) { search.move(-1); return .handled }
                .onSubmit { search.openChosen(); focused = true }
                .onExitCommand { if search.text.isEmpty { focused = false } else { search.text = "" } }
                .accessibilityLabel("Search settings")
            if !search.text.isEmpty {
                Button { search.text = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(.primary.opacity(focused ? 0.1 : 0.07), in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: search.focusRequest) { DispatchQueue.main.async { focused = true } }
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}

/// In place of the pages while something is typed.
struct SettingsHits: View {
    @ObservedObject var search: SettingsSearch

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(search.hits) { hit in
                let chosen = search.chosen == hit.id
                Button { search.open(hit) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Image(systemName: hit.entry.pane.symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(hit.entry.title).lineLimit(2)
                            if !hit.entry.place.isEmpty {
                                Text(hit.entry.place).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(.primary.opacity(chosen ? 0.1 : 0), in: .rect(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .id(hit.id)
            }
            if search.hits.isEmpty {
                Text("Nothing found.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

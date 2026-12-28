import Foundation

/// Every version with what it brought, newest first. Read from `release-notes/`, which is bundled with the app
/// and also feeds the GitHub releases and the update window, so the texts exist only once.
struct Release: Identifiable {
    struct Group: Identifiable {
        let title: String
        var notes: [String]
        var id: String { title }
        var symbol: String {
            switch title {
            case "New": "sparkles"
            case "Better": "wand.and.rays"
            case "Fixed": "checkmark.circle"
            default: "circle"
            }
        }
    }

    let version: String
    let date: String
    let headline: String
    let groups: [Group]
    var id: String { version }

    static var latest: Release? { all.first }
    static let all: [Release] = load()

    private struct Entry: Decodable { let version, date, headline: String }

    private static func load() -> [Release] {
        guard let folder = Bundle.main.url(forResource: "ReleaseNotes", withExtension: nil),
              let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.map { entry in
            let text = (try? String(contentsOf: folder.appendingPathComponent(entry.version + ".md"), encoding: .utf8)) ?? ""
            return Release(version: entry.version, date: readable(entry.date), headline: entry.headline, groups: parse(text))
        }
    }

    /// "### New" starts a group, "- " a note.
    static func parse(_ markdown: String) -> [Group] {
        var groups: [Group] = []
        for line in markdown.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") {
                groups.append(Group(title: line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces), notes: []))
            } else if line.hasPrefix("- ") {
                if groups.isEmpty { groups.append(Group(title: "New", notes: [])) }
                groups[groups.count - 1].notes.append(String(line.dropFirst(2)))
            }
        }
        return groups.filter { !$0.notes.isEmpty }
    }

    private static func readable(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return day }
        return date.formatted(.dateTime.day().month(.wide).year())
    }
}

enum AppInfo {
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    /// "1.1.0 (24)"
    static var fullVersion: String { build.isEmpty || build == version ? version : "\(version) (\(build))" }

    static let source = URL(string: "https://github.com/the-shoemaker/Elyxar")!
    static let support = URL(string: "https://github.com/the-shoemaker/Elyxar/issues")!

    static func licence(_ name: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: "txt", subdirectory: "Licences").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

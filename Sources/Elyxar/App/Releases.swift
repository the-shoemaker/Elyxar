import Foundation

/// Every version with what it brought, newest first. Read from `release-notes/`, which is bundled with the app
/// and also feeds the GitHub releases and the update window, so the texts exist only once in each language.
enum Releases {
    static let all: [PartApp.Release] = load()

    private struct Entry: Decodable {
        let version: String
        /// "2026-12-28 17:59", Swiss time. Missing until the version is out.
        let date: String?
        /// By language: "en", "de".
        let headline: [String: String]
    }

    private static func load() -> [PartApp.Release] {
        guard let folder = Bundle.main.url(forResource: "ReleaseNotes", withExtension: nil),
              let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        let language = AppScreenWords.language
        return entries.map { entry in
            func text(_ path: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(path + ".md"), encoding: .utf8) }
            let notes = parse((language == "en" ? nil : text(language + "/" + entry.version)) ?? text(entry.version) ?? "")
            return PartApp.Release(entry.version, day: entry.date, headline: entry.headline[language] ?? entry.headline["en"] ?? "",
                                   new: notes["New"] ?? [], better: notes["Better"] ?? [], fixed: notes["Fixed"] ?? [])
        }
    }

    /// "### New" starts a group, "- " a note. The groups are called New, Better and Fixed in every language.
    private static func parse(_ markdown: String) -> [String: [String]] {
        var groups: [String: [String]] = [:], group = "New"
        for line in markdown.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("#") { group = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) }
            else if line.hasPrefix("- ") { groups[group, default: []].append(String(line.dropFirst(2))) }
        }
        return groups
    }
}

import AppKit
import SwiftUI

/// The icon, the version, and what every version brought.
struct AboutPane: View {
    private enum Page: Hashable { case privacy, credits, releases }
    @ObservedObject private var updater = Updater.shared
    @State private var path: [Page] = []

    var body: some View {
        NavigationStack(path: $path) {
            SoftTopScroll {
                VStack(spacing: 28) {
                    header
                    VStack(spacing: 14) {
                        if updater.isAvailable { updates }
                        links
                    }
                    if !Release.all.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("What’s New").font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
                            ForEach(Release.all.prefix(2)) { ReleaseCard(release: $0) }
                            if Release.all.count > 2 {
                                NavigationLink(value: Page.releases) { row("All Release Notes", "clock.arrow.circlepath", "chevron.right") }
                                    .buttonStyle(.plain).modifier(AboutCard())
                            }
                        }
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 30)
                .frame(maxWidth: .infinity)
                .background(alignment: .top) { glow }
            }
            .navigationTitle("")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .privacy: PrivacyPage()
                case .credits: CreditsPage()
                case .releases: AboutSubpage("All Release Notes") { ForEach(Release.all) { ReleaseCard(release: $0) } }
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 140, height: 140)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text("Elyxar").font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("Version \(AppInfo.version)").font(.system(size: 15, weight: .medium)).monospacedDigit().textSelection(.enabled).help("Build \(AppInfo.build)")
            if let latest = Release.latest, latest.version == AppInfo.version {
                Text("Released \(latest.date)").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var updates: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 15)).frame(width: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(updater.available.map { "Version \($0) Is Available" } ?? "Updates").font(.system(size: 13.5))
                    Text(updater.lastCheck.map { "Last checked \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Not checked yet")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if updater.available == nil {
                    Button("Check Now") { updater.checkForUpdates() }
                } else {
                    Button("Update…") { updater.checkForUpdates() }.buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            Divider().padding(.leading, 50)
            toggle("Check Automatically", $updater.automaticallyChecks)
            Divider().padding(.leading, 50)
            toggle("Download and Install Automatically", $updater.automaticallyInstalls).disabled(!updater.automaticallyChecks)
        }
        .modifier(AboutCard())
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).font(.system(size: 13.5)).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.small)
            .padding(.leading, 50).padding(.trailing, 14).frame(minHeight: 44)
    }

    private var links: some View {
        VStack(spacing: 0) {
            NavigationLink(value: Page.privacy) { row("Privacy", "hand.raised", "chevron.right") }
            Divider().padding(.leading, 50)
            NavigationLink(value: Page.credits) { row("Acknowledgements", "heart.text.square", "chevron.right") }
            Divider().padding(.leading, 50)
            Link(destination: AppInfo.support) { row("Help and Feedback", "questionmark.bubble", "arrow.up.right") }
            Divider().padding(.leading, 50)
            Link(destination: AppInfo.source) { row("Source Code", "chevron.left.forwardslash.chevron.right", "arrow.up.right") }
            Divider().padding(.leading, 50)
            Button { NSApp.terminate(nil) } label: { row("Quit Elyxar", "power", nil) }
        }
        .buttonStyle(.plain)
        .modifier(AboutCard())
    }

    private func row(_ title: String, _ symbol: String, _ end: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 24)
            Text(title).font(.system(size: 13.5))
            Spacer(minLength: 12)
            if let end { Image(systemName: end).font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14).frame(minHeight: 44).contentShape(Rectangle())
    }

    /// Dusk colours as light behind the icon.
    private var glow: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.33, green: 0.27, blue: 0.62).opacity(0.6), .clear], center: .init(x: 0.38, y: 0.3), startRadius: 0, endRadius: 300)
            RadialGradient(colors: [Color(red: 0.86, green: 0.42, blue: 0.46).opacity(0.34), .clear], center: .init(x: 0.66, y: 0.42), startRadius: 0, endRadius: 250)
        }
        .frame(height: 460)
        .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
        .padding(.top, -120)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// At the top, the page's light runs up to the window's edge. Once it's scrolled, a soft background fades in
/// under the title bar, so nothing runs through the title and buttons.
private struct SoftTopScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var scrolled = false

    var body: some View {
        GeometryReader { room in
            let bar = room.safeAreaInsets.top
            ScrollView {
                content.onGeometryChange(for: Bool.self) { $0.frame(in: .global).minY < bar - 6 } action: { scrolled = $0 }
            }
            .scrollBounceBehavior(.always)
            .overlay(alignment: .top) {
                LinearGradient(stops: (0...8).map { i in
                    let x = Double(i) / 8
                    return .init(color: Color(nsColor: .windowBackgroundColor).opacity(1 - x * x * (3 - 2 * x)), location: 0.55 + 0.45 * x)
                }, startPoint: .top, endPoint: .bottom)
                .frame(height: bar + 26)
                .offset(y: -bar)
                .opacity(scrolled ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: scrolled)
                .allowsHitTesting(false)
            }
        }
    }
}

private struct AboutCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.primary.opacity(0.055), in: .rect(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.06)) }
    }
}

private struct ReleaseCard: View {
    let release: Release

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(release.headline).font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 12)
                    Text(release.version).font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 3).background(.primary.opacity(0.1), in: .capsule)
                }
                Text(release.date).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(release.groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Label(group.title, systemImage: group.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(group.notes, id: \.self) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Circle().fill(.tertiary).frame(width: 4, height: 4).offset(y: -4)
                            Text(note).font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(AboutCard())
    }
}

/// What the app sends where, in words anybody understands.
private struct PrivacyPage: View {
    private let parts: [(String, String)] = [
        ("On your Mac", "Elyxar has no server of its own, no account, no ads and no tracking. Your settings, timings, imported files, found lyrics and covers stay on this Mac."),
        ("Lyrics", "To find lyrics, the title, artist, album and length of the song that’s playing are sent to LRCLIB, and the title and artist to NetEase Cloud Music."),
        ("Covers", "When a player has no cover or only a blurry one, Elyxar looks for a better one in Apple’s iTunes catalog, by title and artist. You can turn that off under Covers."),
        ("Listen & Sync", "Elyxar listens to the song for a few seconds and compares the words with the lyrics. macOS recognizes the words on this Mac. Only for languages it can’t do here does it use Apple’s servers. The sound is never stored."),
        ("Shazam", "Only when you ask for it: a fingerprint of the sound, not the sound itself, goes to Apple’s Shazam to recognize the song."),
        ("Updates", "Elyxar asks GitHub whether there’s a new version. You can turn that off on the About page."),
    ]

    var body: some View {
        AboutSubpage("Privacy") {
            ForEach(parts, id: \.0) { part in
                VStack(alignment: .leading, spacing: 4) {
                    Text(part.0).font(.system(size: 13.5, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(part.1).font(.system(size: 13)).lineSpacing(2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Whose work is in here, and under which terms.
private struct CreditsPage: View {
    private struct Work: Identifiable { let name, about, terms: String; let link: URL; var licence: String?; var id: String { name } }
    private let works = [
        Work(name: "LRCLIB", about: "Most lyrics come from here: a free, open database anyone can add to.", terms: "Lyrics belong to their authors", link: URL(string: "https://lrclib.net")!),
        Work(name: "NetEase Cloud Music", about: "Asked when LRCLIB has nothing, or nothing as well timed.", terms: "Lyrics belong to their authors", link: URL(string: "https://music.163.com")!),
        Work(name: "Sparkle", about: "Finds and installs updates.", terms: "MIT License, with parts under BSD style licences", link: URL(string: "https://sparkle-project.org")!, licence: AppInfo.licence("Sparkle")),
        Work(name: "Elyxar", about: "The source code of this app is open.", terms: "MIT License", link: AppInfo.source, licence: AppInfo.licence("Elyxar")),
    ]
    @State private var open: String?

    var body: some View {
        AboutSubpage("Acknowledgements") {
            ForEach(works) { work in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(work.name).font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 12)
                        Link(work.link.host ?? "", destination: work.link).font(.system(size: 12))
                    }
                    Text(work.about).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    Text(work.terms).font(.system(size: 12)).foregroundStyle(.secondary)
                    if let licence = work.licence {
                        Button(open == work.id ? "Hide Licence" : "Show Licence") {
                            withAnimation(.easeOut(duration: 0.2)) { open = open == work.id ? nil : work.id }
                        }
                        .controlSize(.small).padding(.top, 4)
                        if open == work.id {
                            Text(licence).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6).transition(.opacity)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(AboutCard())
            }
        }
    }
}

private struct AboutSubpage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }

    var body: some View {
        SoftTopScroll {
            VStack(alignment: .leading, spacing: 18) { content }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 30)
                .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(title)
    }
}

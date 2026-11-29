import SwiftUI

/// Quick options (top-right sliders button): everything you change while listening.
struct QuickOptionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @ObservedObject private var shazam = ShazamListener.shared
    @AppStorage("keepScreenOn") private var keepScreenOn = false
    let importFile: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Lyrics", trailing: sourceText) {
                    Segmented(selection: $settings.syncMode, options: SyncMode.allCases.map { ($0, $0.title) })
                    Segmented(selection: $settings.displayMode, options: DisplayMode.allCases.map { ($0, $0.title) })
                        .opacity(settings.syncOff ? 0.4 : 1)
                        .allowsHitTesting(!settings.syncOff)
                    Segmented(selection: $settings.alignment, options: LyricsAlignment.allCases.map { ($0, $0.title) })
                }

                section("Text Size", trailing: settings.autoTextSize ? "Auto" : nil) {
                    HStack(spacing: 12) {
                        Image(systemName: "textformat.size.smaller").foregroundStyle(.white.opacity(0.5))
                        ElyxarSlider(value: Binding(get: { settings.textSize }, set: { settings.textSize = $0; settings.autoTextSize = false }), range: 16...64)
                            .opacity(settings.autoTextSize ? 0.5 : 1)
                        Image(systemName: "textformat.size.larger").foregroundStyle(.white.opacity(0.5))
                    }
                    if !settings.autoTextSize {
                        Button("Back to Auto") { settings.autoTextSize = true }
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                    }
                }

                section("Timing") {
                    HStack(spacing: 14) {
                        RoundIcon(symbol: "minus") { model.setOffset(model.offset + 0.1) }
                        Text(String(format: "%+.1fs", (-model.offset * 10).rounded() / 10 + 0))
                            .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                            .frame(minWidth: 64)
                            .contentTransition(.numericText(value: -model.offset))
                        RoundIcon(symbol: "plus") { model.setOffset(model.offset - 0.1) }
                        Spacer()
                        if abs(model.offset) > 0.001 {
                            Button("Reset") { model.resetOffset() }
                                .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: model.offset)
                    Text("+ moves the lyrics ahead. Remembered for this song.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                }

                section("Shazam") {
                    HStack {
                        PillButton(title: shazam.isListening ? "Listening…" : "Listen Now", symbol: "shazam.logo.fill") { shazam.identify() }
                        Spacer()
                    }
                    Toggle("Keep Listening", isOn: $shazam.keepListening).tint(.white.opacity(0.8))
                    Text(shazam.status ?? "For music from other apps: Elyxar finds the song and the exact spot, and re-checks every 30 seconds while this is on.")
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Lyrics File") {
                    HStack(spacing: 10) {
                        PillButton(title: "Import…", symbol: "doc.badge.plus", action: importFile)
                        if model.hasLocalFile {
                            PillButton(title: "Use Online", symbol: "globe") { model.removeLocalFile() }
                        } else {
                            PillButton(title: "Search Again", symbol: "arrow.clockwise") { model.retryLookup() }
                        }
                    }
                    .disabled(model.playback == nil)
                }

                section("Screen") {
                    Toggle("Keep Screen On", isOn: $keepScreenOn).tint(.white.opacity(0.8))
                    Toggle("Player", isOn: $settings.windowShowPlayer).tint(.white.opacity(0.8))
                }
            }
            .padding(20)
            .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var sourceText: String? {
        guard let lyrics = model.lyrics else { return nil }
        return lyrics.sourceName + (lyrics.hasWordTiming ? " · word sync" : lyrics.isSynced ? " · line sync" : " · not synced")
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                Spacer()
                if let trailing { Text(trailing).font(.system(size: 12)).foregroundStyle(.white.opacity(0.4)) }
            }
            content()
        }
    }
}

private struct RoundIcon: View {
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(white: 0.18)))
        }
        .buttonStyle(.plain)
    }
}

/// Settings (gear): sources, covers, about.
struct SettingsSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @Environment(\.dismiss) private var dismiss
    @State private var musicStatus = AppleMusicSource.authorization
    @State private var cacheSize: Int64 = ArtworkCache.sizeOnDisk()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Label("Apple Music", systemImage: "music.note")
                        Spacer()
                        switch musicStatus {
                        case .authorized: Text("Connected").foregroundStyle(.secondary)
                        case .notDetermined:
                            Button("Connect") {
                                model.music.requestAccess { _ in musicStatus = AppleMusicSource.authorization; model.start() }
                            }
                        default:
                            Button("Open Settings") { openSystemSettings() }
                        }
                    }
                    HStack {
                        Label("Microphone (Shazam)", systemImage: "mic")
                        Spacer()
                        Button("Open Settings") { openSystemSettings() }
                    }
                } header: {
                    Text("Sources")
                } footer: {
                    Text("iOS only lets apps follow Apple Music. For Spotify, YouTube and everything else, Elyxar listens with Shazam to find the song and the exact spot.")
                }

                Section("Player") {
                    Toggle("Show Player", isOn: $settings.windowShowPlayer)
                    Toggle("Show Artwork", isOn: $settings.windowShowArtwork)
                }

                Section {
                    Toggle("Find Missing Covers Online", isOn: $settings.fetchCovers)
                    Toggle("Replace Low-Quality Covers", isOn: $settings.upgradeCovers)
                    HStack {
                        Text("Cache")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file)).foregroundStyle(.secondary)
                        Button("Clear") { ArtworkCache.clear(); cacheSize = ArtworkCache.sizeOnDisk() }
                    }
                } header: {
                    Text("Covers")
                } footer: {
                    Text("High-quality covers come from the iTunes catalog and are cached (up to 1 GB, oldest removed first).")
                }

                Section {
                    HStack { Text("Version"); Spacer(); Text(version).foregroundStyle(.secondary) }
                    Link("Elyxar on GitHub", destination: URL(string: "https://github.com/the-shoemaker/Elyxar")!)
                } header: {
                    Text("About")
                } footer: {
                    Text("Lyrics come from LRCLIB (lrclib.net), a free and open lyrics database, and its contributors.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .scrollContentBackground(.hidden)
        }
        .preferredColorScheme(.dark)
        .onAppear { musicStatus = AppleMusicSource.authorization }
    }

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

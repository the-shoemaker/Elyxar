import SwiftUI

/// Everything adjustable, in one clean popover.
struct OptionsPanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings

    private var wordAvailable: Bool { model.lyrics?.hasWordTiming ?? false }

    private var opacityBinding: Binding<Double> {
        Binding(get: { settings.effectiveBackgroundOpacity }, set: { settings.effectiveBackgroundOpacity = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Display
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(title: "Lyrics")
                    Spacer()
                    if let lyrics = model.lyrics {
                        Text(lyrics.sourceName + (lyrics.hasWordTiming ? " · word sync" : lyrics.isSynced ? " · line timing only" : " · not synced"))
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                            .fixedSize()
                            .transition(.opacity)
                    }
                }
                Segmented(selection: $settings.syncMode, options: SyncMode.allCases.map { ($0, $0.title) })
                // Scroll / karaoke only matter while syncing.
                Segmented(selection: $settings.displayMode, options: DisplayMode.allCases.map { ($0, $0.title) })
                    .opacity(settings.syncOff ? 0.4 : 1)
                    .allowsHitTesting(!settings.syncOff)
                Segmented(selection: $settings.alignment, options: LyricsAlignment.allCases.map { ($0, $0.title) })
            }

            PanelDivider()

            // Size + translucency
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(title: "Text Size")
                    Button(settings.effectiveAutoTextSize ? "Auto" : "Reset to Auto") { settings.effectiveAutoTextSize = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(settings.effectiveAutoTextSize ? .white.opacity(0.4) : .white.opacity(0.85))
                        .disabled(settings.effectiveAutoTextSize)
                }
                HStack(spacing: 10) {
                    Image(systemName: "textformat.size.smaller").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    ElyxarSlider(value: Binding(get: { settings.effectiveTextSize }, set: { settings.effectiveTextSize = $0; settings.effectiveAutoTextSize = false }), range: 12...80)
                        .opacity(settings.effectiveAutoTextSize ? 0.5 : 1)
                    Image(systemName: "textformat.size.larger").font(.system(size: 13)).foregroundStyle(.white.opacity(0.5))
                }
                SectionLabel(title: "Background")
                HStack(spacing: 10) {
                    Image(systemName: "circle.dotted").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    ElyxarSlider(value: opacityBinding, range: 0...1)
                    Image(systemName: "circle.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
                SectionLabel(title: "Background Blur")
                HStack(spacing: 10) {
                    Image(systemName: "drop").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    ElyxarSlider(value: Binding(get: { settings.effectiveBlur }, set: { settings.effectiveBlur = $0 }), range: 0...1)
                    Image(systemName: "drop.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                }
            }

            PanelDivider()

            // Timing: fixed layout, messages fade in place instead of adding rows.
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(title: "Timing")
                HStack(spacing: 6) {
                    IconButton(symbol: "minus", size: 11, help: "Move lyrics back (−0.1s)") { model.setOffset(model.offset + 0.1) }
                    Text(String(format: "%+.1fs", (-model.manualOffset * 10).rounded() / 10 + 0))
                        .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                        .frame(minWidth: 52)
                        .contentTransition(.numericText(value: -model.manualOffset))
                    IconButton(symbol: "plus", size: 11, help: "Move lyrics ahead (+0.1s)") { model.setOffset(model.offset - 0.1) }
                    Button("Reset") { model.resetOffset() }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                        .opacity(abs(model.manualOffset) > 0.001 ? 1 : 0)
                        .disabled(abs(model.manualOffset) <= 0.001)
                    Spacer(minLength: 4)
                    if abs(model.autoOffset) > 0.001 {
                        // Auto-sync baseline as a small chip (the ± value above stays relative to it).
                        HStack(spacing: 4) {
                            Text(String(format: "Auto %+.2fs", -model.autoOffset)).monospacedDigit()
                            Button { model.clearAutoOffset() } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                                .buttonStyle(.plain).help("Remove the auto-sync offset")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color(white: 0.2)))
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                HStack(spacing: 8) {
                    ListenButton()
                    ShazamCompactButton()
                    Spacer(minLength: 0)
                }
                OptionToggle(title: "Auto-sync on new songs", symbol: "ear", isOn: Binding(
                    get: { settings.autoSyncListening },
                    set: { on in
                        settings.autoSyncListening = on
                        if on { AudioSync.shared.requestPermissions() }
                    }))
                .padding(.top, 4)
                TimingStatusLine()
                    .padding(.top, -4)
            }
            .animation(.easeInOut(duration: 0.25), value: model.autoOffset)
            .animation(.easeInOut(duration: 0.2), value: model.manualOffset)

            PanelDivider()

            // Window
            VStack(alignment: .leading, spacing: 7) {
                SectionLabel(title: "Window")
                ModeSwitchButton()
                // Everything below belongs to the current mode (window and widget remember their own).
                HStack(spacing: 8) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                    Text(settings.widgetMode ? "Widget mode" : "Window mode")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.4))
                        .fixedSize()
                        .contentTransition(.opacity)
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                }
                .padding(.vertical, 4)
                OptionToggle(title: "Keep on Top", symbol: "pin", isOn: $settings.alwaysOnTop, shortcut: .togglePin)
                OptionToggle(title: "Click-Through", symbol: "cursorarrow.slash", isOn: $settings.clickThrough, shortcut: .toggleClickThrough)
                OptionToggle(title: "Window Buttons on Hover", symbol: "circle.grid.2x1", isOn: $settings.trafficLightsOnHover)
                OptionToggle(title: "Player on Hover", symbol: "playpause", isOn: $settings.showPlayer)
                OptionToggle(title: "Progress Line", symbol: "minus", isOn: $settings.showProgress)
                OptionToggle(title: "Buttons Only on Hover", symbol: "ellipsis.circle", isOn: $settings.buttonsOnHover)
                OptionToggle(title: "Timing on Hover", symbol: "plusminus", isOn: $settings.timingOnHover)
                OptionToggle(title: "Show Artwork", symbol: "photo", isOn: $settings.showArtwork)
            }
            .animation(.easeInOut(duration: 0.2), value: settings.widgetMode)

            Divider().overlay(Color.white.opacity(0.08))

            // Lyrics source
            HStack(spacing: 8) {
                Menu {
                    Button("Import Lyrics File…") { model.importLyricsFile() }
                    Button("Save Lyrics File…") { model.exportLyricsFile() }
                        .disabled(model.lyrics == nil || model.lyricsAreStale)
                    if model.hasLocalFile { Button("Remove Local File", role: .destructive) { model.removeLocalFile() } }
                    Button("Search Again") { model.retryLookup() }
                } label: {
                    Label("Lyrics File", systemImage: "doc.text").font(.system(size: 12, weight: .semibold))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
                Button {
                    AppDelegate.shared?.showSettings()
                } label: {
                    Label("Settings…", systemImage: "gearshape")
                }
                .buttonStyle(CompactPillStyle())
                .help("Shortcuts, background defaults and permissions (⌘,)")
            }
        }
        .padding(16)
        .frame(width: 300)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }
}

/// Right-click menu (works in every mode, also Text Only and Widget).
struct ElyxarMenuItems: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Button(model.isPlaying ? "Pause" : "Play") { model.togglePlayPause() }
        Button("Next Track") { model.nextTrack() }
        Button("Previous Track") { model.previousTrack() }
        Divider()
        Picker("Display", selection: $settings.displayMode) {
            ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
        }
        Picker("Sync", selection: $settings.syncMode) {
            ForEach(SyncMode.allCases) { Text($0.title).tag($0) }
        }
        if !model.following { Button("Resync") { model.resync() } }
        Divider()
        Toggle("Keep on Top", isOn: $settings.alwaysOnTop)
        Toggle("Click-Through", isOn: $settings.clickThrough)
        Toggle("Widget Mode", isOn: $settings.widgetMode)
        Toggle("Player on Hover", isOn: $settings.showPlayer)
        Toggle("Progress Line", isOn: $settings.showProgress)
        Toggle("Timing on Hover", isOn: $settings.timingOnHover)
        Divider()
        Button("Lyrics Earlier (−0.1s)") { model.setOffset(model.offset - 0.1) }
        Button("Lyrics Later (+0.1s)") { model.setOffset(model.offset + 0.1) }
        Button("Reset Timing") { model.resetOffset() }
        Button("Listen & Sync") { AudioSync.shared.start() }
        Button("Identify with Shazam") { ShazamIdentifier.shared.identify() }
        Divider()
        Button("Import Lyrics File…") { model.importLyricsFile() }
        Button("Save Lyrics File…") { model.exportLyricsFile() }
            .disabled(model.lyrics == nil || model.lyricsAreStale)
        if model.hasLocalFile { Button("Remove Local File") { model.removeLocalFile() } }
        Button("Search Again") { model.retryLookup() }
        Divider()
        Button("Settings…") { AppDelegate.shared?.showSettings() }
    }
}

/// Settings window: shortcuts and a few defaults.
struct SettingsView: View {
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionLabel(title: "Global Shortcuts")
            VStack(spacing: 14) {
                ForEach(HotKeyAction.allCases) { action in
                    HStack {
                        Image(systemName: action.symbol).frame(width: 20).foregroundStyle(.white.opacity(0.6))
                        Text(action.title).font(.system(size: 13))
                        Spacer()
                        if action.supportsDuration { ShortcutDurationMenu(action: action) }
                        ShortcutRecorder(action: action)
                    }
                }
            }
            Text("Click a shortcut and press the new keys, then Return to save or Esc to cancel. Hover to remove one. “For 5s” makes a shortcut switch back by itself; pressing it again switches back right away.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(Color.white.opacity(0.08))
            SectionLabel(title: "Appearance")
            HStack(alignment: .top, spacing: 12) {
                BackgroundCard(title: "Window", symbol: "macwindow", caption: "Remembered for the window",
                               darkness: $settings.backgroundOpacity, blur: $settings.backgroundBlur,
                               textSize: $settings.textSize, autoText: $settings.autoTextSize)
                BackgroundCard(title: "Widget", symbol: "rectangle.inset.topleft.filled", caption: "Remembered for the widget",
                               darkness: $settings.widgetOpacity, blur: $settings.widgetBlur,
                               textSize: $settings.widgetTextSize, autoText: $settings.widgetAutoTextSize)
            }
            Text("Darkness and blur only change the background. Text, artwork and controls stay solid.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(Color.white.opacity(0.08))
            SectionLabel(title: "Covers")
            CoversSettings()
            Divider().overlay(Color.white.opacity(0.08))
            SectionLabel(title: "Updates")
            UpdateSettings()
            Divider().overlay(Color.white.opacity(0.08))
            SectionLabel(title: "Permissions")
            PermissionsView()
            Button("Show Setup Again") { AppDelegate.shared?.showOnboarding() }
                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            Text("Lyrics come from LRCLIB (lrclib.net), a free and open lyrics database.")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.35))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 440)
        .foregroundStyle(.white)
        .background(Color(white: 0.08))
        .preferredColorScheme(.dark)
    }
}


/// One fixed-height line under the timing controls: progress, results and messages
/// crossfade here instead of inserting rows (no layout shift).
private struct TimingStatusLine: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shazam = ShazamIdentifier.shared

    private enum Content: Equatable { case listening(Double), shazam, message(String, Bool), idle }

    private var content: Content {
        if model.listenProgress != nil { return .listening(0) }
        if shazam.isListening { return .shazam }
        if let status = shazam.status { return .message(status, false) }
        if let status = model.autoSyncStatus { return .message(status, AudioSync.shared.missingPermission != nil) }
        return .idle
    }

    private var key: String {
        switch content {
        case .listening: "listening"
        case .shazam: "shazam"
        case .message(let text, _): "m:" + text
        case .idle: "idle"
        }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            switch content {
            case .listening:
                Text("Listening to the song…")
            case .shazam:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Shazam is listening…")
                }
            case .message(let text, let fix):
                HStack(spacing: 6) {
                    Text(text).lineLimit(1).truncationMode(.tail)
                    if fix {
                        Button("Fix Permissions…") { AppDelegate.shared?.showSettings() }
                            .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(.white.opacity(0.9))
                    }
                }
            case .idle:
                Color.clear
            }
        }
        .id(key)
        .transition(.opacity)
        .font(.system(size: 11))
        .foregroundStyle(.white.opacity(0.5))
        .frame(maxWidth: .infinity, minHeight: key == "idle" ? 0 : 14, maxHeight: key == "idle" ? 0 : 14, alignment: .leading)
        .clipped()
        .animation(.easeInOut(duration: 0.22), value: key)
    }
}

/// Small pill for secondary actions in the popover.
struct CompactPillStyle: ButtonStyle {
    /// Optional progress (0…1) shown as a fill behind the label.
    var progress: Double? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(white: configuration.isPressed ? 0.26 : 0.19))
                        if let progress {
                            // A flat fill sweeping in from the left; the pill's capsule clip rounds its ends.
                            Rectangle()
                                .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.20)],
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(width: geo.size.width * progress)
                        }
                    }
                }
            )
            .clipShape(Capsule())
            .contentShape(Capsule())
    }
}

private struct ShazamCompactButton: View {
    @ObservedObject private var shazam = ShazamIdentifier.shared
    var body: some View {
        Button { shazam.identify() } label: {
            Label(shazam.isListening ? "Stop" : "Shazam", systemImage: "shazam.logo.fill")
        }
        .buttonStyle(CompactPillStyle())
        .help("Identify the song with Shazam (also syncs the timing)")
    }
}


/// "Listen & Sync" pill whose background fills up while it listens.
private struct ListenButton: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let progress = model.listenProgress
        Button {
            progress != nil ? AudioSync.shared.stop(status: "Not synced: stopped") : AudioSync.shared.start()
        } label: {
            Label(progress != nil ? "Stop" : "Listen & Sync", systemImage: progress != nil ? "stop.fill" : "waveform.badge.magnifyingglass")
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(CompactPillStyle(progress: progress))
        .help("Listen to the system audio and line the lyrics up automatically")
        .disabled(model.lyrics?.isSynced != true)
        .animation(.linear(duration: 0.2), value: progress)
    }
}

private struct PanelDivider: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
    }
}


/// Slider with its value as a percentage.
private struct PercentSlider: View {
    @Binding var value: Double
    var body: some View {
        HStack(spacing: 8) {
            ElyxarSlider(value: $value, range: 0...1)
            Text("\(Int((value * 100).rounded()))%")
                .font(.system(size: 11)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 32, alignment: .trailing)
        }
    }
}


/// Darkness, blur and text size for one mode, as a small card.
private struct BackgroundCard: View {
    let title: String
    let symbol: String
    let caption: String
    @Binding var darkness: Double
    @Binding var blur: Double
    @Binding var textSize: Double
    @Binding var autoText: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: symbol).font(.system(size: 12, weight: .semibold))
                Text(caption).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.4))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Darkness").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                PercentSlider(value: $darkness)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Blur").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                PercentSlider(value: $blur)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Text Size").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Button(autoText ? "Auto" : "Use Auto") { autoText = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(autoText ? 0.35 : 0.8))
                        .disabled(autoText)
                }
                HStack(spacing: 8) {
                    ElyxarSlider(value: Binding(get: { textSize }, set: { textSize = $0; autoText = false }), range: 12...80)
                        .opacity(autoText ? 0.45 : 1)
                    Text(autoText ? "Auto" : "\(Int(textSize.rounded())) pt")
                        .font(.system(size: 11)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.12)))
    }
}


/// Big button: switch between the normal window and the corner widget.
private struct ModeSwitchButton: View {
    @EnvironmentObject private var settings: Settings
    @ObservedObject private var hotkeys = HotKeyCenter.shared
    @State private var hovering = false

    var body: some View {
        Button { settings.widgetMode.toggle() } label: {
            HStack(spacing: 8) {
                Image(systemName: settings.widgetMode ? "macwindow" : "rectangle.inset.topleft.filled")
                    .font(.system(size: 13, weight: .semibold))
                Text(settings.widgetMode ? "Back to Window" : "Switch to Widget")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .overlay(alignment: .trailing) {
                if let key = hotkeys.shortcuts[.toggleWidget] {
                    Text(key.display)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.trailing, 12)
                }
            }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .systemBlue).opacity(hovering ? 1 : 0.88)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}


/// "Stays" or "for 5s": a shortcut can switch something on only for a while (then it switches back).
private struct ShortcutDurationMenu: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared

    private var options: [Double] { action == .timing ? [2, 3, 5, 10] : [0, 3, 5, 10, 30, 60] }

    private func label(_ seconds: Double) -> String {
        if seconds == 0 { return "Stays" }
        return seconds < 60 ? "For \(Int(seconds))s" : "For \(Int(seconds / 60)) min"
    }

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { seconds in
                Button { center.setDuration(seconds, for: action) } label: {
                    if seconds == action.duration { Label(label(seconds), systemImage: "checkmark") } else { Text(label(seconds)) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: action.duration > 0 ? "timer" : "pin")
                Text(label(action.duration))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(action.duration > 0 ? 0.85 : 0.45))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(action == .timing ? "How long the timing control stays visible" : "Switch back automatically after a while")
    }
}

private struct UpdateSettings: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        HStack {
            if updater.isAvailable {
                OptionToggle(title: "Check Automatically", symbol: "arrow.down.circle", isOn: $updater.automaticallyChecks)
            } else {
                Text("This build doesn’t update itself (built from source).")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                Spacer()
            }
            Button("Check Now") { updater.checkForUpdates() }
                .buttonStyle(CompactPillStyle())
                .disabled(!updater.isAvailable)
        }
    }
}

private struct CoversSettings: View {
    @ObservedObject private var settings = Settings.shared
    @State private var cacheSize: Int64 = ArtworkCache.sizeOnDisk()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            OptionToggle(title: "Find Missing Covers Online", symbol: "photo.badge.arrow.down", isOn: $settings.fetchCovers)
            OptionToggle(title: "Replace Low-Quality Covers", symbol: "sparkles", isOn: $settings.upgradeCovers)
            HStack {
                Text("High-quality covers come from the iTunes catalog and are cached. Cache: \(ByteCountFormatter.string(fromByteCount: cacheSize, countStyle: .file)) of 1 GB, oldest removed first.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Clear") {
                    ArtworkCache.clear()
                    cacheSize = ArtworkCache.sizeOnDisk()
                }
                .buttonStyle(CompactPillStyle())
            }
        }
        .onAppear { cacheSize = ArtworkCache.sizeOnDisk() }
    }
}

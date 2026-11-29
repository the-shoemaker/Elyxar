import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @ObservedObject private var shazam = ShazamListener.shared
    @State private var showOptions = false
    @State private var showSettings = false
    @State private var showImporter = false

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            let landscape = full.width > full.height
            let hasPlayer = settings.showPlayer && model.playback != nil
            let side = landscape && hasPlayer
            let panelWidth = side ? min(max(full.width * 0.36, 260), 380) : 0
            let lyricsSize = CGSize(width: full.width - panelWidth, height: full.height)
            let playerHeight: CGFloat = hasPlayer && !side ? 96 : 0
            let layout = layoutFor(lyricsSize, safe: safe, side: side, playerHeight: playerHeight)

            ZStack(alignment: .topLeading) {
                Color.black

                HStack(spacing: 0) {
                    if side {
                        SidePanel(height: full.height, safe: safe)
                            .frame(width: panelWidth)
                            .transition(.opacity)
                    }
                    ZStack {
                        content(layout: layout)
                        if !model.following && settings.displayMode == .scroll && !settings.syncOff
                            && model.lyrics?.isSynced == true && !model.lyricsAreStale {
                            VStack {
                                Spacer()
                                PillButton(title: "Resync", symbol: "arrow.triangle.2.circlepath", prominent: true) {
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { model.resync() }
                                }
                                .shadow(color: .black.opacity(0.4), radius: 10, y: 3)
                                .padding(.bottom, layout.bottomInset + 4)
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(width: lyricsSize.width, height: full.height)
                }

                // Bottom: "no lyrics" card above the mini player (portrait).
                VStack(spacing: 10) {
                    Spacer(minLength: 0)
                    if model.state == .notFound && !model.notFoundDismissed && model.playback != nil {
                        NotFoundCard { showImporter = true }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if hasPlayer && !side {
                        MiniPlayer().transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 12 + max(safe.leading, safe.trailing) * 0.5)
                .padding(.bottom, max(safe.bottom, 12))
                .frame(width: lyricsSize.width, height: full.height, alignment: .bottom)
                .offset(x: panelWidth)

                // Top right: quick options and settings.
                HStack(spacing: 10) {
                    if shazam.isListening { ListeningBadge() }
                    TopButton(symbol: "slider.horizontal.3") { showOptions = true }
                    TopButton(symbol: "gearshape") { showSettings = true }
                }
                .padding(.top, max(safe.top, 12))
                .padding(.trailing, max(safe.trailing, 14))
                .frame(width: full.width, alignment: .trailing)
            }
            .frame(width: full.width, height: full.height)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.3), value: side)
            .animation(.spring(response: 0.45, dampingFraction: 0.88), value: model.state)
            .animation(.spring(response: 0.45, dampingFraction: 0.88), value: model.notFoundDismissed)
            .animation(.easeInOut(duration: 0.25), value: model.following)
            .animation(.easeInOut(duration: 0.3), value: hasPlayer)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .sheet(isPresented: $showOptions) {
            QuickOptionsSheet(importFile: { showOptions = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showImporter = true } })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(white: 0.09))
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(white: 0.07))
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: AppModel.lyricsFileTypes) { result in
            if case .success(let url) = result { model.useLyricsFile(url) }
        }
        .alert("Couldn’t read lyrics", isPresented: Binding(get: { model.importError != nil }, set: { if !$0 { model.importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.importError ?? "")
        }
    }

    private func layoutFor(_ size: CGSize, safe: EdgeInsets, side: Bool, playerHeight: CGFloat) -> LyricsLayout {
        let karaoke = settings.displayMode == .karaoke
        var font: CGFloat
        if settings.autoTextSize {
            font = karaoke ? min(size.width * 0.09, size.height * 0.085) : min(size.width * 0.076, size.height * 0.052)
            font = min(max(font, 20), karaoke ? 60 : 44)
        } else {
            font = settings.textSize
        }
        let top = max(safe.top, 12) + 50
        let bottom = max(safe.bottom, 12) + (playerHeight > 0 ? playerHeight + 10 : 8)
        let pad = side ? 24 : max(22, max(safe.leading, safe.trailing) + 16)
        return LyricsLayout(fontSize: font, topInset: top, bottomInset: bottom, horizontalPadding: pad, textShadow: 0)
    }

    private var contentKey: String {
        switch model.state {
        case .nothingPlaying: return "nothing"
        case .notFound: return "notfound|" + (model.track?.storageKey ?? "")
        case .loading: return model.lyrics == nil || model.lyricsAreStale ? "loading" : "lyrics|" + (model.lyricsKey ?? "")
        case .found: return "lyrics|" + (model.lyricsKey ?? "")
        }
    }

    @ViewBuilder
    private func content(layout: LyricsLayout) -> some View {
        ZStack {
            Group {
                switch model.state {
                case .nothingPlaying:
                    EmptyState()
                case .loading:
                    if let lyrics = model.lyrics, !model.lyricsAreStale { lyricsView(lyrics, layout: layout) } else { LoadingDots() }
                case .notFound:
                    Text("No lyrics for this song")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .found:
                    if let lyrics = model.lyrics { lyricsView(lyrics, layout: layout) } else { Color.clear }
                }
            }
            .id(contentKey)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 30)), removal: .opacity.combined(with: .offset(y: -30))))
        }
        .animation(.easeInOut(duration: 0.5), value: contentKey)
    }

    @ViewBuilder
    private func lyricsView(_ lyrics: Lyrics, layout: LyricsLayout) -> some View {
        if lyrics.instrumental {
            VStack(spacing: 12) {
                Image(systemName: "waveform").font(.system(size: 34, weight: .light)).foregroundStyle(.white.opacity(0.4))
                Text("Instrumental").font(.system(size: 20, weight: .bold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if lyrics.isSynced && !settings.syncOff {
            if settings.displayMode == .karaoke {
                KaraokeLyricsView(lyrics: lyrics, layout: layout)
            } else {
                SyncedLyricsView(lyrics: lyrics, layout: layout)
            }
        } else {
            PlainLyricsView(lyrics: lyrics, layout: layout, unsyncedSource: !lyrics.isSynced)
        }
    }
}

// MARK: - Pieces

private struct TopButton: View {
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color(white: 0.14)))
        }
        .buttonStyle(.plain)
    }
}

private struct ListeningBadge: View {
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "shazam.logo.fill")
            Text("Listening")
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Capsule().fill(Color(white: 0.14)))
        .opacity(pulse ? 1 : 0.6)
        .animation(.easeInOut(duration: 0.8).repeatForever(), value: pulse)
        .onAppear { pulse = true }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

struct Artwork: View {
    let image: UIImage?
    let size: CGFloat
    var corner: CGFloat? = nil

    var body: some View {
        let radius = corner ?? size * 0.18
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(white: 0.12))
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
                    .id(ObjectIdentifier(image))
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.36, weight: .medium)).foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(.easeInOut(duration: 0.35), value: image.map(ObjectIdentifier.init))
    }
}

private struct TrackText: View {
    @EnvironmentObject private var model: AppModel
    var titleSize: CGFloat = 15

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.track?.title ?? "").font(.system(size: titleSize, weight: .semibold))
            Text(subtitle).font(.system(size: titleSize * 0.88)).foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
        .id(model.track?.storageKey)
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.35), value: model.track?.storageKey)
    }

    private var subtitle: String {
        guard let track = model.track else { return "" }
        let artist = track.artist.isEmpty ? "" : track.artist
        if model.isDemo { return artist + " · Demo" }
        if model.shazamOverride { return artist.isEmpty ? "Heard by Shazam" : artist + " · Shazam" }
        return artist
    }
}

private struct Progress: View {
    @EnvironmentObject private var model: AppModel
    let date: Date
    var showTimes = false
    @Binding var scrubbing: Double?

    var body: some View {
        let duration = max(model.playback?.track.duration ?? 0, 0)
        let position = scrubbing ?? model.playback?.position(at: date) ?? 0
        VStack(spacing: 4) {
            ElyxarSlider(value: Binding(get: { duration > 0 ? position / duration : 0 }, set: { scrubbing = $0 * duration }),
                         trackHeight: 4) { editing in
                if !editing, let target = scrubbing {
                    model.seek(to: target)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { scrubbing = nil }
                }
            }
            .disabled(duration <= 0 || !(model.canControl || model.isDemo))
            if showTimes {
                HStack {
                    Text(Self.format(position))
                    Spacer()
                    Text(duration > 0 ? "-" + Self.format(max(duration - position, 0)) : "")
                }
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white.opacity(0.45))
            }
        }
    }

    static func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct Transport: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shazam = ShazamListener.shared
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 22 * scale) {
            if model.isDemo {
                Button { model.togglePlayPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 24 * scale))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 30 * scale)
                }
                Button { model.endShazamSong() } label: { Image(systemName: "xmark").font(.system(size: 18 * scale, weight: .semibold)) }
            } else if model.shazamOverride {
                // Our own clock: listen again to resync, or stop following this song.
                Button { shazam.identify() } label: { Image(systemName: "shazam.logo.fill").font(.system(size: 22 * scale)) }
                Button { model.endShazamSong() } label: { Image(systemName: "xmark").font(.system(size: 18 * scale, weight: .semibold)) }
            } else {
                Button { model.previousTrack() } label: { Image(systemName: "backward.fill").font(.system(size: 18 * scale)) }
                Button { model.togglePlayPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 24 * scale))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 30 * scale)
                }
                Button { model.nextTrack() } label: { Image(systemName: "forward.fill").font(.system(size: 18 * scale)) }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.9))
    }
}

/// Portrait: compact player card at the bottom.
private struct MiniPlayer: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    if settings.showArtwork { Artwork(image: model.artwork, size: 44, corner: 9) }
                    TrackText()
                    Spacer(minLength: 8)
                    Transport(scale: 0.85)
                }
                Progress(date: context.date, scrubbing: $scrubbing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color(white: 0.11)))
        }
    }
}

/// Landscape: artwork and player on the left.
private struct SidePanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    let height: CGFloat
    let safe: EdgeInsets
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            GeometryReader { geo in
                let column = geo.size.width - 24 - max(safe.leading, 16)
                let art = min(column, height - 210)
                VStack(alignment: .leading, spacing: 14) {
                    Spacer(minLength: 0)
                    if settings.showArtwork && art >= 80 {
                        Artwork(image: model.artwork, size: art, corner: 12)
                            .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                    }
                    TrackText(titleSize: 17).frame(width: column, alignment: .leading)
                    Progress(date: context.date, showTimes: true, scrubbing: $scrubbing).frame(width: column)
                    Transport().frame(width: column)
                    Spacer(minLength: 0)
                }
                .padding(.leading, max(safe.leading, 16))
                .padding(.vertical, max(safe.bottom, 12))
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            }
        }
    }
}

private struct NotFoundCard: View {
    @EnvironmentObject private var model: AppModel
    let importFile: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("No lyrics found").font(.system(size: 15, weight: .semibold))
                Text("Add a file and Elyxar remembers it.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 4)
            PillButton(title: "Import", symbol: "doc.badge.plus", prominent: true, action: importFile)
            Button { model.dismissNotFound() } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.6)).frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.11)))
    }
}

private struct EmptyState: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shazam = ShazamListener.shared
    @State private var musicStatus = AppleMusicSource.authorization

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
                .frame(width: 76, height: 76)
                .background(Circle().fill(Color(white: 0.12)))
            Text("Nothing Playing").font(.system(size: 21, weight: .bold))
            Text("Play a song in Apple Music, or let Elyxar listen to music from any app.")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            VStack(spacing: 10) {
                PillButton(title: shazam.isListening ? "Listening…" : "Listen with Shazam", symbol: "shazam.logo.fill", prominent: true) {
                    shazam.identify()
                }
                if musicStatus != .authorized {
                    PillButton(title: "Connect Apple Music", symbol: "music.note") {
                        if musicStatus == .notDetermined {
                            model.music.requestAccess { _ in
                                musicStatus = AppleMusicSource.authorization
                                model.start()
                            }
                        } else if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Button("Try the Demo") { model.startDemo() }
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 4)
                Text(shazam.status ?? " ")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
                    .frame(height: 16)
                    .animation(.easeInOut(duration: 0.2), value: shazam.status)
            }
            .padding(.top, 8)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LoadingDots: View {
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { i in
                Circle().fill(.white.opacity(0.5)).frame(width: 8, height: 8)
                    .scaleEffect(pulse ? 1 : 0.5)
                    .opacity(pulse ? 0.9 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.18), value: pulse)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { pulse = true }
    }
}

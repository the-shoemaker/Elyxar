import SwiftUI
import UniformTypeIdentifiers

/// Which arrangement the window uses for the player chrome.
enum ChromeLayout: Equatable {
    case none      // text only
    case bottom    // narrow / widget: floating player card on hover
    case side      // wide: artwork + player on the left
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @EnvironmentObject private var windowState: WindowState
    @State private var dropTargeted = false
    @State private var showSpinner = false

    private var compact: Bool { settings.widgetMode }
    private var opacity: Double { settings.effectiveBackgroundOpacity }

    private func chrome(for size: CGSize) -> ChromeLayout {
        if !settings.showPlayer || model.playback == nil { return .none }
        if settings.widgetMode { return .bottom }
        return size.width >= 720 && size.width >= size.height * 1.2 ? .side : .bottom
    }

    var body: some View {
        GeometryReader { geo in
            let chrome = chrome(for: geo.size)
            // The player panel hugs its artwork: no wide empty gap between the cover and the lyrics.
            let panelWidth: CGFloat = {
                let base = min(max(geo.size.width * 0.34, 260), 380)
                let art = min(base - 56, geo.size.height * 0.46, geo.size.height - 240)
                return settings.showArtwork && art >= 72 ? max(min(base, art + 56), 220) : base
            }()
            let lyricsSize = CGSize(width: chrome == .side ? geo.size.width - panelWidth : geo.size.width, height: geo.size.height)
            let layout = layoutFor(lyricsSize, chrome: chrome)
            let radius: CGFloat = windowState.isFullScreen ? 0 : 16
            // While the window changes its size, only what comes and goes is animated (by its own transition), never places.
            let resizing = windowState.isResizing
            ZStack(alignment: .topLeading) {
                // Background: blur (optional) + black at the chosen opacity. Only this fades.
                // Two independent layers: blur of what's behind (radius from the Blur slider),
                // then black at the Background slider's opacity. Both rounded.
                if settings.effectiveBlur > 0.005 {
                    BackdropBlur(radius: CGFloat(1.5 + pow(settings.effectiveBlur, 1.4) * 78), cornerRadius: radius)
                        .allowsHitTesting(false)
                }
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black.opacity(opacity))
                    .transaction { $0.animation = nil } // darkness follows its slider instantly too

                HStack(spacing: 0) {
                    if chrome == .side {
                        SidePlayerView(width: panelWidth, height: geo.size.height)
                            .frame(width: panelWidth)
                            .transition(.opacity.animation(.easeInOut(duration: 0.3)))
                    }
                    ZStack {
                        lyricsContent(layout: layout)
                        if !model.following && settings.displayMode == .scroll && !settings.syncOff && model.lyrics?.isSynced == true && !model.lyricsAreStale {
                            VStack {
                                Spacer()
                                PillButton(title: "Resync", symbol: "arrow.triangle.2.circlepath", prominent: true) {
                                    withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { model.resync() }
                                }
                                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                                .padding(.bottom, chrome == .bottom && windowState.mouseInside ? 92 : 18)
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity).animation(.easeInOut(duration: 0.25)))
                        }
                    }
                    .frame(width: lyricsSize.width, height: geo.size.height)
                }
                // Every layer is exactly the window's size: nothing can push content past the bottom edge.
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)

                // Bottom stack: "no lyrics" modal above the floating player card.
                // Short windows (e.g. the widget) only have room for one card: the player wins while hovering.
                let tight = geo.size.height < 300
                let playerCard = chrome == .bottom && windowState.mouseInside
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if model.state == .notFound && !model.notFoundDismissed && model.playback != nil && !(tight && playerCard) {
                        NotFoundCard(compact: compact || tight || geo.size.width < 420)
                            .transition(.move(edge: .bottom).combined(with: .opacity).animation(.spring(response: 0.45, dampingFraction: 0.88)))
                    }
                    if playerCard {
                        FloatingPlayerView(width: geo.size.width)
                            .transition(.move(edge: .bottom).combined(with: .opacity).animation(.spring(response: 0.38, dampingFraction: 0.86)))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .frame(width: lyricsSize.width, height: geo.size.height, alignment: .bottom)
                .offset(x: chrome == .side ? panelWidth : 0)

                // A thin progress line while the player isn't showing (optional, per mode).
                if settings.showProgress && model.playback != nil && chrome != .side && !(chrome == .bottom && windowState.mouseInside)
                    && !(model.state == .notFound && !model.notFoundDismissed) {
                    HairlineProgress().padding(.horizontal, 22).padding(.bottom, 8)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                        .transition(.opacity.animation(.spring(response: 0.38, dampingFraction: 0.86)))
                        .allowsHitTesting(false)
                }

                // Invisible drag strip along the top: the window (and widget) can always be moved from here,
                // even where lyrics sit underneath or in click-through mode.
                WindowDragStrip()
                    .frame(height: 28)
                    .frame(maxWidth: .infinity)

                // Small floating buttons, top right, level with the traffic lights.
                TopButtons(alwaysVisible: chrome == .side)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 10)
                    .padding(.top, 5)

                if dropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                        .padding(8)
                        .overlay(Label("Drop lyrics file", systemImage: "doc.text").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white))
                        .allowsHitTesting(false)
                }
            }
            // The whole layer uses the full window (title bar included); insets are applied by hand.
            // Without this, content below is pushed down by the title bar height and cut off.
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .ignoresSafeArea()
            .animation(resizing ? nil : .easeInOut(duration: 0.3), value: chrome)
            .animation(resizing ? nil : .spring(response: 0.38, dampingFraction: 0.86), value: windowState.mouseInside)
            .animation(resizing ? nil : .spring(response: 0.45, dampingFraction: 0.88), value: model.state)
            .animation(resizing ? nil : .spring(response: 0.45, dampingFraction: 0.88), value: model.notFoundDismissed)
            .animation(resizing ? nil : .easeInOut(duration: 0.25), value: model.following)
            .animation(resizing ? nil : .spring(response: 0.4, dampingFraction: 0.85), value: settings.clickThrough)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .contextMenu { ElyxarMenuItems() }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { model.useLyricsFile(url) }
            }
            return true
        }
    }

    private func layoutFor(_ size: CGSize, chrome: ChromeLayout) -> LyricsLayout {
        let karaoke = settings.displayMode == .karaoke
        var font: CGFloat
        if settings.effectiveAutoTextSize {
            if compact {
                // Controls only appear on hover, so the widget can use bigger text.
                font = min(max(size.height * 0.2, 15), 38)
                font = min(font, size.width * 0.085)
            } else {
                // Karaoke shows only two lines, so they can be much bigger.
                font = karaoke ? min(size.width * 0.07, size.height * 0.11) : min(size.width * 0.07, size.height * 0.082)
                font = min(max(font, 15), karaoke ? 84 : 60)
            }
        } else {
            font = settings.effectiveTextSize
        }
        let top: CGFloat = compact ? 6 : 34
        let bottom: CGFloat = chrome == .side ? 24 : (compact ? 6 : 18)
        let pad = chrome == .side ? min(max(size.width * 0.045, 18), 36) : min(max(size.width * 0.07, 16), 72)
        return LyricsLayout(fontSize: font, topInset: top, bottomInset: bottom, horizontalPadding: compact ? 14 : pad,
                            textShadow: opacity < 0.6 ? 0.55 * (1 - opacity) : 0)
    }

    /// Identity of what is shown: changes only when *different content* appears,
    /// so songs crossfade once (old lyrics stay, dimmed, while the next ones load).
    private var contentKey: String {
        switch model.state {
        case .nothingPlaying: return "nothing"
        case .notFound: return "notfound|" + (model.track?.storageKey ?? "")
        case .loading: return model.lyrics == nil || model.lyricsAreStale ? "loading" : "lyrics|" + (model.lyricsKey ?? "")
        case .found: return "lyrics|" + (model.lyricsKey ?? "")
        }
    }

    @ViewBuilder
    private func lyricsContent(layout: LyricsLayout) -> some View {
        ZStack {
            stateContent(layout: layout)
                .id(contentKey)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 36)),
                                        removal: .opacity.combined(with: .offset(y: -36)))
                    .animation(.easeInOut(duration: 0.5)))
        }
        .animation(windowState.isResizing ? nil : .easeInOut(duration: 0.5), value: contentKey)
        .onChange(of: model.state) { _, state in
            // Only show the loading dots if a lookup takes a while.
            showSpinner = false
            if state == .loading && (model.lyrics == nil || model.lyricsAreStale) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if model.state == .loading { withAnimation { showSpinner = true } } }
            }
        }
    }

    @ViewBuilder
    private func stateContent(layout: LyricsLayout) -> some View {
        switch model.state {
        case .nothingPlaying:
            EmptyStateView(symbol: "music.note", title: "Nothing Playing", subtitle: "Play a song in any app and its lyrics appear here.", compact: compact,
                           accessory: compact ? nil : AnyView(VStack(spacing: 10) {
                               HStack(spacing: 8) {
                                   PillButton(title: "Rescan", symbol: "arrow.clockwise") { model.rescan() }
                                   ShazamButton()
                               }
                               ShazamStatus()
                           }))
        case .loading:
            // Never show the previous song's lyrics: fade them out, fade the right ones in when ready.
            if let lyrics = model.lyrics, !model.lyricsAreStale {
                lyricsView(lyrics, layout: layout, frozen: false)
            } else {
                LoadingView(compact: compact).opacity(showSpinner ? 1 : 0)
            }
        case .notFound:
            // The actions live in the bottom card; the centre just says it quietly.
            Text("No lyrics for this song")
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .found:
            if let lyrics = model.lyrics { lyricsView(lyrics, layout: layout, frozen: false) } else { Color.clear }
        }
    }

    @ViewBuilder
    private func lyricsView(_ lyrics: Lyrics, layout: LyricsLayout, frozen: Bool) -> some View {
        if lyrics.instrumental {
            EmptyStateView(symbol: "waveform", title: "Instrumental", subtitle: "Enjoy the music.", compact: compact)
        } else if lyrics.isSynced && !settings.syncOff {
            if settings.displayMode == .karaoke {
                KaraokeLyricsView(lyrics: lyrics, layout: layout)
            } else {
                SyncedLyricsView(lyrics: lyrics, layout: layout)
            }
        } else if lyrics.isSynced || lyrics.plain != nil {
            PlainLyricsView(lyrics: lyrics, layout: layout, unsyncedSource: !lyrics.isSynced)
        } else {
            Color.clear
        }
    }
}

// MARK: - Window drag strip

struct WindowDragStrip: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

// MARK: - Top buttons

struct TopButtons: View {
    @EnvironmentObject private var settings: Settings
    @EnvironmentObject private var windowState: WindowState
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shazam = ShazamIdentifier.shared

    private var layoutKey: String {
        "\(model.listenProgress != nil)|\(shazam.isListening)|\(model.offsetPillShown)|\(windowState.mouseInTopRight)|\(abs(model.autoOffset) > 0.001)"
    }
    let alwaysVisible: Bool

    var body: some View {
        HStack(spacing: 2) {
            OffsetPill()       // briefly after syncing / via shortcut
            SyncProgressRing() // always visible while listening
            HStack(spacing: 2) {
                IconButton(symbol: settings.alwaysOnTop ? "pin.fill" : "pin", size: 11, active: settings.alwaysOnTop, help: "Keep on Top") {
                    settings.alwaysOnTop.toggle()
                }
                OptionsButton()
            }
            .opacity(!settings.buttonsOnHover || windowState.mouseInside ? 1 : 0)
        }
        // Anything appearing on the left (ring, timing) slides the buttons over smoothly.
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: layoutKey)
        .animation(.easeInOut(duration: 0.2), value: windowState.mouseInside)
        .geometryGroup() // stays in its corner while the window changes its size
    }
}

/// Quick "− +0.3s +" timing control. Every click restarts its timer; hovering keeps it.
struct OffsetPill: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @EnvironmentObject private var windowState: WindowState

    private var visible: Bool {
        guard model.lyrics?.isSynced == true, !model.lyricsAreStale, !settings.syncOff else { return false }
        return model.offsetPillShown || (settings.timingOnHover && windowState.mouseInTopRight)
    }

    var body: some View {
        if visible {
            HStack(spacing: 2) {
                IconButton(symbol: "minus", size: 10, help: "Move lyrics back (−0.1s)") {
                    model.setOffset(model.offset + 0.1); model.showOffsetPill()
                }
                Text(verbatim: Seconds.text((-model.offset * 10).rounded() / 10 + 0))
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 40)
                    .contentTransition(.numericText(value: -model.offset))
                IconButton(symbol: "plus", size: 10, help: "Move lyrics ahead (+0.1s)") {
                    model.setOffset(model.offset - 0.1); model.showOffsetPill()
                }
                if abs(model.autoOffset) > 0.001 {
                    // Remove the auto-sync offset (and don't auto-sync this song from this app again).
                    IconButton(symbol: "xmark", size: 9, help: "Remove auto-sync for this song") {
                        model.removeAutoSync(); model.showOffsetPill()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .padding(.horizontal, 4)
            .background(Capsule().fill(Color(white: 0.14)).shadow(color: .black.opacity(0.35), radius: 6, y: 2))
            .onHover { model.offsetPillHover($0) }
            .animation(.easeOut(duration: 0.15), value: model.offset)
            .transition(.scale(scale: 0.85, anchor: .trailing).combined(with: .opacity))
        }
    }
}

/// Small ring at the top right while Elyxar listens to sync (Listen & Sync or Shazam).
struct SyncProgressRing: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var shazam = ShazamIdentifier.shared
    @State private var spin = false

    var body: some View {
        let listening = model.listenProgress != nil
        let active = listening || shazam.isListening
        ZStack {
            Circle().inset(by: 1.5).stroke(Color.white.opacity(0.15), lineWidth: 2)
            if listening {
                Circle().inset(by: 1.5).trim(from: 0, to: model.listenProgress ?? 0)
                    .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: model.listenProgress)
            } else {
                Circle().inset(by: 1.5).trim(from: 0, to: 0.28)
                    .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: spin)
            }
            Image(systemName: shazam.isListening && !listening ? "shazam.logo.fill" : "waveform")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(width: 20, height: 20)
        .padding(.horizontal, 4)
        .help(listening ? "Listening to sync the lyrics…" : "Shazam is listening…")
        .opacity(active ? 1 : 0)
        .scaleEffect(active ? 1 : 0.6)
        .frame(width: active ? 28 : 0)
        .animation(.easeInOut(duration: 0.25), value: active)
        .onAppear { spin = true }
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    var corner: CGFloat? = nil

    var body: some View {
        let radius = corner ?? size * 0.18
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(white: 0.12))
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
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

struct OptionsButton: View {
    @State private var showing = false
    var body: some View {
        IconButton(symbol: "slider.horizontal.3", size: 11, active: showing, help: "Options") { showing.toggle() }
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                OptionsPanel()
                    .environmentObject(AppModel.shared)
                    .environmentObject(Settings.shared)
            }
    }
}

// MARK: - Players

/// Shared playback state for the player views.
private struct ProgressBar: View {
    @EnvironmentObject private var model: AppModel
    let date: Date
    var showTimes = true
    @Binding var scrubbing: Double?

    var body: some View {
        let duration = max(model.playback?.track.duration ?? 0, 0)
        // `date` comes twice a second. Right after a seek it's still from before, which would show a place before the chosen one.
        let position = scrubbing ?? model.playback.map { $0.position(at: max(date, $0.sampledAt)) } ?? 0
        VStack(spacing: 3) {
            ElyxarSlider(value: Binding(get: { duration > 0 ? position / duration : 0 },
                                        set: { scrubbing = $0 * duration }),
                         trackHeight: 4) { editing in
                if !editing, let target = scrubbing {
                    model.seek(to: target) // counts at once, whatever the player still reports
                    scrubbing = nil
                }
            }
            .disabled(duration <= 0)
            if showTimes {
                HStack {
                    Text(Self.format(position))
                    Spacer()
                    Text("-" + Self.format(max(duration - position, 0)))
                }
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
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

private struct TransportButtons: View {
    @EnvironmentObject private var model: AppModel
    var scale: CGFloat = 1
    var showSkip = true

    var body: some View {
        HStack(spacing: 10 * scale) {
            if showSkip { IconButton(symbol: "backward.fill", size: 12 * scale, help: "Previous Track") { model.previousTrack() } }
            IconButton(symbol: model.isPlaying ? "pause.fill" : "play.fill", size: 16 * scale, help: "Play / Pause") { model.togglePlayPause() }
                .contentTransition(.symbolEffect(.replace))
            if showSkip { IconButton(symbol: "forward.fill", size: 12 * scale, help: "Next Track") { model.nextTrack() } }
        }
    }
}

private struct TrackTitle: View {
    @EnvironmentObject private var model: AppModel
    var titleSize: CGFloat = 13
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(model.track?.title ?? "")
                .font(.system(size: titleSize, weight: .semibold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: titleSize * 0.9))
                .foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .id(model.track?.storageKey)
        .transition(.opacity.combined(with: .offset(y: 6)))
        .animation(.easeInOut(duration: 0.35), value: model.track?.storageKey)
    }

    private var subtitle: String {
        guard let track = model.track else { return "" }
        return track.artist.isEmpty ? (model.playback?.appName ?? "") : track.artist
    }
}

/// Floating player card (narrow windows, widget): slides up on hover.
struct FloatingPlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    let width: CGFloat
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Group {
                if width >= 460 {
                    HStack(spacing: 10) {
                        if settings.showArtwork { ArtworkView(image: model.artwork, size: 32) }
                        TrackTitle(titleSize: 12).frame(maxWidth: 170, alignment: .leading)
                        ProgressBar(date: context.date, showTimes: false, scrubbing: $scrubbing).frame(maxWidth: .infinity)
                        TransportButtons(scale: 0.85)
                    }
                } else {
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            if settings.showArtwork { ArtworkView(image: model.artwork, size: 28) }
                            TrackTitle(titleSize: 12)
                            Spacer(minLength: 4)
                            TransportButtons(scale: 0.8, showSkip: width > 300)
                        }
                        ProgressBar(date: context.date, showTimes: false, scrubbing: $scrubbing)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(white: 0.11))
                    .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            )
            .frame(maxWidth: 640)
        }
    }
}

/// Thin progress line shown while the player card is hidden.
struct HairlineProgress: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var windowState: WindowState
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            GeometryReader { geo in
                let duration = max(model.playback?.track.duration ?? 0, 0)
                let fraction = duration > 0 ? min((model.playback?.position(at: context.date) ?? 0) / duration, 1) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.5)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * fraction))
                        .shadow(color: .white.opacity(0.15), radius: 3)
                        .animation(windowState.isResizing ? nil : .linear(duration: 1), value: fraction)
                }
                .geometryGroup()
            }
            .frame(height: 4)
        }
    }
}

/// Wide windows: large artwork + player on the left.
struct SidePlayerView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    let width: CGFloat
    let height: CGFloat
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            // Title, progress, buttons and margins need ~240 pt; the artwork gets what's left (or hides).
            let room = height - 240
            let art = min(width - 56, height * 0.46, room)
            let showArt = settings.showArtwork && art >= 72
            let column = showArt ? art : min(width - 56, 300)
            // (The panel's width is art + 56 when the artwork sets the size: 28 pt on each side.)
            VStack(alignment: .leading, spacing: 16) {
                Spacer(minLength: 34)
                if showArt {
                    ArtworkView(image: model.artwork, size: art, corner: 12)
                        .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
                }
                TrackTitle(titleSize: 17)
                    .frame(width: column, alignment: .leading)
                ProgressBar(date: context.date, scrubbing: $scrubbing)
                    .frame(width: column)
                TransportButtons(scale: 1.15)
                    .frame(width: column)
                Spacer(minLength: 24)
            }
            .padding(.leading, 28)
            .frame(width: width, height: height, alignment: .leading)
        }
    }
}

// MARK: - Shazam

struct ShazamButton: View {
    @ObservedObject private var shazam = ShazamIdentifier.shared
    var body: some View {
        PillButton(title: shazam.isListening ? "Listening…" : "Identify with Shazam", symbol: "shazam.logo.fill") { shazam.identify() }
    }
}

struct ShazamStatus: View {
    @ObservedObject private var shazam = ShazamIdentifier.shared
    var body: some View {
        // Always occupies its line, so messages fade in without moving anything.
        let text = shazam.isListening ? String(localized: "Shazam is listening…") : (shazam.status ?? " ")
        Text(text)
            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            .lineLimit(1)
            .frame(height: 14)
            .id(text)
            .transition(.opacity)
            .animation(.easeInOut(duration: 0.22), value: text)
    }
}

// MARK: - Empty states

struct EmptyStateView: View {
    let symbol: String
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    var compact = false
    var actionTitle: LocalizedStringResource? = nil
    var actionSymbol: String? = nil
    var action: (() -> Void)? = nil
    var accessory: AnyView? = nil

    var body: some View {
        VStack(spacing: compact ? 6 : 12) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 20 : 34, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
                .frame(width: compact ? 40 : 72, height: compact ? 40 : 72)
                .background(Circle().fill(Color(white: 0.12)))
            Text(title).font(.system(size: compact ? 14 : 19, weight: .bold)).foregroundStyle(.white.opacity(0.9))
            if !compact {
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.45)).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                PillButton(title: actionTitle, symbol: actionSymbol, action: action)
                    .padding(.top, compact ? 0 : 6)
            }
            if let accessory { accessory.padding(.top, 6) }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoadingView: View {
    var compact = false
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { i in
                Circle().fill(.white.opacity(0.5)).frame(width: 7, height: 7)
                    .scaleEffect(pulse ? 1 : 0.5)
                    .opacity(pulse ? 0.9 : 0.3)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.18), value: pulse)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { pulse = true }
    }
}

/// "No lyrics" as a small modal at the bottom; the X hides it for this song.
struct NotFoundCard: View {
    @EnvironmentObject private var model: AppModel
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            if !compact {
                Image(systemName: "text.badge.xmark")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color(white: 0.17)))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("No lyrics found").font(.system(size: 13, weight: .semibold))
                if !compact {
                    Text("Add a file and Elyxar remembers it.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 6)
            PillButton(title: compact ? "Import" : "Import…", symbol: "doc.badge.plus", prominent: true) { model.importLyricsFile() }
            if !compact {
                IconButton(symbol: "arrow.clockwise", size: 11, help: "Search Again") { model.retryLookup() }
            }
            IconButton(symbol: "xmark", size: 10, help: "Close") { model.dismissNotFound() }
        }
        .foregroundStyle(.white)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, compact ? 4 : 8)
        .background(
            RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                .fill(Color(white: 0.11))
                .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        )
        .frame(maxWidth: 520)
    }
}

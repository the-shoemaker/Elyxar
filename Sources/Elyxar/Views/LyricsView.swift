import SwiftUI
#if os(macOS)
import AppKit
#endif

struct EdgeFadeMask: View {
    var topClear: CGFloat
    var topFade: CGFloat
    var bottomClear: CGFloat
    var bottomFade: CGFloat

    var body: some View {
        GeometryReader { geo in
            let h = max(geo.size.height, 1)
            LinearGradient(stops: stops(height: h), startPoint: .top, endPoint: .bottom)
        }
    }

    private func stops(height h: CGFloat) -> [Gradient.Stop] {
        // Never let the two fades overlap on tiny windows.
        let budget = h * 0.48
        let tClear = min(topClear, budget * 0.6), tFade = min(topFade, budget - tClear)
        let bClear = min(bottomClear, budget * 0.6), bFade = min(bottomFade, budget - bClear)
        var stops: [Gradient.Stop] = [.init(color: .clear, location: 0)]
        let samples = 10
        for i in 0...samples {
            let x = CGFloat(i) / CGFloat(samples)
            stops.append(.init(color: .black.opacity(x * x * (3 - 2 * x)), location: (tClear + tFade * x) / h))
        }
        for i in 0...samples {
            let x = CGFloat(i) / CGFloat(samples)
            stops.append(.init(color: .black.opacity(1 - x * x * (3 - 2 * x)), location: (h - bClear - bFade + bFade * x) / h))
        }
        stops.append(.init(color: .clear, location: 1))
        return stops
    }
}

struct LyricsLayout {
    var fontSize: CGFloat
    var topInset: CGFloat
    var bottomInset: CGFloat
    var horizontalPadding: CGFloat
    var textShadow: Double
}

/// Where rows sit inside the viewport. A plain reference box: updating it never re-renders anything.
final class RowPositions {
    var frames: [Int: CGRect] = [:]
    /// Waits for the lines to have their final heights after the window or the text changed its size.
    var settle: DispatchWorkItem?
}

/// Synced lyrics, scroll mode: centred, scrollable, follows playback.
struct SyncedLyricsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    @EnvironmentObject private var windowState: WindowState
    let lyrics: Lyrics
    let layout: LyricsLayout

    @State private var scrollMonitor: Any?
    @State private var positioned = false
    @State private var positions = RowPositions()
    @State private var lastUserScroll = Date.distantPast
    /// You scrolled back (to lines already sung): don't pull you away, wait for Resync.
    @State private var scrolledBack = false
    @State private var lastSize: CGSize?
    @State private var appearedAt = Date()

    private var wordMode: Bool { lyrics.hasWordTiming && settings.syncMode == .word }
    /// Reading line as a fraction of the usable height.
    private let readingFraction: CGFloat = 0.42

    var body: some View {
        GeometryReader { geo in
            let rows = model.rows
            let active = model.activeRow
            let spacing = layout.fontSize * 0.62
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    // Lazy: only the lines near the viewport exist, so resizing and scrolling stay cheap.
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        Color.clear.frame(height: geo.size.height * 0.5)
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            rowView(row, index: index, active: active)
                                .geometryGroup() // a line's own animations never carry its place along, only scrolling moves it
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("lyricsViewport")) } action: { frame in
                                    positions.frames[index] = frame
                                    if index == model.activeRow { maybePickUp(frame: frame, size: geo.size) }
                                }
                                .id(index)
                        }
                        Color.clear.frame(height: geo.size.height * 0.6)
                    }
                    .padding(.horizontal, layout.horizontalPadding)
                }
                .coordinateSpace(name: "lyricsViewport")
                .scrollContentBackground(.hidden)
                #if os(iOS)
                // Touch: a drag means "I want to look around".
                .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { _ in userScrolled() })
                #endif
                .onAppear {
                    installScrollMonitor()
                    appearedAt = Date()
                    // Position first (after the lazy layout exists), again once the real line heights are
                    // known, then fade in: no visible jump.
                    DispatchQueue.main.async {
                        scroll(proxy, size: geo.size, animated: false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                            scroll(proxy, size: lastSize ?? geo.size, animated: false)
                            withAnimation(.easeOut(duration: 0.35)) { positioned = true }
                        }
                    }
                }
                .onDisappear { removeScrollMonitor() }
                // One trigger for "where should we be": line changes and resyncs never start two competing animations.
                .onChange(of: ScrollTarget(row: active, following: model.following)) { old, new in
                    guard new.following else {
                        // Scrolled away: once the song reaches the spot you're looking at, follow again.
                        if let frame = positions.frames[new.row] { maybePickUp(frame: frame, size: geo.size) }
                        return
                    }
                    // Leaving an instrumental break: a slower, softer glide into the first line.
                    let fromGap: Bool = {
                        guard model.rows.indices.contains(old.row) else { return old.row < 0 }
                        if case .gap = model.rows[old.row] { return true }
                        return false
                    }()
                    // Right after the lyrics appear (song start, players settling their position): jump, don't glide,
                    // so there's no scrolling down and back up while things settle.
                    let settling = Date().timeIntervalSince(appearedAt) < 1.2
                    scroll(proxy, size: geo.size, animated: !windowState.isResizing && !settling, gentle: fromGap)
                }
                .onChange(of: geo.size, initial: true) { _, size in
                    lastSize = size
                    scroll(proxy, size: size, animated: false)
                    settle(proxy)
                }
                .onChange(of: layout.fontSize) {
                    // Window and widget have their own text size: the line being sung stays in sight from the first moment.
                    if windowState.isResizing { scroll(proxy, size: geo.size, animated: false) }
                    settle(proxy)
                }
                .onChange(of: model.following) { _, following in if following { scrolledBack = false } }
            }
        }
        .mask(EdgeFadeMask(topClear: layout.topInset, topFade: layout.fontSize * 2.6, bottomClear: layout.bottomInset * 0.5, bottomFade: layout.fontSize * 4))
        .opacity(positioned ? 1 : 0)
    }

    private func anchor(for size: CGSize) -> CGFloat {
        let usable = max(size.height - layout.topInset - layout.bottomInset, 1)
        return (layout.topInset + usable * readingFraction) / max(size.height, 1)
    }

    /// Puts the active row at the reading line.
    private func scroll(_ proxy: ScrollViewProxy, size: CGSize, animated: Bool, gentle: Bool = false) {
        guard model.following, !model.rows.isEmpty else { return }
        let target = min(max(model.activeRow, 0), model.rows.count - 1)
        let anchor = UnitPoint(x: 0, y: anchor(for: size))
        if animated {
            // Slow, critically damped glide: no overshoot, no rush.
            withAnimation(gentle ? .easeInOut(duration: 1.3) : .spring(response: 0.9, dampingFraction: 1.0)) {
                proxy.scrollTo(target, anchor: anchor)
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { proxy.scrollTo(target, anchor: anchor) }
        }
    }

    /// Lines outside the view only have estimated heights and a new text size glides in, so the line being sung can
    /// drift away after the first jump. While a song is paused no next line would put that right, so keep an eye on it
    /// for a second and bring it back when it's off.
    private func settle(_ proxy: ScrollViewProxy, row: Int? = nil, checks: Int = 9) {
        positions.settle?.cancel()
        guard checks > 0 else { return }
        let row = row ?? model.activeRow
        let work = DispatchWorkItem {
            // The next line glides in by itself, and someone looking around isn't pulled back.
            guard model.following, model.activeRow == row, let size = lastSize else { return }
            if !isInPlace(row: row, size: size) { scroll(proxy, size: size, animated: false) }
            settle(proxy, row: row, checks: checks - 1)
        }
        positions.settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func isInPlace(row: Int, size: CGSize) -> Bool {
        guard let frame = positions.frames[max(row, 0)] else { return false }
        return abs(frame.minY - anchor(for: size) * (size.height - frame.height)) < 2
    }

    /// The row sitting at the reading line right now (from the last known positions of visible rows).
    private func rowAtReadingLine(size: CGSize) -> Int? {
        let y = anchor(for: size) * size.height
        let visible = positions.frames.filter { $0.value.maxY > 0 && $0.value.minY < size.height }
        return visible.filter { $0.value.minY <= y }.max { $0.value.minY < $1.value.minY }?.key
            ?? visible.min { $0.value.minY < $1.value.minY }?.key
    }

    /// You scrolled ahead and the song reached the spot you're looking at (or passed it): follow again, smoothly.
    /// Works for any distance: as soon as the line being sung is at or below the reading line.
    private func maybePickUp(frame: CGRect, size: CGSize) {
        guard !model.following, !scrolledBack, Date().timeIntervalSince(lastUserScroll) > 0.9 else { return }
        // Only trust positions of rows that are actually on screen.
        guard frame.maxY > 0, frame.minY < size.height else { return }
        let followedY = anchor(for: size) * (size.height - frame.height)
        if frame.minY >= followedY - layout.fontSize * 0.6 {
            model.following = true
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func rowView(_ row: LyricsRow, index: Int, active: Int) -> some View {
        let distance = index - active
        let isActive = distance == 0
        let resizing = windowState.isResizing
        switch row {
        case .line(let line):
            LyricLineView(line: line, isActive: isActive, wordMode: wordMode, fontSize: layout.fontSize,
                          alignment: lineAlignment(line, lyrics: lyrics, settings: settings), textShadow: layout.textShadow,
                          duetInset: lyrics.hasDuet ? layout.fontSize * 2.4 : 0)
                .modifier(LineHover(baseOpacity: rowOpacity(distance: distance), isActive: isActive, enabled: true))
                .fading(resizing) { $0.blur(radius: rowBlur(distance: distance)) }
                .animation(resizing ? nil : isActive ? .easeOut(duration: 0.3) : .easeInOut(duration: 1.1), value: isActive)
                .animation(resizing ? nil : .easeInOut(duration: 0.9), value: distance)
                .animation(resizing ? nil : .easeInOut(duration: 0.5), value: model.following)
                .onTapGesture { model.seek(toLine: line.id) }
        case .gap(_, let start, let end):
            // Always laid out (dim when inactive), so nothing pops in and pushes lines around.
            GapView(start: start, end: end, isActive: isActive, fontSize: layout.fontSize, alignment: settings.alignment)
                .fading(resizing) { $0.opacity(rowOpacity(distance: distance)).blur(radius: rowBlur(distance: distance)) }
                .animation(resizing ? nil : isActive ? .easeOut(duration: 0.3) : .easeInOut(duration: 1.1), value: isActive)
                .animation(resizing ? nil : .easeInOut(duration: 0.9), value: distance)
                .animation(resizing ? nil : .easeInOut(duration: 0.5), value: model.following)
        }
    }

    private func rowOpacity(distance: Int) -> Double {
        // During instrumental breaks the next line is shown brighter so you can get ready.
        if distance == 0 { return 1 }
        if distance == 1 && model.activeRowIsGap { return 0.62 }
        // While you look around, every line is equally readable.
        guard model.following else { return 0.36 }
        // Lines further from the one being sung step down gently, so the edges fade instead of stopping.
        let steps = Double(min(abs(distance), 5) - 1)
        return 0.36 * pow(0.78, steps)
    }

    /// A soft depth blur that grows with the distance from the line being sung (none while you scroll).
    private func rowBlur(distance: Int) -> CGFloat {
        guard model.following, abs(distance) >= 2 else { return 0 }
        let steps = CGFloat(min(abs(distance), 6) - 1)
        return min(steps * 1.1, 4.5) * layout.fontSize / 32
    }

    // MARK: Manual scrolling

    /// Native scrolling; we only notice that the user took over and stop following.
    private func installScrollMonitor() {
        #if os(macOS)
        removeScrollMonitor()
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // Only scrolling over the lyrics window means "I want to look around" (not Settings, popovers…).
            if abs(event.scrollingDeltaY) > 0.5, event.window is LyricsWindow {
                userScrolled()
            }
            return event
        }
        #endif
    }

    private func userScrolled() {
        lastUserScroll = Date()
        if model.following { model.following = false }
        // Looking at lines before the one being sung = reading back; ahead = waiting for the song.
        if let size = lastSize, let viewRow = rowAtReadingLine(size: size) {
            scrolledBack = viewRow < model.activeRow
        }
    }

    private func removeScrollMonitor() {
        #if os(macOS)
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        #endif
        scrollMonitor = nil
    }
}

/// Duets: the lead singer on the left, the other voice on the right, together centred,
/// whatever the alignment setting is. Everything else follows the setting.
@MainActor func lineAlignment(_ line: LyricLine, lyrics: Lyrics, settings: Settings) -> HorizontalAlignment {
    voiceAlignment(line.voice, duet: lyrics.hasDuet, settings: settings)
}

@MainActor func voiceAlignment(_ voice: LyricVoice, duet: Bool, settings: Settings) -> HorizontalAlignment {
    if duet {
        switch voice {
        case .primary: return .leading
        case .secondary: return .trailing
        case .together: return .center
        }
    }
    return settings.alignment == .center ? .center : .leading
}

// MARK: - Karaoke

/// Karaoke: just two lines, big and centred: the one being sung on top, the next one below.
/// When the next line starts, it glides up into the top place while the finished line fades out,
/// and the line after it fades in underneath. Nothing else on screen.
struct KaraokeLyricsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var windowState: WindowState
    @EnvironmentObject private var settings: Settings
    let lyrics: Lyrics
    let layout: LyricsLayout

    private var wordMode: Bool { lyrics.hasWordTiming && settings.syncMode == .word }

    var body: some View {
        let rows = model.rows
        let active = model.activeRow
        let first = max(active, 0)
        let shown = [first, first + 1].filter { rows.indices.contains($0) }
        let gap = layout.fontSize * 0.7
        GeometryReader { geo in
            let usable = max(geo.size.height - layout.topInset - layout.bottomInset, 1)
            let place = (usable - gap) / 2
            // Absolute places (no stack layout): a line moving between them travels in one straight glide,
            // and lines fading in or out never push anything around.
            ZStack(alignment: .top) {
                ForEach(shown, id: \.self) { index in
                    let onTop = index == first
                    // Shrink / grow around the text itself (its edge facing the other line, its own side).
                    let lead = settings.alignment == .leading && !lyrics.hasDuet
                    let anchor: UnitPoint = onTop ? (lead ? .bottomLeading : .bottom) : (lead ? .topLeading : .top)
                    rowView(rows[index], index: index, active: active, room: CGSize(width: geo.size.width - layout.horizontalPadding * 2, height: place))
                        .frame(maxWidth: .infinity)
                        // Top place grows upwards from the middle, bottom place downwards: wrapping never shifts the other line.
                        .frame(height: place, alignment: onTop ? .bottom : .top)
                        .offset(y: onTop ? 0 : place + gap)
                        // Only the continuing line moves. The finished line fades out quickly and shrinks a little,
                        // right where it is; the new line grows in from the middle once the move has settled.
                        // Works both ways: stepping back (↑) runs the same motion in reverse.
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: anchor))
                                .animation(.easeOut(duration: 0.5).delay(0.55)),
                            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: anchor))
                                .animation(.easeOut(duration: 0.14))))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.top, layout.topInset)
            .padding(.bottom, layout.bottomInset)
            // The move starts just after the old line is gone, and settles with a long, soft ease-out.
            .animation(windowState.isResizing ? nil : .timingCurve(0.35, 0, 0.1, 1, duration: 0.65).delay(0.08), value: first)
        }
    }

    /// A long line gets smaller until it fits into its place, so nothing is cut off in a small widget. The others keep their size.
    /// Both places are equally high, so a line doesn't change its size when it moves up.
    private func fittingSize(_ line: LyricLine, in room: CGSize) -> CGFloat {
        #if os(macOS)
        let width = room.width - (lyrics.hasDuet ? layout.fontSize * 2 : 0), height = room.height - 10 // clear of the progress line
        guard width > 20, height > 10 else { return layout.fontSize }
        func tall(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight, spacing: CGFloat) -> CGFloat {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = spacing
            return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .paragraphStyle: style])
                .boundingRect(with: CGSize(width: width * 0.98, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        }
        var size = layout.fontSize
        while size > 11 {
            var needed = tall(line.text, size, .bold, spacing: size * 0.06)
            if let background = line.background { needed += size * 0.16 + tall(background, size * 0.6, .semibold, spacing: 0) }
            if needed <= height { break }
            size *= 0.95
        }
        return max(size, min(layout.fontSize, 11))
        #else
        return layout.fontSize
        #endif
    }

    @ViewBuilder
    private func rowView(_ row: LyricsRow, index: Int, active: Int, room: CGSize) -> some View {
        let isActive = index == active
        switch row {
        case .line(let line):
            LyricLineView(line: line, isActive: isActive, wordMode: wordMode, fontSize: fittingSize(line, in: room),
                          alignment: lineAlignment(line, lyrics: lyrics, settings: settings), textShadow: layout.textShadow,
                          duetInset: lyrics.hasDuet ? layout.fontSize * 2 : 0)
                // The waiting line is readable but clearly next; brighter during a break so you can get ready.
                .fading(windowState.isResizing) { $0.opacity(isActive ? 1 : (model.activeRowIsGap ? 0.7 : 0.45)) }
                .animation(windowState.isResizing ? nil : .easeOut(duration: 0.25), value: isActive)
                .contentShape(Rectangle())
                .onTapGesture { model.seek(toLine: line.id) }
        case .gap(_, let start, let end):
            GapView(start: start, end: end, isActive: isActive, fontSize: layout.fontSize, alignment: settings.alignment)
                .opacity(isActive ? 1 : 0.4)
        }
    }
}

private struct ScrollTarget: Equatable {
    let row: Int
    let following: Bool
}

// MARK: - Line

struct LyricLineView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var windowState: WindowState
    let line: LyricLine
    let isActive: Bool
    let wordMode: Bool
    let fontSize: CGFloat
    let alignment: HorizontalAlignment
    let textShadow: Double
    /// Duets: lines keep away from the other singer's side, so left / right reads at a glance.
    var duetInset: CGFloat = 0

    private var frameAlignment: Alignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
    }

    private var textAlignment: TextAlignment {
        switch alignment {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
    }

    var body: some View {
        // Always the same view structure (the timeline just pauses when the line isn't being sung):
        // a line that becomes active keeps its identity, so it can move smoothly instead of being swapped.
        let sweeping = isActive && wordMode && line.hasWords
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !sweeping || !model.isPlaying || !windowState.isVisible)) { context in
            content(time: sweeping ? model.lyricsTime(at: context.date) : nil)
        }
        .padding(alignment == .trailing ? .leading : .trailing, alignment == .center ? 0 : duetInset)
        .frame(maxWidth: .infinity, alignment: frameAlignment)
        .modifier(TextShadow(opacity: textShadow, radius: fontSize * 0.25))
    }

    @ViewBuilder
    private func content(time: Double?) -> some View {
        VStack(alignment: alignment, spacing: fontSize * 0.16) {
            Text(time.map { Self.sung(line.words, time: $0) } ?? Self.plain(line.text, opacity: 1))
            .font(.system(size: fontSize, weight: .bold))
            .multilineTextAlignment(textAlignment)
            .lineSpacing(fontSize * 0.06)
            .fixedSize(horizontal: false, vertical: true)
            if let background = line.background {
                Text(time.flatMap { line.backgroundWords.isEmpty ? nil : Self.sung(line.backgroundWords, time: $0, dim: 0.25, lit: 0.85) }
                     ?? Self.plain(background, opacity: 0.75))
                .font(.system(size: fontSize * 0.6, weight: .semibold))
                .multilineTextAlignment(textAlignment)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func plain(_ text: String, opacity: Double) -> AttributedString {
        var result = AttributedString(text)
        result.foregroundColor = Color.white.opacity(opacity)
        return result
    }

    /// Soft sweep through each syllable: every character fades in over a short,
    /// overlapping window, so the light flows smoothly across the word.
    static func sung(_ words: [LyricWord], time: Double, dim: Double = 0.3, lit: Double = 1) -> AttributedString {
        var result = AttributedString()
        for word in words {
            let chars = Array(word.text)
            let letters = max(chars.filter { !$0.isWhitespace }.count, 1)
            let duration = max(word.end - word.start, 0.06)
            let step = duration / Double(letters)
            let fade = max(step * 2.2, 0.08)
            var index = 0
            var run = ""
            var runOpacity = -1.0
            func flush() {
                guard !run.isEmpty else { return }
                var piece = AttributedString(run)
                piece.foregroundColor = Color.white.opacity(runOpacity)
                result += piece
                run = ""
            }
            for char in chars {
                let startAt = word.start + step * Double(index)
                if !char.isWhitespace { index += 1 }
                let x = min(max((time - startAt) / fade, 0), 1)
                let eased = x * x * (3 - 2 * x)
                // Quantise so neighbouring characters share runs (fewer attribute runs to lay out).
                let opacity = ((dim + (lit - dim) * eased) * 40).rounded() / 40
                if opacity != runOpacity { flush(); runOpacity = opacity }
                run.append(char)
            }
            flush()
        }
        return result
    }
}

private extension View {
    /// While the window changes its size, brightness and blur still change softly, but no place is animated with them.
    func fading(_ resizing: Bool, @ViewBuilder _ look: (PlaceholderContentView<Self>) -> some View) -> some View {
        transaction({ if resizing { $0.animation = .easeOut(duration: 0.3) } }, body: look)
    }
}

/// Hovering a line brightens it (and shows a hand) so a click-to-jump is obvious.
private struct LineHover: ViewModifier {
    @EnvironmentObject private var windowState: WindowState
    let baseOpacity: Double
    let isActive: Bool
    let enabled: Bool
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .fading(windowState.isResizing) { $0.opacity(enabled && hovering && !isActive ? min(baseOpacity + 0.35, 0.85) : baseOpacity) }
            .contentShape(Rectangle())
            .onHover { inside in
                guard enabled else { return }
                withAnimation(.easeOut(duration: 0.15)) { hovering = inside }
                #if os(macOS)
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                #endif
            }
    }
}

private struct TextShadow: ViewModifier {
    let opacity: Double
    let radius: CGFloat
    func body(content: Content) -> some View {
        // Always the same structure: an `if` would replace the line when the shadow comes or goes, and karaoke would fade it out and in.
        content.shadow(color: .black.opacity(opacity), radius: opacity > 0.01 ? radius : 0)
    }
}

// MARK: - Instrumental gap

struct GapView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var windowState: WindowState
    let start: Double
    let end: Double
    let isActive: Bool
    let fontSize: CGFloat
    let alignment: LyricsAlignment

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isActive || !model.isPlaying || !windowState.isVisible)) { context in
            let time = model.lyricsTime(at: context.date)
            let length = max(end - start, 0.1)
            let progress = isActive ? min(max((time - start) / length, 0), 1) : 0
            let remaining = end - time
            // Last ~1.2 s: the dots gather and fade, so you can see the singing is about to start.
            let outro = isActive ? min(max(1 - remaining / 1.2, 0), 1) : 0
            let breathe = isActive && outro == 0 ? (sin(context.date.timeIntervalSinceReferenceDate * 2.4) + 1) / 2 : 0
            HStack(spacing: fontSize * 0.32 * (1 - 0.45 * outro)) {
                ForEach(0..<3) { i in
                    // Each dot fills smoothly over its third of the break.
                    let lit = min(max(progress * 3 - Double(i), 0), 1)
                    Circle()
                        .fill(.white.opacity(0.28 + 0.72 * lit))
                        .frame(width: fontSize * 0.34, height: fontSize * 0.34)
                }
            }
            .scaleEffect((1 + 0.08 * breathe) * (1 - 0.25 * outro))
            .opacity(1 - 0.7 * outro)
            .padding(.vertical, fontSize * 0.2)
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
        }
    }
}

// MARK: - Plain lyrics (unsynced source, or "Not Synced" mode)

/// Same type, spacing and breaks as the synced view, just everything bright and nothing moving by itself.
/// ↑ / ↓ (or the shortcuts) move the list one line at a time.
struct PlainLyricsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: Settings
    let lyrics: Lyrics
    let layout: LyricsLayout
    /// The source has no timing at all (as opposed to the user turning syncing off).
    let unsyncedSource: Bool

    @State private var positions = RowPositions()
    /// The line you stepped to with ↑ / ↓ (or tapped): bright, the rest step back. Tap elsewhere to clear.
    @State private var focused: Int?

    private enum Item { case line(LyricLine), dots, space }

    private var items: [Item] {
        if lyrics.isSynced {
            return model.rows.map { row in
                if case .line(let line) = row { return .line(line) }
                return .dots
            }
        }
        var lines: [Item] = []
        var id = 0
        for entry in PlainEntry.build(lyrics) {
            switch entry {
            case .line(let text, let background, let voice):
                lines.append(.line(LyricLine(id: id, start: 0, end: 0, text: text, voice: voice, background: background)))
                id += 1
            case .spacer: lines.append(.space)
            }
        }
        return lines
    }

    var body: some View {
        let items = items
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: layout.fontSize * 0.62) {
                        if unsyncedSource {
                            Text("Not synced")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.4))
                                .frame(maxWidth: .infinity, alignment: settings.alignment == .center ? .center : .leading)
                        }
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            itemView(item)
                                .opacity(focused == nil || focused == index ? 1 : 0.32)
                                .animation(.easeInOut(duration: 0.3), value: focused)
                                .onTapGesture {
                                    guard case .line = item else { focused = nil; return }
                                    focused = focused == index ? nil : index
                                }
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("plainViewport")) } action: { positions.frames[index] = $0 }
                                .id(index)
                        }
                        // Room to bring the last lines up to the top.
                        Color.clear.frame(height: geo.size.height * 0.5)
                    }
                    .padding(.horizontal, layout.horizontalPadding)
                    .padding(.top, layout.topInset + layout.fontSize * 0.5)
                    // Tapping outside the lines: back to everything bright.
                    .contentShape(Rectangle())
                    .onTapGesture { focused = nil }
                }
                .coordinateSpace(name: "plainViewport")
                .onChange(of: model.lineStep) { _, step in
                    guard let step else { return }
                    move(by: step.delta, items: items, proxy: proxy, height: geo.size.height)
                }
            }
        }
        .mask(EdgeFadeMask(topClear: layout.topInset, topFade: layout.fontSize * 2, bottomClear: layout.bottomInset, bottomFade: layout.fontSize * 2.4))
    }

    @ViewBuilder
    private func itemView(_ item: Item) -> some View {
        switch item {
        case .line(let line):
            LyricLineView(line: line, isActive: false, wordMode: false, fontSize: layout.fontSize,
                          alignment: lineAlignment(line, lyrics: lyrics, settings: settings), textShadow: layout.textShadow,
                          duetInset: lyrics.hasDuet ? layout.fontSize * 2.4 : 0)
        case .dots:
            StaticDots(fontSize: layout.fontSize, alignment: settings.alignment)
        case .space:
            Color.clear.frame(height: layout.fontSize * 0.3)
        }
    }

    /// ↑ / ↓: the first press picks the first line you can see, then each press moves one line.
    /// The chosen line turns bright and glides to the reading line; everything else steps back.
    private func move(by delta: Int, items: [Item], proxy: ScrollViewProxy, height: CGFloat) {
        let lineIndices = items.indices.filter { if case .line = items[$0] { return true }; return false }
        guard !lineIndices.isEmpty else { return }
        let target: Int
        if let focused, let position = lineIndices.firstIndex(of: focused) {
            target = lineIndices[min(max(position + delta, 0), lineIndices.count - 1)]
        } else {
            let top = layout.topInset + layout.fontSize * 0.5
            target = lineIndices.first { (positions.frames[$0]?.minY ?? -.infinity) >= top - 4 } ?? lineIndices[0]
        }
        let usable = max(height - layout.topInset - layout.bottomInset, 1)
        let reading = (layout.topInset + usable * 0.42) / max(height, 1)
        withAnimation(.easeInOut(duration: 0.3)) { focused = target }
        withAnimation(.spring(response: 0.6, dampingFraction: 1)) {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: reading))
        }
    }
}

/// The instrumental-break dots, at rest.
struct StaticDots: View {
    let fontSize: CGFloat
    let alignment: LyricsAlignment

    var body: some View {
        HStack(spacing: fontSize * 0.32) {
            ForEach(0..<3) { _ in
                Circle().fill(.white.opacity(0.45)).frame(width: fontSize * 0.34, height: fontSize * 0.34)
            }
        }
        .padding(.vertical, fontSize * 0.2)
        .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
    }
}

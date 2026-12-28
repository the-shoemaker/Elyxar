import SwiftUI

/// Thin, modern slider: capsule track, white fill, knob on hover/drag.
struct ElyxarSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var trackHeight: CGFloat = 4
    var showsKnob: Bool = true
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? CGFloat((min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span) : 0
            let active = hovering || dragging
            let height = active ? trackHeight + 2 : trackHeight
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12)).frame(height: height)
                Capsule().fill(.white.opacity(active ? 1 : 0.85)).frame(width: max(height, geo.size.width * fraction), height: height)
                if showsKnob {
                    // Grows in place at the playhead (scale before moving), with a little overshoot.
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .frame(width: 12, height: 12)
                        .scaleEffect(active ? 1 : 0.01)
                        .opacity(active ? 1 : 0)
                        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: active)
                        .offset(x: geo.size.width * fraction - 6)
                }
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !dragging { dragging = true; onEditingChanged(true) }
                    let f = min(max(drag.location.x / max(geo.size.width, 1), 0), 1)
                    value = range.lowerBound + Double(f) * span
                }
                .onEnded { _ in dragging = false; onEditingChanged(false) })
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: active)
        }
        .frame(height: 16)
    }
}

/// "+0.30 s", the way your region writes numbers.
enum Seconds {
    static func text(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).sign(strategy: .always())) + " s"
    }
}

/// Round icon button used in the header and transport.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = 13
    var active = false
    let help: LocalizedStringResource
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.white.opacity(hovering ? 0.95 : 0.6))
                .frame(width: size * 2.2, height: size * 2.2)
                .background(Circle().fill(.white.opacity(active ? 0.22 : (hovering ? 0.12 : 0))))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text(help))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Pill-shaped text button.
struct PillButton: View {
    let title: LocalizedStringResource
    var symbol: String?
    var prominent = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.9))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(prominent ? Color.white.opacity(hovering ? 1 : 0.92) : Color(white: hovering ? 0.24 : 0.17)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Compact segmented control.
struct Segmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var disabled: Set<Value> = []

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                let selected = option.0 == selection
                let isDisabled = disabled.contains(option.0)
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? Color.black : Color.white.opacity(isDisabled ? 0.3 : 0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? Color.white.opacity(0.92) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isDisabled)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.08)))
    }
}

#if os(macOS)
/// Toggle row with an SF Symbol.
struct OptionToggle: View {
    let title: LocalizedStringResource
    let symbol: String
    @Binding var isOn: Bool
    var shortcut: HotKeyAction?
    @ObservedObject private var hotkeys = HotKeyCenter.shared

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 18)
                    .foregroundStyle(.white.opacity(0.7))
                Text(title).font(.system(size: 13))
                Spacer(minLength: 4)
                if let shortcut, let key = hotkeys.shortcuts[shortcut] {
                    Text(key.display).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.35))
                }
            }
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(.white.opacity(0.85))
    }
}

#endif

struct SectionLabel: View {
    let title: LocalizedStringResource
    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

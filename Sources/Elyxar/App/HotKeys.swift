import AppKit
import Carbon.HIToolbox
import SwiftUI

enum HotKeyAction: String, CaseIterable, Identifiable {
    case togglePin, toggleClickThrough, toggleWidget, playPause, resync, timing, previousLine, nextLine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .togglePin: "Pin on Top"
        case .toggleClickThrough: "Click-Through"
        case .toggleWidget: "Widget Mode"
        case .playPause: "Play / Pause"
        case .resync: "Resync Lyrics"
        case .timing: "Show Timing Control"
        case .previousLine: "Previous Line"
        case .nextLine: "Next Line"
        }
    }
    var symbol: String {
        switch self {
        case .togglePin: "pin"
        case .toggleClickThrough: "cursorarrow.slash"
        case .toggleWidget: "rectangle.inset.topleft.filled"
        case .playPause: "playpause"
        case .resync: "arrow.triangle.2.circlepath"
        case .timing: "plusminus"
        case .previousLine: "arrow.up"
        case .nextLine: "arrow.down"
        }
    }
    /// Toggles that can switch back by themselves ("hold for 5 seconds"), and the timing control's display time.
    var supportsDuration: Bool { [.togglePin, .toggleClickThrough, .toggleWidget, .timing].contains(self) }

    /// Seconds before the toggle switches back (0 = stays). For the timing control: how long it shows.
    var duration: Double {
        get {
            let stored = UserDefaults.standard.object(forKey: "hotkeyDuration." + rawValue) as? Double
            return stored ?? (self == .timing ? 3 : 0)
        }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "hotkeyDuration." + rawValue) }
    }

    var defaultShortcut: Shortcut? {
        let mods = UInt32(controlKey | optionKey | cmdKey)
        switch self {
        case .togglePin: return Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: mods)
        case .toggleClickThrough: return Shortcut(keyCode: UInt32(kVK_ANSI_C), modifiers: mods)
        case .toggleWidget: return Shortcut(keyCode: UInt32(kVK_ANSI_W), modifiers: mods)
        case .playPause, .resync, .timing, .previousLine, .nextLine: return nil
        }
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32 // Carbon modifier flags

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    static func modifierSymbols(_ modifiers: UInt32) -> String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static func keyName(_ code: UInt32) -> String {
        let special: [Int: String] = [kVK_Space: "Space", kVK_Return: "↩", kVK_Escape: "Esc", kVK_Delete: "⌫", kVK_Tab: "⇥",
                                      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                                      kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
                                      kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
        if let name = special[Int(code)] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

@MainActor
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()

    /// Pending "switch back" timers for temporary toggles.
    private var reverts: [HotKeyAction: DispatchWorkItem] = [:]

    /// Runs a toggle; with a duration set, it switches back on its own. Pressing again switches back right away.
    func toggleTemporarily(_ action: HotKeyAction, toggle: @escaping () -> Void) {
        if let pending = reverts.removeValue(forKey: action) {
            pending.cancel()
            toggle() // back to how it was
            return
        }
        toggle()
        let seconds = action.duration
        guard seconds > 0 else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.reverts[action] = nil
            toggle()
        }
        reverts[action] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func setDuration(_ seconds: Double, for action: HotKeyAction) {
        objectWillChange.send()
        action.duration = seconds
    }

    @Published private(set) var shortcuts: [HotKeyAction: Shortcut] = [:]
    var handler: ((HotKeyAction) -> Void)?

    private var refs: [HotKeyAction: EventHotKeyRef] = [:]
    private var eventHandler: EventHandlerRef?

    private init() {
        for action in HotKeyAction.allCases {
            if let data = UserDefaults.standard.data(forKey: "hotkey." + action.rawValue) {
                if let shortcut = try? JSONDecoder().decode(Shortcut?.self, from: data) { shortcuts[action] = shortcut }
            } else if let shortcut = action.defaultShortcut {
                shortcuts[action] = shortcut
            }
        }
    }

    func install() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let index = Int(id.id)
            DispatchQueue.main.async {
                guard HotKeyAction.allCases.indices.contains(index) else { return }
                HotKeyCenter.shared.handler?(HotKeyAction.allCases[index])
            }
            return noErr
        }, 1, &spec, nil, &eventHandler)
        registerAll()
    }

    /// Actions whose shortcut macOS refused (already taken by the system or another app).
    @Published private(set) var unavailable: Set<HotKeyAction> = []

    private func registerAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        var failed: Set<HotKeyAction> = []
        defer { unavailable = failed }
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let shortcut = shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x454C5958), id: UInt32(index)) // 'ELYX'
            if RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs[action] = ref
            } else {
                failed.insert(action)
            }
        }
    }

    /// The other action already using `shortcut`, if any.
    func owner(of shortcut: Shortcut, except action: HotKeyAction) -> HotKeyAction? {
        shortcuts.first { $0.key != action && $0.value == shortcut }?.key
    }

    func set(_ shortcut: Shortcut?, for action: HotKeyAction) {
        // One shortcut, one action: taking it moves it here.
        if let shortcut, let other = owner(of: shortcut, except: action) {
            shortcuts[other] = nil
            if let data = try? JSONEncoder().encode(Shortcut?.none) { UserDefaults.standard.set(data, forKey: "hotkey." + other.rawValue) }
        }
        shortcuts[action] = shortcut
        if let data = try? JSONEncoder().encode(shortcut) { UserDefaults.standard.set(data, forKey: "hotkey." + action.rawValue) }
        registerAll()
    }

    /// Temporarily disable while recording a new shortcut.
    func suspend() { for ref in refs.values { UnregisterEventHotKey(ref) }; refs.removeAll() }
    func resume() { registerAll() }
}

/// Click to record: hold modifiers and press a key, then Return to save or Esc to cancel.
/// Hover shows an × to remove the shortcut.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @ObservedObject private var center = HotKeyCenter.shared
    @State private var recording = false
    @State private var pending: Shortcut?
    @State private var liveModifiers: UInt32 = 0
    @State private var hint: String?
    @State private var hovering = false
    @State private var monitor: Any?

    private var current: Shortcut? { center.shortcuts[action] }

    var body: some View {
        HStack(spacing: 8) {
            if let hint {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.primary.opacity(0.5))
                    .lineLimit(1)
                    .fixedSize()
                    .transition(.opacity)
            }
            Button { recording ? cancel() : begin() } label: {
                HStack(spacing: 4) {
                    Text(label)
                    if taken { Image(systemName: "exclamationmark.triangle").accessibilityLabel("Used by another app") }
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(labelColor)
                .frame(minWidth: 104)
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(recording ? 0.14 : 0.07)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(recording ? Color.primary.opacity(0.5) : .clear, lineWidth: 1))
                .contentTransition(.opacity)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) {
                // Remove (only on hover, only when there is something to remove).
                if hovering && !recording && current != nil {
                    Button { center.set(nil, for: action) } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color.primary.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 5)
                    .help("Remove shortcut")
                    .transition(.opacity)
                }
            }
        }
        .onHover { hovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: hovering)
        .animation(.easeInOut(duration: 0.15), value: label)
        .animation(.easeInOut(duration: 0.2), value: hint)
        .onDisappear { cancel() }
    }

    /// macOS or another app already has it, so it does nothing here.
    private var taken: Bool { !recording && current != nil && center.unavailable.contains(action) }

    private var label: String {
        if recording {
            if let pending { return pending.display }
            let mods = Shortcut.modifierSymbols(liveModifiers)
            return mods.isEmpty ? "Type shortcut…" : mods + "…"
        }
        return current?.display ?? "None"
    }

    private var labelColor: Color {
        if recording { return pending == nil ? Color.primary.opacity(0.6) : .primary }
        return current == nil ? Color.primary.opacity(0.4) : Color.primary.opacity(0.9)
    }

    private func begin() {
        recording = true
        pending = nil
        liveModifiers = 0
        hint = "↩ save · esc cancel"
        center.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { event in
            switch event.type {
            case .flagsChanged:
                liveModifiers = Shortcut.carbonModifiers(event.modifierFlags)
                return nil
            case .leftMouseDown:
                // Clicking anywhere else cancels.
                DispatchQueue.main.async { if recording { cancel() } }
                return event
            default:
                break
            }
            let code = UInt32(event.keyCode)
            let mods = Shortcut.carbonModifiers(event.modifierFlags)
            if mods == 0 && code == UInt32(kVK_Escape) { cancel(); return nil }
            if mods == 0 && (code == UInt32(kVK_Return) || code == UInt32(kVK_ANSI_KeypadEnter)) { save(); return nil }
            let isFunctionKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                 kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19].contains(Int(code))
            guard mods & UInt32(cmdKey | controlKey | optionKey) != 0 || isFunctionKey else {
                hint = "Add ⌘, ⌃ or ⌥"
                NSSound.beep()
                return nil
            }
            let candidate = Shortcut(keyCode: code, modifiers: mods)
            pending = candidate
            if let other = center.owner(of: candidate, except: action) {
                hint = "Used by \(other.title) · ↩ to move it here"
            } else {
                hint = "↩ save · esc cancel"
            }
            return nil
        }
    }

    private func save() {
        if let pending { center.set(pending, for: action) }
        finish()
    }

    private func cancel() { finish() }

    private func finish() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording { center.resume() }
        recording = false
        pending = nil
        liveModifiers = 0
        hint = nil
    }
}

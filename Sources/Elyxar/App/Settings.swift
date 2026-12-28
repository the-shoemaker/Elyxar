import Foundation
import SwiftUI

enum SyncMode: String, CaseIterable, Identifiable {
    case line, word, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .line: String(localized: "By Line")
        case .word: String(localized: "By Word")
        case .off: String(localized: "Not Synced")
        }
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case scroll, karaoke
    var id: String { rawValue }
    var title: String { self == .scroll ? String(localized: "Scroll") : String(localized: "Karaoke") }
}

enum LyricsAlignment: String, CaseIterable, Identifiable {
    case leading, center
    var id: String { rawValue }
    var title: String { self == .leading ? String(localized: "Left") : String(localized: "Centered") }
}

/// All user preferences, persisted in UserDefaults.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var syncMode: SyncMode { didSet { defaults.set(syncMode.rawValue, forKey: "syncMode") } }
    @Published var displayMode: DisplayMode { didSet { defaults.set(displayMode.rawValue, forKey: "displayMode") } }
    @Published var alignment: LyricsAlignment { didSet { defaults.set(alignment.rawValue, forKey: "alignment") } }
    @Published var autoTextSize: Bool { didSet { defaults.set(autoTextSize, forKey: "autoTextSize") } }
    @Published var textSize: Double { didSet { defaults.set(textSize, forKey: "textSize") } }
    @Published var backgroundOpacity: Double { didSet { defaults.set(backgroundOpacity, forKey: "backgroundOpacity") } }
    // Per-mode window behaviour (window mode / widget mode each remember their own).
    @Published var windowOnTop: Bool { didSet { defaults.set(windowOnTop, forKey: "alwaysOnTop") } }
    @Published var widgetOnTop: Bool { didSet { defaults.set(widgetOnTop, forKey: "widgetOnTop") } }
    // Safe to remember: the top strip, buttons and player stay clickable in click-through mode.
    @Published var windowClickThrough: Bool { didSet { defaults.set(windowClickThrough, forKey: "clickThrough") } }
    @Published var widgetClickThrough: Bool { didSet { defaults.set(widgetClickThrough, forKey: "widgetClickThrough") } }
    @Published var windowLightsOnHover: Bool { didSet { defaults.set(windowLightsOnHover, forKey: "trafficLightsOnHover") } }
    @Published var widgetLightsOnHover: Bool { didSet { defaults.set(widgetLightsOnHover, forKey: "widgetLightsOnHover") } }
    @Published var windowShowArtwork: Bool { didSet { defaults.set(windowShowArtwork, forKey: "showArtwork") } }
    @Published var widgetShowArtwork: Bool { didSet { defaults.set(widgetShowArtwork, forKey: "widgetShowArtwork") } }
    @Published var windowShowProgress: Bool { didSet { defaults.set(windowShowProgress, forKey: "showProgress") } }
    @Published var windowButtonsOnHover: Bool { didSet { defaults.set(windowButtonsOnHover, forKey: "buttonsOnHover") } }
    @Published var widgetButtonsOnHover: Bool { didSet { defaults.set(widgetButtonsOnHover, forKey: "widgetButtonsOnHover") } }
    @Published var windowTimingOnHover: Bool { didSet { defaults.set(windowTimingOnHover, forKey: "timingOnHover") } }
    @Published var widgetTimingOnHover: Bool { didSet { defaults.set(widgetTimingOnHover, forKey: "widgetTimingOnHover") } }
    @Published var widgetShowProgress: Bool { didSet { defaults.set(widgetShowProgress, forKey: "widgetShowProgress") } }
    @Published var widgetMode: Bool {
        didSet {
            defaults.set(widgetMode, forKey: "widgetMode")
        }
    }
    @Published var windowShowPlayer: Bool { didSet { defaults.set(windowShowPlayer, forKey: "showPlayer") } }
    @Published var widgetShowPlayer: Bool { didSet { defaults.set(widgetShowPlayer, forKey: "widgetShowPlayer") } }
    @Published var autoSyncListening: Bool { didSet { defaults.set(autoSyncListening, forKey: "autoSyncListening") } }
    @Published var fetchCovers: Bool { didSet { defaults.set(fetchCovers, forKey: "fetchCovers") } }
    @Published var upgradeCovers: Bool { didSet { defaults.set(upgradeCovers, forKey: "upgradeCovers") } }
    @Published var widgetOpacity: Double { didSet { defaults.set(widgetOpacity, forKey: "widgetOpacity") } }
    @Published var backgroundBlur: Double { didSet { defaults.set(backgroundBlur, forKey: "backgroundBlur") } }
    @Published var widgetBlur: Double { didSet { defaults.set(widgetBlur, forKey: "widgetBlur") } }
    @Published var widgetTextSize: Double { didSet { defaults.set(widgetTextSize, forKey: "widgetTextSize") } }
    @Published var widgetAutoTextSize: Bool { didSet { defaults.set(widgetAutoTextSize, forKey: "widgetAutoTextSize") } }


    private init() {
        defaults.register(defaults: [
            "syncMode": SyncMode.word.rawValue,
            "displayMode": DisplayMode.scroll.rawValue,
            "alignment": LyricsAlignment.center.rawValue,
            "autoTextSize": true,
            "textSize": 34.0,
            "backgroundOpacity": 1.0,
            "alwaysOnTop": false,
            "widgetOnTop": true,
            "widgetLightsOnHover": true,
            "widgetShowArtwork": true,
            "showProgress": true,
            "timingOnHover": true,
            "buttonsOnHover": false,
            "widgetButtonsOnHover": true,
            "widgetTimingOnHover": true,
            "widgetShowProgress": true,
            "widgetMode": false,
            "showPlayer": true,
            "widgetShowPlayer": true,
            "trafficLightsOnHover": true,
            "showArtwork": true,
            "autoSyncListening": false,
            "fetchCovers": true,
            "upgradeCovers": true,
            "widgetOpacity": 0.45,
            "backgroundBlur": 0.0,
            "widgetBlur": 0.35,
            "widgetTextSize": 24.0,
            "widgetAutoTextSize": true,
        ])
        syncMode = SyncMode(rawValue: defaults.string(forKey: "syncMode") ?? "") ?? .word
        displayMode = DisplayMode(rawValue: defaults.string(forKey: "displayMode") ?? "") ?? .scroll
        alignment = LyricsAlignment(rawValue: defaults.string(forKey: "alignment") ?? "") ?? .center
        autoTextSize = defaults.bool(forKey: "autoTextSize")
        textSize = defaults.double(forKey: "textSize")
        backgroundOpacity = defaults.double(forKey: "backgroundOpacity")
        windowOnTop = defaults.bool(forKey: "alwaysOnTop")
        windowClickThrough = defaults.bool(forKey: "clickThrough")
        widgetClickThrough = defaults.bool(forKey: "widgetClickThrough")
        widgetOnTop = defaults.bool(forKey: "widgetOnTop")
        windowLightsOnHover = defaults.bool(forKey: "trafficLightsOnHover")
        widgetLightsOnHover = defaults.bool(forKey: "widgetLightsOnHover")
        windowShowArtwork = defaults.bool(forKey: "showArtwork")
        widgetShowArtwork = defaults.bool(forKey: "widgetShowArtwork")
        windowShowProgress = defaults.bool(forKey: "showProgress")
        windowTimingOnHover = defaults.bool(forKey: "timingOnHover")
        windowButtonsOnHover = defaults.bool(forKey: "buttonsOnHover")
        widgetButtonsOnHover = defaults.bool(forKey: "widgetButtonsOnHover")
        widgetTimingOnHover = defaults.bool(forKey: "widgetTimingOnHover")
        widgetShowProgress = defaults.bool(forKey: "widgetShowProgress")
        widgetMode = defaults.bool(forKey: "widgetMode")
        windowShowPlayer = defaults.bool(forKey: "showPlayer")
        widgetShowPlayer = defaults.bool(forKey: "widgetShowPlayer")
        autoSyncListening = defaults.bool(forKey: "autoSyncListening")
        fetchCovers = defaults.bool(forKey: "fetchCovers")
        upgradeCovers = defaults.bool(forKey: "upgradeCovers")
        widgetOpacity = defaults.double(forKey: "widgetOpacity")
        backgroundBlur = defaults.double(forKey: "backgroundBlur")
        widgetBlur = defaults.double(forKey: "widgetBlur")
        widgetTextSize = defaults.double(forKey: "widgetTextSize")
        widgetAutoTextSize = defaults.bool(forKey: "widgetAutoTextSize")
    }

    /// "Not Synced": the lyrics read as a plain list (no highlighting, no following).
    var syncOff: Bool { syncMode == .off }

    /// Effective background opacity (widget mode has its own).
    /// Every mode remembers its own look: switching back restores what you had there.
    var effectiveBackgroundOpacity: Double {
        get { widgetMode ? widgetOpacity : backgroundOpacity }
        set { if widgetMode { widgetOpacity = newValue } else { backgroundOpacity = newValue } }
    }
    var effectiveBlur: Double {
        get { widgetMode ? widgetBlur : backgroundBlur }
        set { if widgetMode { widgetBlur = newValue } else { backgroundBlur = newValue } }
    }
    var effectiveTextSize: Double {
        get { widgetMode ? widgetTextSize : textSize }
        set { if widgetMode { widgetTextSize = newValue } else { textSize = newValue } }
    }
    var effectiveAutoTextSize: Bool {
        get { widgetMode ? widgetAutoTextSize : autoTextSize }
        set { if widgetMode { widgetAutoTextSize = newValue } else { autoTextSize = newValue } }
    }
    var alwaysOnTop: Bool {
        get { widgetMode ? widgetOnTop : windowOnTop }
        set { if widgetMode { widgetOnTop = newValue } else { windowOnTop = newValue } }
    }
    var clickThrough: Bool {
        get { widgetMode ? widgetClickThrough : windowClickThrough }
        set { if widgetMode { widgetClickThrough = newValue } else { windowClickThrough = newValue } }
    }
    var trafficLightsOnHover: Bool {
        get { widgetMode ? widgetLightsOnHover : windowLightsOnHover }
        set { if widgetMode { widgetLightsOnHover = newValue } else { windowLightsOnHover = newValue } }
    }
    var showArtwork: Bool {
        get { widgetMode ? widgetShowArtwork : windowShowArtwork }
        set { if widgetMode { widgetShowArtwork = newValue } else { windowShowArtwork = newValue } }
    }
    /// Pin + options buttons only while hovering the window.
    var buttonsOnHover: Bool {
        get { widgetMode ? widgetButtonsOnHover : windowButtonsOnHover }
        set { if widgetMode { widgetButtonsOnHover = newValue } else { windowButtonsOnHover = newValue } }
    }
    /// The quick − / + timing control next to the top buttons while hovering.
    var timingOnHover: Bool {
        get { widgetMode ? widgetTimingOnHover : windowTimingOnHover }
        set { if widgetMode { widgetTimingOnHover = newValue } else { windowTimingOnHover = newValue } }
    }
    /// Thin progress line while the player isn't shown.
    var showProgress: Bool {
        get { widgetMode ? widgetShowProgress : windowShowProgress }
        set { if widgetMode { widgetShowProgress = newValue } else { windowShowProgress = newValue } }
    }
    /// Player card on hover (narrow / widget) or the side panel (wide windows).
    var showPlayer: Bool {
        get { widgetMode ? widgetShowPlayer : windowShowPlayer }
        set { if widgetMode { widgetShowPlayer = newValue } else { windowShowPlayer = newValue } }
    }
}

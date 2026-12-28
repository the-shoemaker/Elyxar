import SwiftUI

/// Everything the search in the settings leads to, in the order of the pages. A new setting gets a line here too, with
/// other words people would type in English and German. `spot` is the name its row has with `.partSpot`.
@MainActor @PartEntries
func settingsEntries() -> [PartEntry] {
    PartEntry("General", page: "general", also: "app settings, preferences, options, Allgemeines, Einstellungen, Optionen")
    PartEntry("Open at Login", page: "general", also: "start at login, autostart, launch at startup, start automatically, login items, boot, Autostart, automatisch starten, Anmeldung, Mac einschalten", spot: "login")
    PartEntry("Show Welcome Again", page: "general", also: "welcome screen, onboarding, introduction, first start, setup, tutorial, Willkommen, Einführung, erster Start, Einrichtung", spot: "welcome")

    PartEntry("Lyrics", page: "lyrics", also: "words, text, songs, Lyrics, Liedtext, Text, Songs")
    PartEntry("Sync", page: "lyrics", also: "by line, by word, not synced, unsynced, plain, word by word, timing, Sync, synchron, zeilenweise, wortweise, Wort für Wort, ohne Timing", spot: "sync")
    PartEntry("Display", page: "lyrics", also: "scroll, karaoke, sing along, mode, Scrollen, mitsingen, Modus, Ansicht", spot: "display")
    PartEntry("Alignment", page: "lyrics", also: "left, centered, center, middle, duet, position, links, zentriert, Mitte, Duett", spot: "alignment")
    PartEntry("Listen & Sync New Songs", page: "lyrics", section: "Timing",
              also: "microphone, listen, automatic timing, out of sync, too early, too late, delay, offset, align, Mikrofon, zuhören, automatisch, zu früh, zu spät, Verzögerung, versetzt", spot: "listen")

    PartEntry("Appearance", page: "appearance", also: "look, design, theme, style, dark mode, light mode, colors, colours, Aussehen, Design, Stil, dunkel, hell, Farben")
    PartEntry("Window", page: "appearance", also: "lyrics window, big, normal mode, Songtextfenster, gross, normal", spot: "look", sheet: { edit(widget: false) })
    PartEntry("Widget", page: "appearance", also: "small, mini, floating, corner, compact, picture in picture, klein, schwebend, Ecke, kompakt, Bild in Bild", spot: "look", sheet: { edit(widget: true) })
    PartEntry("Switch Between Window and Widget", page: "appearance", also: "widget mode, change mode, in use, Widget-Modus, umschalten, in Gebrauch", spot: "in use")
    PartEntry("Darkness", page: "appearance", section: "Background", also: "opacity, transparency, transparent, see through, translucent, background, dark, brightness, Deckkraft, Transparenz, durchsichtig, Hintergrund, dunkel, Helligkeit", spot: "darkness")
    PartEntry("Blur", page: "appearance", section: "Background", also: "background, glass, frosted, transparency, Hintergrund, Glas, Milchglas, verschwommen, Transparenz", spot: "blur")
    PartEntry("Automatic Size", page: "appearance", section: "Text", also: "auto text size, fit text, font size, automatische Schriftgrösse, Text anpassen", spot: "automatic size")
    PartEntry("Text Size", page: "appearance", section: "Text", also: "font size, bigger, smaller, larger, zoom, letters, Schriftgrösse, grösser, kleiner, Schrift, Buchstaben", spot: "size")
    PartEntry("Artwork", page: "appearance", section: "Show", also: "cover, album art, picture, image, hide cover, Cover, Albumbild, Bild, Cover ausblenden", spot: "artwork")
    PartEntry("Player", page: "appearance", section: "Show", also: "playback controls, play, pause, skip, buttons, Wiedergabe, abspielen, Pause, überspringen, Tasten", spot: "player")
    PartEntry("Progress Line", page: "appearance", section: "Show", also: "bar, progress bar, position, time, Balken, Fortschrittsbalken, Position, Zeit", spot: "progress")
    PartEntry("Keep on Top", page: "appearance", section: "Behaviour", also: "always on top, pin, float, in front, above other windows, anheften, immer oben, über anderen Fenstern, zuvorderst", spot: "on top")
    PartEntry("Click-Through", page: "appearance", section: "Behaviour", also: "ignore mouse, ignore clicks, pass through, click through, Maus ignorieren, Klicks ignorieren, durchklicken", spot: "click-through")
    PartEntry("Window Buttons Only on Hover", page: "appearance", section: "Behaviour", also: "traffic lights, close, minimize, hide buttons, red yellow green, Ampel, schliessen, minimieren, Knöpfe ausblenden, rot gelb grün", spot: "window buttons")
    PartEntry("Top Buttons Only on Hover", page: "appearance", section: "Behaviour", also: "options button, hide buttons, toolbar, Optionen, Knöpfe ausblenden, Symbolleiste", spot: "top buttons")
    PartEntry("Timing Control on Hover", page: "appearance", section: "Behaviour", also: "offset, earlier, later, delay, plus minus, früher, später, Verzögerung, Versatz", spot: "timing control")

    PartEntry("Shortcuts", page: "shortcuts", also: "keyboard, hotkeys, hot keys, key combination, keys, Tastatur, Tasten, Tastenkürzel, Tastenkombination")
    for action in HotKeyAction.allCases {
        PartEntry(.ready(action.title), page: "shortcuts",
                  also: "hotkey, change shortcut, global shortcut, Tastenkürzel, Kurzbefehl ändern" + (action.supportsDuration ? ", switch back, seconds, zurückschalten, Sekunden" : ""), spot: "shortcut " + action.rawValue)
    }
    PartEntry("Previous / Next Line", page: "shortcuts", also: "arrow keys, up, down, jump, step, Pfeiltasten, hoch, runter, springen", spot: "arrows")
    PartEntry("Save Lyrics File", page: "shortcuts", also: "export, download, lrc, exportieren, speichern, herunterladen", spot: "save")
    PartEntry("Settings", page: "shortcuts", also: "open settings, comma, Einstellungen öffnen, Komma", spot: "settings")

    PartEntry("Covers", page: "covers", also: "artwork, album art, images, pictures, Albumbilder, Bilder")
    PartEntry("Find Missing Covers Online", page: "covers", also: "download artwork, no cover, album art, itunes, internet, Cover laden, kein Cover, Albumbild, Internet", spot: "missing")
    PartEntry("Replace Low-Quality Covers", page: "covers", also: "blurry, sharp, hd, high quality, resolution, itunes, pixelated, unscharf, scharf, Qualität, Auflösung, verpixelt", spot: "quality")
    PartEntry("Clear Cache", page: "covers", section: "Cache", also: "storage, disk space, delete covers, free up, memory, Speicher, Speicherplatz, Cover löschen, Platz schaffen", spot: "cache")

    PartEntry("Permissions", page: "permissions", also: "privacy, access, allow, security, Rechte, Zugriff, erlauben, Sicherheit")
    for kind in Permissions.Kind.allCases {
        PartEntry(.ready(kind.title), page: "permissions", section: "Listen & Sync",
                  also: kind == .speech ? "voice, words, allow, access, listen & sync, Stimme, Sprache, Wörter, erlauben, Zugriff"
                                        : "sound, microphone, allow, access, listen & sync, Ton, Mikrofon, erlauben, Zugriff", spot: "permission " + kind.rawValue)
    }
    PartEntry("Recheck", page: "permissions", also: "refresh, restart, relaunch, not working, granted, just changed something, neu starten, Neustart, funktioniert nicht, erlaubt", spot: "recheck")

    PartEntry("About", page: "about", also: "app info, build, version, Über, Info, Version")
    if Updater.shared.isAvailable {
        PartEntry("Updates", page: "about", also: "check now, new version, upgrade, last checked, sparkle, jetzt suchen, neue Version, aktualisieren, zuletzt gesucht", spot: "updates")
        PartEntry("Check Automatically", page: "about", section: "Updates", also: "automatic updates, auto update, automatische Updates", spot: "updates.automatic")
        PartEntry("Download and Install Automatically", page: "about", section: "Updates", also: "automatic updates, auto update, automatische Updates", spot: "updates.installs")
    }
    PartEntry("Privacy", page: "about/privacy", also: "data, tracking, analytics, network, what is sent, Daten, Netzwerk, was gesendet wird, Privatsphäre")
    PartEntry("Acknowledgements", page: "about/credits", also: "licenses, licences, open source, credits, lrclib, netease, sparkle, mit, Lizenzen, Danksagung")
    PartEntry("Help and Feedback", page: "about", also: "support, bug, report a problem, contact, issue, Fehler melden, Problem, Kontakt", spot: "support")
    PartEntry("Source Code", page: "about", also: "github, repository, open source", spot: "source")
    PartEntry("Quit Elyxar", page: "about", also: "exit, close app, stop, end, schliessen, Schluss", spot: "quit")
    PartEntry("What’s New", page: "about", also: "release notes, changelog, new features, versions, history, Neuigkeiten, Neuerungen, Versionen", spot: "news")
    PartEntry("All Release Notes", page: "about/releases", also: "changelog, older versions, history, Verlauf, ältere Versionen")
}

@MainActor private func edit(widget: Bool) { UserDefaults.standard.set(widget, forKey: SettingsWindow.editsWidget) }

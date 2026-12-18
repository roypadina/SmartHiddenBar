import Foundation

/// The pure parts of the feedback / usage-data wiring, apart from Lister so the self-check (tests/main.swift) can run them.
enum UsageSettings {
    /// Settings snapshot for the daily usage report: booleans, choices and buckets only. Never app names, bundle ids,
    /// display names, shortcut keys or paths. Every key must also be listed in the relay's config (app-feedback-relay).
    static func snapshot(_ d: UserDefaults, clickModes: [String], launchAtLogin: Bool, accessibility: Bool,
                         screenRecording: Bool) -> [String: String] {
        func flag(_ key: String) -> String { String(d.bool(forKey: key)) }
        func choice(_ key: String, _ allowed: [String], _ fallback: String) -> String {
            let v = d.string(forKey: key) ?? fallback
            return allowed.contains(v) ? v : "other"
        }
        func shortcut(_ key: String) -> String { String(!(d.string(forKey: key) ?? "").isEmpty) }
        let rehide = d.integer(forKey: "autoRehideSeconds")
        var modes = Set(clickModes.map { ["cycle", "toggle", "bar"].contains($0) ? $0 : "other" }).sorted().joined(separator: "+")
        if modes.isEmpty { modes = "none" }  // no screen at tick time
        if modes.count > 16 { modes = "other" }  // the relay takes values of at most 16 characters
        return [
            "itemsHidden": String(d.object(forKey: "hidden") as? Bool ?? true),
            "disabled": flag("disabled"),
            "autoRehide": rehide == 0 ? "never" : rehide < 0 ? "leave" : [5, 10, 30, 60].contains(rehide) ? String(rehide) : "other",
            "hoverReveal": flag("hoverReveal"),
            "clickEmptyBar": flag("clickEmptyBar"),
            "splitApps": choice("splitApps", ["show", "hide"], "show"),
            "newApps": choice("newApps", ["show", "hide"], "show"),
            "clickMode": modes,
            "multiDisplay": String(clickModes.count > 1),
            "iconStyle": choice("iconStyle", ["app", "real"], "app"),
            "iconBarNames": flag("iconBarNames"),
            "iconBarSizeDefault": String((d.object(forKey: "iconBarSize") as? Double ?? 24) == 24),
            "iconBarSize": String(Int(d.object(forKey: "iconBarSize") as? Double ?? 24)),  // slider 16...48
            "alwaysHidden": UsageData.bucket(d.stringArray(forKey: "alwaysHidden")?.count ?? 0),
            "shortcutToggle": shortcut("toggleShortcut"),
            "shortcutBar": shortcut("barShortcut"),
            "shortcutApps": shortcut("appsShortcut"),
            "shortcutSettings": shortcut("settingsShortcut"),
            "shortcutQuit": shortcut("quitShortcut"),
            "accessibility": String(accessibility),
            "screenRecording": String(screenRecording),
            "launchAtLogin": String(launchAtLogin),
        ]
    }

    /// A log line for a bug report: other apps' names and bundle ids (they show what is installed) and paths are hidden.
    static func redact(_ line: String) -> String {
        var s = line
        for (pattern, template) in [
            (#"hide: .+? (can't stay on the bar|kept off the bar by macOS)"#, "hide: <app> $1"),
            (#"\(runs from .*\)$"#, "(runs from <path>, LaunchServices: <path>)"),
            (#"launch: unregistering duplicate .+ from LaunchServices"#, "launch: unregistering duplicate <path> from LaunchServices"),
            (#"launch: running .+, LaunchServices resolves .+$"#, "launch: running <path>, LaunchServices resolves <path>"),
            (#"/(?:Applications|Users|Library|System|Volumes|opt|private)/[^,)]*"#, "<path>"),
            (#"/Users/[^/\s]+"#, "/Users/<user>"),
            (#""[^"]*""#, "<app>"),
        ] { s = s.replacingOccurrences(of: pattern, with: template, options: .regularExpression) }
        return s
    }
}

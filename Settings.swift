import OSLog
import SwiftUI

// MARK: Settings (defaults domain com.roypadina.SmartHiddenBar)

func openPane(_ anchor: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
}

/// Built-in display: cycle (its bar is short, the icon bar holds the overflow); external displays: plain toggle.
func defaultClickMode(_ screen: NSScreen) -> String {
    let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    return CGDisplayIsBuiltin(id) != 0 ? "cycle" : "toggle"
}

/// Third-party menu bar apps seen this launch plus any already always-hidden: (bundle id, name), by name.
func menuBarApps() -> [(id: String, name: String)] {
    var names: [String: String] = [:]
    for e in lister.last { if let b = e.app.bundleIdentifier, !b.hasPrefix("com.apple.") { names[b] = e.app.localizedName ?? b } }
    for b in lister.alwaysHidden where names[b] == nil {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: b) else { continue }  // uninstalled: off the list
        names[b] = FileManager.default.displayName(atPath: url.path)
    }
    return names.map { ($0.key, $0.value) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

struct SettingsView: View {
    @AppStorage("autoRehideSeconds") var rehide = 0
    @AppStorage("iconStyle") var iconStyle = "app"
    @AppStorage("iconBarNames") var names = false
    @AppStorage("iconBarSize") var iconSize = 24.0
    @AppStorage("hoverReveal") var hoverReveal = false
    @AppStorage("clickEmptyBar") var clickEmptyBar = false
    @AppStorage("newApps") var newApps = "show"
    @AppStorage("splitApps") var splitApps = "show"
    @State var axOK = AXIsProcessTrusted()
    @State var screenOK = CGPreflightScreenCaptureAccess()
    @State var clickModes = UserDefaults.standard.dictionary(forKey: "clickModes") as? [String: String] ?? [:]
    @State var always = lister.alwaysHidden
    @State var apps = menuBarApps()
    @State var asked = false  // Screen Recording already requested once from here: the button opens Settings instead
    @State var usageData = UsageData.enabled

    /// First section while Accessibility is missing (nothing hides without it), otherwise between Icon Bar and Always Hidden.
    var permissions: some View {
        Section {
            LabeledContent("Accessibility") {
                HStack {
                    Text(axOK ? "Granted" : "Not granted").foregroundStyle(.secondary)
                    Button("Open System Settings") { openPane("Privacy_Accessibility") }
                }
            }
            LabeledContent("Screen Recording") {
                HStack {
                    Text(screenOK ? "Granted" : "Not granted").foregroundStyle(.secondary)
                    Button(screenOK || asked ? "Open System Settings" : "Request") {
                        if screenOK || asked { openPane("Privacy_ScreenCapture") } else { asked = true; screenOK = CGRequestScreenCaptureAccess() }
                    }
                }
            }
        } header: { Text("Permissions") } footer: {
            Text("Accessibility lets SmartHiddenBar see other apps' menu bar items. Required: without it nothing hides. Screen Recording only shows real menu bar icons in the icon bar. Optional.")
                .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        Form {
            if !axOK { permissions }
            Section {
                LaunchAtLoginToggle()
                Picker("Auto-rehide after", selection: $rehide) {
                    Text("Never").tag(0)
                    ForEach([5, 10, 30, 60], id: \.self) { Text("\($0) s").tag($0) }
                    Text("When the pointer leaves the menu bar").tag(-1)
                }
                Toggle("Show items when hovering empty menu bar space", isOn: $hoverReveal)
                Toggle("Click empty menu bar space to show / hide", isOn: $clickEmptyBar)
                Button("SmartHiddenBar Guide") { GuideWindow.showTour() }
                    .help("A short tour of hiding items, the icon bar and Settings")
                Picker("Apps on both sides of the icon", selection: $splitApps) {
                    Text("Show").tag("show")
                    Text("Hide").tag("hide")
                }.onChange(of: splitApps) { lister.burst.userAction(); if lister.hidden { lister.hideNow() } }
            } header: { Text("General") } footer: {
                Text("macOS hides whole apps, so an app with icons on both sides of the SmartHiddenBar icon shows or hides all of them together.")
                    .foregroundStyle(.secondary)
            }
            Section {
                ForEach(NSScreen.screens, id: \.localizedName) { screen in
                    Picker(screen.localizedName, selection: Binding(
                        get: { clickModes[screen.localizedName] ?? defaultClickMode(screen) },
                        set: { clickModes[screen.localizedName] = $0; UserDefaults.standard.set(clickModes, forKey: "clickModes") })) {
                        Text("Show → icon bar → hide").tag("cycle")
                        Text("Show / hide").tag("toggle")
                        Text("Icon bar only").tag("bar")
                    }
                }
            } header: { Text("Click") } footer: {
                Text("What a left click on the SmartHiddenBar icon does on each display. ⌥-click always opens the icon bar.").foregroundStyle(.secondary)
            }
            Section {
                ForEach(shortcutActions, id: \.key) { ShortcutRow(key: $0.key, label: $0.label) }
            } header: { Text("Shortcuts") } footer: {
                Text("Click a shortcut, then press it with ⌃, ⌥ or ⌘. Esc cancels, Delete turns it off. List apps opens any menu bar app's menu from the keyboard.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Icons", selection: $iconStyle) {
                    Text("App icons").tag("app")
                    Text("Real menu bar icons").tag("real")
                }.onChange(of: iconStyle) { _, style in
                    if style == "real", !CGPreflightScreenCaptureAccess() { asked = true; _ = CGRequestScreenCaptureAccess() }
                }
                LabeledContent("Icon size") {
                    HStack {
                        Slider(value: $iconSize, in: 16...48, step: 2).labelsHidden()
                        Text("\(Int(iconSize)) pt").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Toggle("Show names in icon bar", isOn: $names)
            } header: { Text("Icon Bar") } footer: {
                Text(iconStyle == "real" && !screenOK
                     ? "Screen Recording isn't granted, so app icons are shown. Grant it under Permissions."
                     : "Real icons need Screen Recording; macOS asks about once a month whether to keep allowing screen access.")
                    .foregroundStyle(.secondary)
            }
            if axOK { permissions }
            Section {
                Picker("New menu bar apps", selection: $newApps) {
                    Text("Shown").tag("show")
                    Text("Hidden").tag("hide")
                }
                ForEach(apps, id: \.id) { app in
                    Toggle(isOn: Binding(
                        get: { always.contains(app.id) },
                        set: { on in
                            if on { always.insert(app.id) } else { always.remove(app.id) }
                            UserDefaults.standard.set(always.sorted(), forKey: "alwaysHidden")
                            lister.alwaysHiddenChanged()
                        })) {
                        Label {
                            Text(app.name)
                        } icon: {
                            Image(nsImage: NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
                                .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage())
                                .resizable().frame(width: 16, height: 16)
                        }
                    }
                }
                if apps.isEmpty { Text("No menu bar apps found yet").foregroundStyle(.secondary) }
            } header: { Text("Always Hidden") } footer: {
                Text("Stay hidden even when items are shown; reach them from the icon bar.").foregroundStyle(.secondary)
            }
            if !UsageData.endpoint().isEmpty {  // builds without a relay send nothing, so no switch either
                Section {
                    Toggle("Share anonymous usage data", isOn: $usageData)
                        .onChange(of: usageData) { _, on in UsageData.enabled = on }
                } header: {
                    Text("Usage Data")
                } footer: {
                    Text("Once a day: app version, macOS version, how the app was installed, its update settings, which settings are on and counts such as tidy-ups, launches and Settings opened, and which of my other apps are installed, with a random ID that isn't tied to you or your Mac. Never the names of any other apps, your shortcuts or file paths. Turning this off deletes the ID.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("About") {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text("SmartHiddenBar").font(.headline)
                        Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")").foregroundStyle(.secondary)
                        Button("Check for Updates…") { Updates.check() }
                    }
                }
                HStack {
                    Button("About SmartHiddenBar…") { AboutWindow.show() }
                    Button("Welcome Guide…") { WelcomeWindow.show() }
                }
                HStack {
                    Button("Support on Ko-fi ☕") { NSWorkspace.shared.open(kofiURL) }.buttonStyle(.borderedProminent)
                    Button("Reveal log") { NSWorkspace.shared.activateFileViewerSelecting([logURL]) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { usageData = UsageData.enabled }  // `defaults write … usageDataEnabled` may have changed it
        .frame(width: 460, height: UsageData.endpoint().isEmpty ? 620 : 720)  // ponytail: fixed size, the grouped form scrolls if a section grows
        // ponytail: permission state refreshes when the app reactivates (e.g. back from System Settings), not live.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            axOK = AXIsProcessTrusted()
            apps = menuBarApps()
            always = lister.alwaysHidden
            screenOK = CGPreflightScreenCaptureAccess()
        }
        .onReceive(NotificationCenter.default.publisher(for: inventoryChanged)) { _ in apps = menuBarApps() }
        // A recording left open must not keep our shortcuts unregistered.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in HotKeys.shared.stopRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in HotKeys.shared.stopRecording() }
    }
}

let kofiURL = URL(string: "https://ko-fi.com/roypadina")!

/// Real windows from a menu-bar-only app (MBX-15): Dock icon and menu bar while one is open, back to
/// `.accessory` when the last one closes. The icon bar panel can't become main, so it doesn't count.
@MainActor
final class AccessoryWindows: NSObject, NSWindowDelegate {
    static let shared = AccessoryWindows()
    static let log = Logger(subsystem: "com.roypadina.SmartHiddenBar", category: "activation")

    func show(_ window: NSWindow) {
        lister.supportPromptMakeWay()  // our window comes first: a Ko-fi card still open counts as a snooze
        window.delegate = self
        NSApp.setActivationPolicy(.regular)
        // Forceful: a user action, and on macOS 14+ the front app can refuse the activate() request (window opens behind).
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        keepFront(window)
    }

    /// shortcut: ~0.5 s after the .accessory → .regular switch macOS hands activation back to the previous app (traced:
    /// Settings behind Ghostex, no click). Take it back once, within 1.5 s of the show, and only if there was no click or key
    /// press anywhere since (asked of the window server when activation goes, so no event monitor can lose the race: a click in
    /// Edge stole focus back, traced); drop when macOS stops. nil = Sparkle's update window.
    func keepFront(_ window: NSWindow?) {
        let shown = Date()
        var done = false
        let observer = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let elapsed = Date().timeIntervalSince(shown)
                let input = [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
                    .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0
                guard mayRetakeFront(done: done, elapsed: elapsed, sinceInput: input, regular: NSApp.activationPolicy() == .regular,
                                     windowVisible: window?.isVisible ?? true) else { return }
                done = true
                Self.log.notice("keepFront: took activation back from \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-", privacy: .public) \(Int(elapsed * 1000)) ms after showing \(window?.title ?? "the update window", privacy: .public)")
                NSApp.activate(ignoringOtherApps: true)
                window?.makeKeyAndOrderFront(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NotificationCenter.default.removeObserver(observer) }
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let others = NSApp.windows.contains { $0 !== closing && $0.isVisible && $0.canBecomeMain }
        if !others { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Custom About window: the standard panel's fixed-height credits box clipped the text.
@MainActor
enum AboutWindow {
    static var window: NSWindow?
    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
            w.title = "About SmartHiddenBar"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        if let window { AccessoryWindows.shared.show(window) }
    }
}

struct AboutView: View {
    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96).accessibilityHidden(true)
            VStack(spacing: 2) {
                Text("SmartHiddenBar").font(.title.bold())
                Text("Version \(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Check for Updates…") { Updates.check() }.padding(.top, 4)
            }
            VStack(spacing: 8) {
                Text("Made by Roy Padina").font(.headline)
                Text("I'm a software engineer from Israel who builds small, focused Mac tools to fix the little annoyances in my own day — then shares them free and open source.")
                Text("If this app saves you time, a coffee on Ko-fi keeps the next one coming. ☕")
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Link(destination: kofiURL) { Text("Support on Ko-fi ☕").frame(minWidth: 140) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Link(destination: URL(string: "https://github.com/roypadina/SmartHiddenBar")!) { Text("GitHub").frame(minWidth: 70) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
            HStack(spacing: 16) {
                Link("Report an issue", destination: URL(string: "https://github.com/roypadina/SmartHiddenBar/issues")!)
                Button("SmartHiddenBar Guide") { GuideWindow.showTour() }
                    .buttonStyle(.link)
                    .help("A short tour of hiding items, the icon bar and Settings")
            }
            .font(.callout)

            Divider()

            VStack(spacing: 8) {
                Text("Have an idea, or want to help build it?").font(.headline)
                Text("Feature requests and pull requests are welcome. Ko-fi supporters go to the front of the queue.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Link(destination: URL(string: "https://github.com/roypadina/SmartHiddenBar/issues/new?template=feature_request.yml")!) {
                        Text("Request a feature").frame(minWidth: 120)
                    }
                    .buttonStyle(.bordered)

                    Link(destination: URL(string: "https://github.com/roypadina/SmartHiddenBar/blob/main/CONTRIBUTING.md")!) {
                        Text("Contribute").frame(minWidth: 90)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Divider().padding(.vertical, 4)
            VStack(spacing: 3) {
                Text("Hiding approach from [Hidden Bar](https://github.com/dwarvesf/hidden) by Dwarves Foundation · MIT")
                Text("© Roy Padina · MIT")
            }
            .font(.caption).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 380)
    }
}

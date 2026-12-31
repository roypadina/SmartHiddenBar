import AppKit
import Carbon
import PadinaDesignSystem
import SwiftUI

// Hides every menu bar item left of our icon (left click toggles), lists them all and mirrors the chosen
// item's menu under our own icon (right-click), icon bar on ⌥-click / its shortcut (Shortcuts.swift). Nothing on the real bar is moved.

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SmartHiddenBar.log")
func log(_ s: String) {
    let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: logURL) }
}

final class Lister: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    let bar: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.allowsToolTipsWhenApplicationIsInactive = true  // we're never active, so no hover names without this
        return p
    }()
    var barExtras: [Extra] = []
    var lastMe: CGRect?  // our own item's frame from the same read
    var last: [Extra] = []  // latest background inventory (refreshHide); the menu and icon bar never walk AX on main
    var monitor: Any?
    var barNames: Bool { UserDefaults.standard.bool(forKey: "iconBarNames") }
    /// Apps kept off the bar even while items are shown (Settings → Always Hidden).
    var alwaysHidden: Set<String> { Set(UserDefaults.standard.stringArray(forKey: "alwaysHidden") ?? []) }
    var hidden: Bool {
        get { UserDefaults.standard.bool(forKey: "hidden") }
        set { UserDefaults.standard.set(newValue, forKey: "hidden") }
    }
    /// Disabled (menu → Disable SmartHiddenBar): no restriction at all, always-hidden included, as if quit; survives relaunch.
    var disabled: Bool {
        get { UserDefaults.standard.bool(forKey: "disabled") }
        set { UserDefaults.standard.set(newValue, forKey: "disabled") }
    }
    var ownMissing = false  // our item was missing on the last read and hiding is released for it (hideStep)
    var broken = false  // hiding failed this launch: stay shown, don't retry until the user clicks
    var iconTrusted = AXIsProcessTrusted()  // the Accessibility state updateIcon last drew (refreshHide redraws on a change)
    var alerted = false  // missing-API alert shown this launch
    var rehide: Timer?
    @MainActor lazy var settings: NSWindow = {
        let w = PDSettingsWindow.make(SettingsRoot(), width: 520, height: UsageData.endpoint().isEmpty ? 620 : 720, autosave: "SettingsWindow")
        w.title = "SmartHiddenBar Settings"
        return w
    }()
    var assertion: NSObject?  // held = restriction active; released = full bar back
    var allowed: [String] = []  // allow-list behind `assertion`
    var denied = Set<String>()  // bundles seen on the bar left of us; parked bundles NOT in here are allowed (fail open)
    var osParked: [pid_t: Date] = [:]  // parked although allowed, since when; .distantPast = logged as macOS-hidden (applyHide)
    var lsChecked = Set<pid_t>()  // allowed processes checked against MenuBarAgent's /Applications rule (applyHide)
    var hadItem = Set<String>()  // bundles that showed an item on the bar this launch (never cleared): Apple ones are allowed again when they relaunch (`unseenBundles`)
    var seenPids = Set<pid_t>()  // processes that have shown an item on the bar (readAndHide); the rest are allowed (`unseenBundles`)
    var shownNew = Set<String>()  // new apps kept shown while hiding until the next hide (Settings › New menu bar apps = Shown)
    var appsWatch: NSKeyValueObservation?  // runningApplications: LSUIElement apps get no didLaunch notification
    var readGate = ReadGate()
    var burst = ReapplyBurst()  // screen-change / wake re-apply events
    var generation = 0  // bumped to make an in-flight activation lose
    var tidy = Tidy.idle  // the Ko-fi card's success moment, step by step (SupportPrompt.swift)
    var supportPromptShowing = false  // mirrored in the status menu: the card never takes keyboard focus
    var supportPromptTask: Task<Void, Never>?  // the pending try ~10 s after a tidy-up
    var feedbackCardShowing = false  // same, for the "tell me what's missing" card (FeedbackWiring.swift)

    func applicationDidFinishLaunching(_ n: Notification) {
        let quietLaunch = GuideLauncher.launchedAtLogin  // the guide: read while launching
        // Ran before the guide arrived: Welcome's flag (1.4.0+) or the first-run hint's (up to 1.3.x), read before Welcome writes it.
        let existingInstall = UserDefaults.standard.bool(forKey: "didShowWelcome") || UserDefaults.standard.bool(forKey: "firstRunHintShown")
        UserDefaults.standard.register(defaults: ["hidden": true, "iconBarSize": 24.0, "NSInitialToolTipDelay": 200])  // ms
        checkLocation()
        setUpSupportPrompt()
        MainActor.assumeIsolated { setUpFeedback() }
        if UserDefaults.standard.bool(forKey: "didShowWelcome") {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        } else {  // the welcome window explains the Accessibility prompt and asks for it
            UserDefaults.standard.set(true, forKey: "didShowWelcome")
            WelcomeWindow.show()
        }
        installMainMenu()
        // Sparkle asks on the second launch before any check; never for a bare binary without a bundle.
        if Bundle.main.bundleIdentifier != nil { MainActor.assumeIsolated { _ = Updates.controller } }
        MainActor.assumeIsolated { GuideLauncher.start(existingInstall: existingInstall, quietLaunch: quietLaunch) }  // after Welcome
        status.autosaveName = "SmartHiddenBar"
        menu.delegate = self
        status.menu = nil  // every click reaches `clicked`; the menu is popped up by hand
        status.button?.target = self
        status.button?.action = #selector(clicked)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateIcon()
        installHotKeyHandler()
        HotKeys.shared.migrate()
        HotKeys.shared.register()
        for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(refreshHide), name: n, object: nil)
        }
        // A newly launched app's id goes on the list at once, so its first item is placed and listed without waiting for a poll.
        appsWatch = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.assertion != nil, !self.unseenNow().isSubset(of: self.allowed) else { return }
                self.hideNow()
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(reapply), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reapply), name: NSWorkspace.didWakeNotification, object: nil)
        // ponytail: 5 s poll also catches items an already-running app adds; push-based if MenuBarAgent ever offers it.
        Timer.scheduledTimer(timeInterval: 5, target: self, selector: #selector(refreshHide), userInfo: nil, repeats: true)
        installBarMonitors()
        captureIcons { self.applyHidden() }  // items are all on the bar until the first allow-list activation
    }

    func applicationWillTerminate(_ n: Notification) { stopHiding() }

    /// Opening SmartHiddenBar again (Finder, Raycast) shows Settings: the way in when macOS drops our own icon (MBX-8).
    @MainActor func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openSettings() }
        GuideLauncher.userOpenedApp()  // opens what a login launch held back
        return true
    }

    /// Menus for while a window is open and AccessoryWindows has made us a regular app (⌘, ⌘W ⌘Q work there).
    func installMainMenu() {
        let main = NSMenu(), app = NSMenu(), window = NSMenu(title: "Window")
        func add(_ m: NSMenu, _ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) {
            m.addItem(withTitle: title, action: action, keyEquivalent: key).target = target
        }
        add(app, "About SmartHiddenBar", #selector(showAbout), "", target: self)
        add(app, "Check for Updates…", #selector(checkForUpdates), "", target: self)
        add(app, "Settings…", #selector(openSettings), ",", target: self)
        app.addItem(.separator())
        add(app, "Quit SmartHiddenBar", #selector(NSApplication.terminate(_:)), "q")
        add(window, "Close", #selector(NSWindow.performClose(_:)), "w")
        main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window
        NSApp.mainMenu = main
        NSApp.windowsMenu = window
    }

    /// The allow-list matches bundle ids through LaunchServices, so a copy LS doesn't resolve to hides its own icon.
    func checkLocation() {
        let me = URL(fileURLWithPath: Bundle.main.bundlePath).resolvingSymlinksInPath().path
        let id = Bundle.main.bundleIdentifier ?? ""
        func resolved() -> String? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.resolvingSymlinksInPath().path }
        var ls = resolved()
        // Another registered copy (a build folder, Downloads) can win the lookup over /Applications, e.g. after an
        // install re-registers ours: drop the other copies' LaunchServices records (the files stay) and look again.
        let urls = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        let stale = staleCopies(me: me, resolved: ls, copies: urls.map { $0.resolvingSymlinksInPath().path })
        if !stale.isEmpty {
            for url in urls where stale.contains(url.resolvingSymlinksInPath().path) {
                log("launch: unregistering duplicate \(url.path) from LaunchServices")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister")
                p.arguments = ["-u", url.path]
                try? p.run()
                p.waitUntilExit()
            }
            ls = resolved()
        }
        guard ls != me else { return }
        log("launch: running \(me), LaunchServices resolves \(ls ?? "nothing")")
        let a = NSAlert()
        a.messageText = "SmartHiddenBar must run from Applications"
        a.informativeText = "macOS lets SmartHiddenBar hide menu bar items only when it runs from the Applications folder. Move it there, then open it again."
        a.addButton(withTitle: "Show in Finder")
        a.addButton(withTitle: "Quit")
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
        exit(0)
    }

    @objc func toggleHidden() {
        burst.userAction()
        guard !disabled else { return }
        let click = clickToggle(hidden: hidden, latched: broken)  // after a failure the click retries instead of flipping
        if click.hidden != hidden { hidden = click.hidden }
        broken = click.latched
        applyHidden()
        tidyToggled()
    }

    /// Applies `hidden`: hide = activate the allow-list; show = release it and arm the auto-rehide timer.
    func applyHidden() {
        rehide?.invalidate()
        rehide = nil
        updateIcon()
        guard !disabled else { return stopHiding() }
        guard !hidden else { hoverRevealed = false; shownNew = []; return hideNow() }
        if alwaysHidden.isEmpty { stopHiding() } else { hideNow() }
        let s = UserDefaults.standard.integer(forKey: "autoRehideSeconds")
        if s > 0 { rehide = Timer.scheduledTimer(timeInterval: TimeInterval(s), target: self, selector: #selector(rehideNow), userInfo: nil, repeats: false) }
        if s < 0 || hoverRevealed {  // rehide once the pointer has been in the menu bar and left it; default-mode timer pauses while a menu is open
            pointerEntered = false
            rehide = Timer.scheduledTimer(timeInterval: 0.25, target: self, selector: #selector(watchPointer), userInfo: nil, repeats: true)
        }
        // ponytail: fixed 300 ms for MenuBarAgent to put items back; retry/settle check if captures come out empty.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard !self.hidden else { return }
            self.refreshHide()  // refresh `last` with the items back on the bar
            captureIcons {}
        }
    }

    var pointerEntered = false
    @objc func watchPointer() {
        guard !bar.isVisible else { return }
        if inMenuBar() { pointerEntered = true } else if pointerEntered { rehideNow() }
    }

    func inMenuBar() -> Bool {
        guard let sc = mouseScreen() else { return false }
        return NSEvent.mouseLocation.y >= min(sc.visibleFrame.maxY, sc.frame.maxY - NSStatusBar.system.thickness)
    }

    // MARK: Hover / click on the empty menu bar (Settings → General). Global mouse monitors need no permission.
    var hoverRevealed = false  // shown by hovering: rehide when the pointer leaves, whatever the auto-rehide setting
    var hoverWork: DispatchWorkItem?

    func installBarMonitors() {
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] e in
            guard let self else { return }
            let d = UserDefaults.standard
            if e.type == .leftMouseDown {
                guard inMenuBar() else { return }
                revealedBarClick()
                if assertion != nil { clockClicked() }
                guard d.bool(forKey: "clickEmptyBar") else { return }
                whenOverEmptyBar { self.hideBar(); self.toggleHidden() }
                return
            }
            guard d.bool(forKey: "hoverReveal"), hidden, inMenuBar() else { hoverWork?.cancel(); hoverWork = nil; return }
            guard hoverWork == nil else { return }
            // ponytail: fixed 0.3 s dwell so passing through the bar doesn't reveal; a Settings slider if it's wrong for someone.
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                hoverWork = nil
                guard hidden, inMenuBar() else { return }
                whenOverEmptyBar { self.hoverRevealed = true; self.toggleHidden() }
            }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
        }
    }

    // MARK: Notification Center. Assessment mode blocks its panel even with notificationcenterui allowed (tested),
    // so a click on the clock while restricted lifts the restriction until Notification Center closes.
    var ncOpen = false  // restriction lifted for Notification Center; applyHide waits

    func clockClicked() {
        let p = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0, own = status.button?.window?.frame
        DispatchQueue.global(qos: .userInteractive).async {
            var el: AXUIElement?
            guard clearOfOwnIcon(p, own: own),
                  AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(top - p.y), &el) == .success,
                  let el, pid(el) != getpid(),
                  text(el, kAXIdentifierAttribute) == "com.apple.menuextra.clock" else { return }
            DispatchQueue.main.async { [self] in
                guard assertion != nil, !ncOpen else { return }
                log("clock: lifting the restriction for Notification Center")
                ncOpen = true
                stopHiding()
                // The real click went nowhere; if Notification Center isn't up shortly after the lift, press the clock for it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in
                    if !ncVisible() { DispatchQueue.global().async { press(el) } }
                    var seen = false, ticks = 0
                    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
                        MainActor.assumeIsolated {
                            guard let self else { return t.invalidate() }
                            ticks += 1
                            if self.ncVisible() { seen = true; return }
                            guard seen || ticks > 6 else { return }  // closed, or never opened within 3 s
                            t.invalidate()
                            self.ncOpen = false
                            if self.hidden || !self.alwaysHidden.isEmpty { self.hideNow() }
                        }
                    }
                }
            }
        }
    }

    /// Notification Center has no on-screen window while closed.
    func ncVisible() -> Bool {
        let pids = Set(NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.apple.notificationcenterui" }.map(\.processIdentifier))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { pids.contains($0[kCGWindowOwnerPID as String] as? pid_t ?? 0) }
    }

    /// Runs `action` on main if the pointer is over bare menu bar (AX role AXMenuBar, not a menu title or an item)
    /// and 20 pt either side is bare too: the gaps between icons (up to 16 pt measured) also report AXMenuBar.
    /// Off main, so never at a point over our own icon and never an attribute read of our own element (C2; I9).
    /// Inert while our own window is front (Settings): the menu bar is ours then, and main never waits on a read.
    func whenOverEmptyBar(_ action: @escaping () -> Void) {
        guard !NSApp.isActive else { return }
        let p = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0, own = status.button?.window?.frame  // AX: origin top-left of the primary screen
        DispatchQueue.global(qos: .userInteractive).async {
            let bare = [-20.0, 0, 20].allSatisfy { dx in
                var el: AXUIElement?
                return clearOfOwnIcon(CGPoint(x: p.x + dx, y: p.y), own: own)
                    && AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x + dx), Float(top - p.y), &el) == .success
                    && el.map { pid($0) != getpid() } == true
                    && el.map { text($0, kAXRoleAttribute) } == kAXMenuBarRole
            }
            if bare { DispatchQueue.main.async(execute: action) }
        }
    }

    /// Settings changed the always-hidden list: re-apply in whichever state we're in.
    func alwaysHiddenChanged() {
        burst.userAction()
        if !hidden && alwaysHidden.isEmpty { stopHiding() } else { hideNow() }
    }

    @objc func toggleDisabled() {
        burst.userAction()
        disabled.toggle()
        broken = false
        log(disabled ? "disabled" : "enabled")
        applyHidden()
    }

    @objc func rehideNow() {
        guard !hidden else { return }
        tidyRehiding()
        hidden = true
        applyHidden()
    }

    func updateIcon() {
        iconTrusted = AXIsProcessTrusted()
        let h = hidden && !broken && !disabled
        // Can't hide: a different shape (not a color) with the next step in the accessibility label.
        let warning = disabled ? nil
            : !iconTrusted ? "SmartHiddenBar needs Accessibility. Click for steps."
            : broken ? "SmartHiddenBar couldn't hide items. Click to try again." : nil
        status.button?.appearsDisabled = disabled
        let img = warning != nil ? NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            : NSImage(named: h ? "menubar-hidden" : "menubar-shown")
            ?? NSImage(systemSymbolName: h ? "chevron.right" : "chevron.left", accessibilityDescription: nil)
        img?.isTemplate = true
        let label = warning ?? "SmartHiddenBar — items \(h ? "hidden" : "shown")"
        img?.accessibilityDescription = label
        status.button?.image = img
        // No toolTip: on macOS 27 a status-item tooltip can stick on screen and follow the pointer (stray banner).
    }

    /// Shortcuts (Shortcuts.swift): id 1 = toggle hiding (a left click), 2 = icon bar — works even when macOS hides our own icon.
    func installHotKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            MainActor.assumeIsolated {
                switch id.id {
                case 1: lister.toggleHidden()
                case 2: lister.bar.isVisible ? lister.hideBar() : lister.showBar()
                case 3: lister.status.button.map { lister.popUp(lister.appsMenu(), below: $0) }
                case 4: lister.openSettings()
                case 5: NSApp.terminate(nil)
                default: break
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    /// Left = the display's click mode (Settings → Click); right / ⌃-left = menu; ⌥-left = icon bar.
    @objc func clicked() {
        guard let button = status.button else { return }
        let e = NSApp.currentEvent, flags = NSEvent.modifierFlags  // macOS 27 status clicks carry no modifiers/clickCount
        if flags.contains(.option) { return barUp ? hideBar() : showBar() }
        if e?.type == .rightMouseUp || flags.contains(.control) || disabled || !AXIsProcessTrusted() { return popUp(menu, below: button) }
        // cycle: expand → icon bar with what's still off the bar (always hidden, overflow) → collapse
        switch clickAction(mode: clickMode(mouseScreen()), hidden: hidden, barUp: barUp, anyOffBar: last.contains(where: offBar)) {
        case .toggle: toggleHidden()
        case .showBar: showBar()
        case .hideBar: hideBar()
        case .hideBarThenToggle: hideBar(); toggleHidden()
        }
    }

    func mouseScreen() -> NSScreen? { NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } }

    /// "cycle" | "toggle" | "bar", per display name; default cycle on the built-in display, toggle elsewhere.
    func clickMode(_ screen: NSScreen?) -> String {
        guard let screen else { return "toggle" }
        return (UserDefaults.standard.dictionary(forKey: "clickModes") as? [String: String])?[screen.localizedName] ?? defaultClickMode(screen)
    }

    @objc func grantAccessibility() { openPane("Privacy_Accessibility") }

    @MainActor @objc func openSettings() {
        if !settings.isVisible { UsageData.count("settingsOpened") }  // the window is kept: count shows, not re-focus
        AccessoryWindows.shared.show(settings)
    }

    func popUp(_ m: NSMenu, below view: NSView) {
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.height + 4), in: view)
    }

    /// Right-click menu: Show/Hide Items · Menu Bar Apps ▸ · Settings… · Quit, each showing its recorded shortcut.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if supportPromptShowing { addSupportAnswers(to: menu) }
        if feedbackCardShowing { addFeedbackAnswers(to: menu) }
        func row(_ title: String, _ action: Selector, _ shortcut: String, fallback: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: fallback)
            item.target = self
            Shortcut.stored(shortcut)?.show(on: item)
            return item
        }
        if !AXIsProcessTrusted() { menu.addItem(row("Grant Accessibility…", #selector(grantAccessibility), "")) }
        if !disabled { menu.addItem(row(hidden ? "Show Items" : "Hide Items", #selector(toggleHidden), "toggleShortcut")) }
        menu.addItem(row(disabled ? "Enable SmartHiddenBar" : "Disable SmartHiddenBar", #selector(toggleDisabled), ""))
        let apps = row("Menu Bar Apps", #selector(noop), "appsShortcut")
        apps.submenu = appsMenu()
        menu.addItem(apps)
        menu.addItem(.separator())
        menu.addItem(row(MainActor.assumeIsolated { Updates.menuTitle }, #selector(checkForUpdates), ""))
        menu.addItem(.separator())
        menu.addItem(row("Settings…", #selector(openSettings), "settingsShortcut", fallback: ","))
        menu.addItem(.separator())
        let bug = row(FeedbackKind.bug.menuTitle, #selector(reportBug), "")
        bug.keyEquivalentModifierMask = []  // no modifier, so ⌥ swaps in the alternate below
        menu.addItem(bug)
        let feedbackPreview = row("Show Feedback Prompt Now", #selector(previewFeedbackCard), "")  // hold ⌥; never recorded
        feedbackPreview.keyEquivalentModifierMask = .option
        feedbackPreview.isAlternate = true
        menu.addItem(feedbackPreview)
        menu.addItem(row(FeedbackKind.feature.menuTitle, #selector(requestFeature), ""))
        menu.addItem(.separator())
        menu.addItem(row("About SmartHiddenBar", #selector(showAbout), ""))
        let guide = row("SmartHiddenBar Guide", #selector(showGuide), "")
        guide.keyEquivalentModifierMask = []  // no modifier, so ⌥ swaps in the alternate below
        menu.addItem(guide)
        let allNews = row("Show All What's New Pages", #selector(showAllNews), "")  // hold ⌥: unreleased pages too, for review
        allNews.keyEquivalentModifierMask = .option
        allNews.isAlternate = true
        menu.addItem(allNews)
        if MainActor.assumeIsolated({ GuideLauncher.hasNews }) {
            let news = row("What's New in SmartHiddenBar", #selector(showNews), "")
            if MainActor.assumeIsolated({ GuideLauncher.hasPendingNews }) { news.badge = NSMenuItemBadge(string: "New") }  // after a login launch
            menu.addItem(news)
        }
        let kofi = row("Support on Ko-fi ☕", #selector(openKofi), "")
        kofi.keyEquivalentModifierMask = []  // no modifier, so ⌥ swaps in the alternate below
        menu.addItem(kofi)
        let preview = row("Show Support Prompt Now", #selector(previewSupportPrompt), "")  // hold ⌥; never recorded
        preview.keyEquivalentModifierMask = .option
        preview.isAlternate = true
        menu.addItem(preview)
        let quit = row("Quit SmartHiddenBar", #selector(NSApplication.terminate(_:)), "quitShortcut", fallback: "q")
        quit.target = NSApp  // `self` doesn't implement terminate:, so with target = self the item auto-disables
        menu.addItem(quit)
    }

    @objc func noop() {}

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(checkForUpdates) { return MainActor.assumeIsolated { Updates.canCheck } }
        return true
    }

    @MainActor @objc func showAbout() { AboutWindow.show() }
    @MainActor @objc func checkForUpdates() { Updates.check() }
    @MainActor @objc func showGuide() { GuideWindow.showTour() }
    @MainActor @objc func showNews() { GuideWindow.showNews() }
    @MainActor @objc func showAllNews() { GuideWindow.showAllNews() }

    @objc func openKofi() { NSWorkspace.shared.open(kofiURL) }

    /// Every third-party menu bar item (Apple's own skipped), by app name; a pick opens its mirrored menu.
    func appsMenu() -> NSMenu {
        let m = NSMenu()
        let items = last.filter { !($0.app.bundleIdentifier ?? "").hasPrefix("com.apple.") }
        let counts = Dictionary(grouping: items, by: { $0.app.processIdentifier }).mapValues(\.count)
        for e in items.sorted(by: { ($0.app.localizedName ?? "") .localizedCaseInsensitiveCompare($1.app.localizedName ?? "") == .orderedAscending }) {
            let name = e.app.localizedName ?? "?"
            let item = NSMenuItem(title: counts[e.app.processIdentifier, default: 1] > 1 ? e.name : name, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = e
            item.image = icon(e, height: 16)
            item.preferredImageVisibility = .visible  // macOS 27 hides menu item images by default
            m.addItem(item)
        }
        if items.isEmpty { m.addItem(NSMenuItem(title: "No menu bar apps found", action: nil, keyEquivalent: "")) }
        return m
    }

    @objc func open(_ sender: NSMenuItem) {
        guard let button = status.button else { return }
        show(sender.representedObject as! Extra, below: button)
    }

    @objc func cell(_ sender: NSButton) { show(barExtras[sender.tag], below: sender) }

    /// Opens the real menu, copies it, closes it, and pops the copy up below `view`. Non-menu items: the press did it.
    func show(_ e: Extra, below view: NSView) {
        tidyUsed()
        count("appMenuOpened")
        unmonitor()  // our own Escape / menu clicks must not hide the bar the copy is anchored to
        DispatchQueue.main.async { [self] in  // let the status menu finish closing first
            defer { hideBar() }
            // Static menus are readable while closed: mirror with no press, no flash, nothing to close.
            // Empty = built lazily in menuNeedsUpdate, so it must be pressed open.
            // ponytail: stale for menuNeedsUpdate-driven titles (e.g. an unread-count title); pick then no-ops on title mismatch.
            if let m = submenu(e.element), !isOpen(m), !kids(m).isEmpty {
                return popUp(mirror(m, item: e.element, path: []), below: view)
            }
            guard let real = openMenu(e.element) else { return }
            let copy = mirror(real, item: e.element, path: [])
            close(real, of: e.element)
            popUp(copy, below: view)
        }
    }

    /// Ice-Bar-style row of app icons just below the menu bar, under our icon, clamped to the screen.
    // ponytail: hidden items only, one row, rebuilt on every show; add a "visible too" toggle if it's missed.
    /// Off the bar right now: parked by macOS, or ours while hidden (AX keeps reporting those at their on-bar frames).
    func offBar(_ e: Extra) -> Bool {
        let b = e.app.bundleIdentifier ?? ""
        return isOffBar(visible: e.isVisible, bundle: b, hidden: hidden, disabled: disabled, denied: denied, restricted: assertion != nil, always: alwaysHidden)
    }

    func showBar() {
        supportPromptMakeWay()
        count("iconBarOpened")
        unmonitor()
        let win = status.button?.window
        guard let screen = mouseScreen() ?? win?.screen ?? NSScreen.main else { return }
        let midX = win?.screen == screen ? win?.frame.midX ?? screen.frame.midX : NSEvent.mouseLocation.x
        barExtras = last.filter(offBar).sorted { $0.x < $1.x }  // menu bar order, left to right
        let cells: [NSView] = barExtras.enumerated().map { i, e in
            let size = CGFloat(UserDefaults.standard.double(forKey: "iconBarSize"))
            let b = Cell(title: barNames ? e.app.localizedName ?? "?" : "", image: icon(e, height: size) ?? NSImage(), target: self, action: #selector(cell(_:)))
            b.isBordered = false
            b.imagePosition = barNames ? .imageAbove : .imageOnly
            b.font = .systemFont(ofSize: 10)
            b.toolTip = e.name
            b.setAccessibilityLabel(e.name)
            b.tag = i
            return b
        }
        let stack = NSStackView(views: cells.isEmpty ? [NSTextField(labelWithString: "No hidden items")] : cells)
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        stack.frame.size = stack.fittingSize
        let bg = NSVisualEffectView(frame: stack.frame)
        bg.material = .menu
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 8
        bg.addSubview(stack)
        bg.menu = menu  // right-click on the bar = our status menu
        bar.contentView = bg
        let size = stack.frame.size, s = screen.frame
        let x = min(max(midX - size.width / 2, s.minX + 4), s.maxX - size.width - 4)
        let y = screen.visibleFrame.maxY - size.height - 4  // just below the menu bar
        bar.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        bar.orderFrontRegardless()
        // Clicks inside the bar go to us, not to a global monitor, so any global mouse-down is "outside".
        // ponytail: Esc is observed, not consumed — the frontmost app also gets it.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
            if e.type != .keyDown { self?.barClickedAway = Date() }
            if e.type != .keyDown || e.keyCode == 53 { self?.hideBar() }
        }
    }

    /// Our status icon is drawn by MenuBarAgent, so clicking it while the bar is up first reaches the global
    /// monitor (closing the bar), then `clicked`: treat a bar closed in the last 0.5 s as still open.
    var barClickedAway = Date.distantPast
    var barUp: Bool { bar.isVisible || Date().timeIntervalSince(barClickedAway) < 0.5 }

    func hideBar() {
        unmonitor()
        bar.orderOut(nil)
    }

    func unmonitor() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    /// Copies an open AX menu into an NSMenu; each item remembers its index path for replay.
    func mirror(_ real: AXUIElement, item: AXUIElement, path: [Int]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (i, mi) in kids(real).enumerated() {
            let title = text(mi, kAXTitleAttribute)
            let sub = submenu(mi)
            if title.isEmpty && sub == nil { menu.addItem(.separator()); continue }
            let copy = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            copy.target = self
            copy.isEnabled = ax(mi, kAXEnabledAttribute) as? Bool ?? true
            copy.state = text(mi, "AXMenuItemMarkChar").isEmpty ? .off : .on
            copy.representedObject = Pick(item: item, path: path + [i])
            if let sub { copy.submenu = mirror(sub, item: item, path: path + [i]) }
            menu.addItem(copy)
        }
        return menu
    }

    /// Reopens the real menu, walks the same path, and presses the item — only if its title still matches.
    @objc func pick(_ sender: NSMenuItem) {
        let p = sender.representedObject as! Pick
        DispatchQueue.main.async {
            guard let root = openMenu(p.item) else { return }
            var menu = root
            for i in p.path.dropLast() {
                let items = kids(menu)
                guard i < items.count, let sub = submenu(items[i]) else { return close(root, of: p.item) }
                menu = sub
            }
            let items = kids(menu)
            guard let last = p.path.last, last < items.count, text(items[last], kAXTitleAttribute) == sender.title
            else { return close(root, of: p.item) }
            // ponytail: replay still opens the real menu (flash); pressing the closed-menu item directly may work — needs a hardware test.
            press(items[last])
            if !closed(root) { close(root, of: p.item) }
        }
    }
}

/// Icon-bar cell: right-click acts like left click (third-party items expose only AXPress, no AXShowMenu).
final class Cell: NSButton {
    override func rightMouseDown(with e: NSEvent) { performClick(nil) }
}

// Hidden: renders every guide page offscreen and exits, before anything touches Accessibility, the menu bar or Sparkle.
if let i = CommandLine.arguments.firstIndex(of: "--render-guide") {
    let dir = CommandLine.arguments.dropFirst(i + 1).first ?? ProcessInfo.processInfo.environment["RENDER_GUIDE"]
        ?? NSTemporaryDirectory() + "guide-renders/SmartHiddenBar"
    exit(MainActor.assumeIsolated { renderGuide(to: URL(fileURLWithPath: dir, isDirectory: true)) } ? 0 : 1)
}

// Hidden, review only: the feedback card and report form as PNGs (FeedbackRender.swift).
if let i = CommandLine.arguments.firstIndex(of: "--render-feedback") {
    let dir = CommandLine.arguments.dropFirst(i + 1).first ?? NSTemporaryDirectory() + "feedback-renders/SmartHiddenBar"
    let stage = ProcessInfo.processInfo.environment["WELCOME_STAGE"]
    exit(MainActor.assumeIsolated { renderFeedback(to: URL(fileURLWithPath: dir, isDirectory: true), welcomeStage: stage) } ? 0 : 1)
}

AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.3)  // a menu press blocks until the menu closes

if CommandLine.arguments.contains("--list") {
    for e in extras(screens: BarScreen.current) { print(e.isVisible ? "visible" : "hidden ", Int(e.x), e.name) }
    exit(0)
}

let lister = Lister()
NSApplication.shared.delegate = lister
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()

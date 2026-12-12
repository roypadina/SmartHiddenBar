import AppKit

// MARK: Hiding via macOS 27's private MenuBarClientCore "assessment mode" allow-list.
// Approach and API shape from Hidden Bar v1.11.1 (dwarvesf/hidden, MIT, © 2026 Dwarves Foundation):
// hidden/Features/StatusBar/Engine/Native/HBNativeVisibilityShim.m + NativeVisibilityEngine.swift.
// MenuBarAgent shows only the allowed bundles + system items until `invalidate` or until this process exits.
// ponytail: Swift can't catch an NSException from a changed private API; we only check classes/selectors up front.

let invalidateSel = NSSelectorFromString("invalidate")
let inventoryChanged = Notification.Name("SmartHiddenBarInventoryChanged")  // the set of apps with a menu bar item changed
var hideAPIMissing = false

/// Activates an allow-list; `done` runs on main with the assertion to hold, or nil (logged).
func restrictMenuBar(to bundles: [String], _ done: @escaping (NSObject?) -> Void) {
    let initSel = NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:")
    let actSel = NSSelectorFromString("activateWithConfiguration:completionHandler:")
    guard dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW) != nil,
          let cfgClass = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
          let asrClass = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type,
          cfgClass.instancesRespond(to: initSel), asrClass.instancesRespond(to: actSel), asrClass.instancesRespond(to: invalidateSel)
    else { log("hide: MenuBarClientCore API missing"); hideAPIMissing = true; return done(nil) }
    // Both must be NSArrays (the framework indexes into them). Unknown system ids are ignored; Hidden Bar passes 0..<64.
    let system = (0..<64).map { NSNumber(value: $0) } as NSArray
    // alloc's +1 is consumed by init; init's +1 is balanced by takeRetainedValue.
    let raw: AnyObject = (cfgClass as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue()
    guard let cfg = raw.perform(initSel, with: system, with: bundles as NSArray)?.takeRetainedValue() else {
        log("hide: configuration init returned nil"); return done(nil)
    }
    let asr = asrClass.init()
    typealias Activate = @convention(c) (AnyObject, Selector, AnyObject, @escaping @convention(block) (NSError?) -> Void) -> Void
    unsafeBitCast(asr.method(for: actSel), to: Activate.self)(asr, actSel, cfg) { err in
        DispatchQueue.main.async {
            if let err { log("hide: activate failed: \(err)") }
            done(err == nil ? asr : nil)
        }
    }
}

extension Lister {
    /// Display changes and wake can leave MenuBarAgent with a stale layout: release, let items settle, re-apply.
    // ponytail: 3 s after the last event of a burst (PD-3 B); items still parked then are allowed (fail open) until the next 5 s poll re-denies them; a burst or chain of bursts holds hiding off at most 15 s (PD-5 B).
    @objc func reapply() {
        broken = false
        updateIcon()  // UI state only: the warning triangle goes with `broken`
        guard hidden || !alwaysHidden.isEmpty else { return }
        let ev = burst.event(at: ProcessInfo.processInfo.systemUptime, restricted: assertion != nil)
        if ev.release { log("hide: re-applying after screen change / wake"); stopHiding() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if self.burst.due(ev.token, at: ProcessInfo.processInfo.systemUptime) { self.refreshHide() }
        }
    }

    func stopHiding() {
        generation += 1
        assertion?.perform(invalidateSel)
        if assertion != nil { log("hide: released") }
        assertion = nil
        allowed = []
    }

    /// AX walk off the main thread (other apps' AX is IPC; our own frame is read on main inside settledRead), then decide on main.
    /// Runs whether or not we hide: `last` is the inventory the menu and icon bar show.
    /// "New menu bar apps" (Settings): Hidden = a never-seen bundle follows its position (new items land leftmost, so it is
    /// hidden while hiding); Shown = it stays on the bar until the user next hides items (`shownNew`). Never the
    /// always-hidden list. The first run only records what's already there.
    func noteNewApps(_ all: [Extra]) {
        let d = UserDefaults.standard
        let stored = d.stringArray(forKey: "knownApps")
        let (known, fresh) = freshApps(all.compactMap(\.app.bundleIdentifier), known: stored)
        guard stored != nil else { return d.set(known, forKey: "knownApps") }
        guard !fresh.isEmpty else { return }
        d.set(known, forKey: "knownApps")
        let show = d.string(forKey: "newApps") != "hide"
        log("new menu bar apps, \(show ? "shown" : "hidden"): \(fresh.sorted())")
        if show { shownNew.formUnion(fresh) }
    }

    /// Running bundles with no item seen on the bar yet (`unseenBundles`).
    func unseenNow() -> Set<String> {
        let running = NSWorkspace.shared.runningApplications.compactMap { a in
            a.bundleIdentifier.map { (id: $0, path: a.bundleURL?.standardizedFileURL.path, pid: a.processIdentifier) }
        }
        return unseenBundles(running, seen: seenPids, hadItem: hadItem)
    }

    /// Apply at once from the last inventory (the 5 s poll keeps it fresh), then re-read to catch anything that moved.
    /// Skip the cache when it can't be trusted: our item was ⌘-dragged since that read (its left/right split is for the old
    /// spot), or it still shows a bundle parked that `denied` remembers as left — read before macOS had placed it after a
    /// show; hiding it from memory parks it again, and a parked item is never seen right of us, so the memory never heals.
    /// ponytail: an always-hidden bundle denied earlier this launch makes every hide take the fresh read (+~100 ms).
    func hideNow() {
        let fromMemory = last.contains { !onBar($0.y) && denied.contains($0.app.bundleIdentifier ?? "") }
        if let m = lastMe, let w = status.button?.window?.frame, ownItemMoved(window: w, lastMe: m, screens: BarScreen.current) {
            log("hide: own item moved \(Int(m.midX)) → \(Int(w.midX)) since the last read, cache skipped")
        } else if !last.isEmpty, !fromMemory {
            applyHide(last, lastMe)
        }
        refreshHide()
    }

    @objc func refreshHide() {
        if AXIsProcessTrusted() != iconTrusted { updateIcon() }  // UI state only: the warning icon follows the Accessibility grant
        guard AXIsProcessTrusted(), readGate.ask() else { return }
        readAndHide(tries: 3)
    }

    /// Releases the read gate; runs the one follow-up read that was asked for meanwhile.
    func readDone() { if readGate.finished() { refreshHide() } }

    /// ponytail: 3 reads 0.3 s apart; still moving after that (a width-changing item right of us) = keep the current list.
    /// Runs only while holding the read gate (taken in `refreshHide`; never `ask` here: the retry would be refused and the gate never released).
    /// Every exit calls `readDone`. The retries do not re-check AXIsProcessTrusted (at most 2 after a revoke; harmless).
    func readAndHide(tries: Int) {
        let screens = BarScreen.current  // NSScreen on main only (I9)
        DispatchQueue.global(qos: .userInitiated).async {
            guard let (all, me) = settledRead({ extras(screens: screens) }, ownFrame) else {
                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    guard tries > 1 else { log("hide: own item kept moving during the read, list unchanged"); return self.readDone() }
                    self.readAndHide(tries: tries - 1)
                }
            }
            DispatchQueue.main.async {
                let before = Set(self.last.compactMap(\.app.bundleIdentifier)), now = Set(all.compactMap(\.app.bundleIdentifier))
                let changed = now != before
                if changed, !self.last.isEmpty {  // names apps that appear/leave, so "icon never came back" reports are diagnosable
                    let added = all.filter { !before.contains($0.app.bundleIdentifier ?? "") }
                        .map { "\($0.app.bundleIdentifier ?? "?") \(onBar($0.y) ? "x=\(Int($0.x))" : "parked")" }
                    log("apps: +\(added) -\(before.subtracting(now).sorted())")
                }
                self.last = all
                self.lastMe = me
                let alive = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
                self.seenPids = nextSeen(self.seenPids, listed: Set(all.map(\.app.processIdentifier)),
                                         onBar: Set(all.filter { onBar($0.y) }.map(\.app.processIdentifier)), alive: alive, ownFound: me != nil)
                self.hadItem.formUnion(all.filter { onBar($0.y) }.compactMap(\.app.bundleIdentifier))
                self.noteNewApps(all)
                self.applyHide(all, me)
                if changed { NotificationCenter.default.post(name: inventoryChanged, object: nil) }  // Settings' app list
                self.readDone()
            }
        }
    }

    /// Hidden: allow = us + system owners + every bundle with an item right of our midX + parked or known bundles never seen
    /// left of us (`visibleBundles`). Shown: allow = every bundle on the bar + known ones. Either way minus the always-hidden list (shown + empty list = no restriction).
    /// Several displays: positions are compared as distance from their own display's right edge (`fromRight`).
    func applyHide(_ all: [Extra], _ me: CGRect?) {
        let always = alwaysHidden
        let own: OwnItem = me == nil ? .notFound : (onBar(me!.minY) ? .onBar : .parked)
        let gate = hideStep(disabled: disabled, wanted: hidden || !always.isEmpty, latched: broken, missing: ownMissing, held: assertion != nil && !burst.recent(at: ProcessInfo.processInfo.systemUptime), ncOpen: ncOpen, own: own)
        ownMissing = gate.missing
        switch gate.step {
        case .skip: return
        case .release:
            stopHiding()
            broken = gate.latched
            updateIcon()
            return log("hide: own item \(own == .notFound ? "not found" : "parked"), released")
        case .apply: break
        }
        // A burst of screen changes is settling: no activation until its trailing read (the release branches above still run).
        // `denied` is not updated meanwhile: reads of a stale layout teach nothing. User actions end the hold-off (`burst.userAction()`).
        guard !burst.settling(at: ProcessInfo.processInfo.systemUptime) else { return }
        guard let me else { return }
        let items = all.compactMap { e in e.app.bundleIdentifier.map { (id: $0, frame: CGRect(x: e.x, y: e.y, width: e.width, height: e.height)) } }
        var (right, left, parked) = barSides(items, me: me, screens: BarScreen.current)
        right = rightOfUs(right, left, splitHides: UserDefaults.standard.string(forKey: "splitApps") == "hide")
        // Parked for more than a poll although our list allows it = macOS itself keeps it off the bar: System Settings ›
        // Menu Bar › "Allow in the Menu Bar" is off for that app (MenuBarAgent persists it per app and parks the item at
        // creation, whatever any allow-list says). Nothing we activate or release places it — a release only flashes the
        // whole bar — so say so once; the item stays reachable from the icon bar and the Apps menu.
        // ponytail: 3 s grace — a newly allowed item takes up to ~1 s to be placed, so the 0.5 s re-read still sees it parked.
        let now = Date()
        for e in all {
            let pid = e.app.processIdentifier
            guard !onBar(e.y), allowed.contains(e.app.bundleIdentifier ?? "") else { osParked[pid] = nil; continue }
            let since = osParked[pid] ?? now
            osParked[pid] = since
            guard since != .distantPast, now.timeIntervalSince(since) > 3 else { continue }
            osParked[pid] = .distantPast
            log("hide: \(e.name) kept off the bar by macOS (System Settings › Menu Bar › Allow in the Menu Bar), not by us")
        }
        let newly = left.subtracting(denied).subtracting(right).subtracting(shownNew), back = denied.intersection(right)
        if !newly.isEmpty || !back.isEmpty { log("hide: me \(Int(me.midX)) denied +\(newly.sorted()) -\(back.sorted())") }
        denied = nextDenied(denied, left: left, right: right, shownNew: shownNew)
        let known = Set(UserDefaults.standard.stringArray(forKey: "knownApps") ?? [])
        let visible = visibleBundles(hidden: hidden, right: right, left: left, parked: parked, known: known, denied: denied)
        let allow = allowList(own: Bundle.main.bundleIdentifier ?? "com.roypadina.SmartHiddenBar", visible: visible, always: always, unseen: unseenNow())
        // Allowed but MenuBarAgent can't match it (outside /Applications, or LaunchServices picks another copy): it stays
        // off the bar while we hide, wherever it sits, and its leaving shifts our icon. Say so once per process.
        for e in all {
            let id = e.app.bundleIdentifier ?? "", pid = e.app.processIdentifier
            guard allow.contains(id), !id.hasPrefix("com.apple."), lsChecked.insert(pid).inserted else { continue }
            let ls = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            guard !menuBarCanShow(running: e.app.bundleURL, resolved: ls) else { continue }
            log("hide: \(e.app.localizedName ?? id) can't stay on the bar while hiding: macOS shows only apps run from /Applications "
                + "(runs from \(e.app.bundleURL?.path ?? "?"), LaunchServices: \(ls?.path ?? "none"))")
        }
        guard allow != allowed || assertion == nil else { generation += 1; tidyHidden(); return }  // unchanged list: drop any in-flight activation (X-14); already tidy (Ko-fi card)
        generation += 1
        let g = generation
        restrictMenuBar(to: allow) { [self] a in
            guard g == generation, hidden || !alwaysHidden.isEmpty else { if let a { a.perform(invalidateSel); allowed = [] }; return }  // stale: the next read re-activates the held list (X-15)
            guard let a else {  // fail open, and stop retrying every 5 s until the user clicks again
                stopHiding()
                broken = true
                updateIcon()
                guard hideAPIMissing, !alerted else { return }
                alerted = true
                let alert = NSAlert()
                alert.messageText = "Hiding isn't available on this macOS"
                alert.informativeText = "SmartHiddenBar relies on a private menu bar API that this macOS build doesn't have, so all items stay visible. Right-click the icon to reach every item; details in ~/Library/Logs/SmartHiddenBar.log."
                NSApp.activate()
                alert.runModal()
                return
            }
            let old = assertion
            assertion = a  // new before old, like Hidden Bar: no full-bar flash between lists
            allowed = allow
            old?.perform(invalidateSel)
            log("hide: active \(allow.count) allowed, \(denied.count) denied")
            tidyHidden()  // Ko-fi card: a tidy-up completes here
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refreshHide() }  // re-read so `last` sees the newly parked items
        }
    }
}

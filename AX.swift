import AppKit

// Accessibility reads of every app's menu bar items, and pressing/closing their real menus.

func ax(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
}
func kids(_ e: AXUIElement) -> [AXUIElement] { ax(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func text(_ e: AXUIElement, _ attr: String) -> String { ax(e, attr) as? String ?? "" }
func press(_ e: AXUIElement) { AXUIElementPerformAction(e, kAXPressAction as CFString) }
func submenu(_ e: AXUIElement) -> AXUIElement? { kids(e).first { text($0, kAXRoleAttribute) == kAXMenuRole } }
func actions(_ e: AXUIElement) -> [String] { var n: CFArray?; AXUIElementCopyActionNames(e, &n); return n as? [String] ?? [] }
func pid(_ e: AXUIElement) -> pid_t { var p: pid_t = 0; AXUIElementGetPid(e, &p); return p }

struct Extra {
    let app: NSRunningApplication
    let element: AXUIElement
    let x: CGFloat  // AX coordinates, 0 = left edge of the primary screen
    let y: CGFloat  // AX, 0 = top of the primary screen
    let width: CGFloat
    let height: CGFloat
    let index: Int  // position among its app's items: stable while hidden, unlike x
    var isVisible = true

    var name: String {
        let label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
            .map { text(element, $0).components(separatedBy: .newlines)[0] }.first { !$0.isEmpty }
        return [app.localizedName ?? "?", label].compactMap { $0 }.joined(separator: " — ")
    }
}

func items(of app: NSRunningApplication) -> [Extra] {
    guard let bar = ax(AXUIElementCreateApplication(app.processIdentifier), "AXExtrasMenuBar") else { return [] }
    return kids(bar as! AXUIElement).enumerated().map { i, raw in
        let item = actions(raw).isEmpty ? (kids(raw).first ?? raw) : raw  // MenuBarAgent wraps the real item in an action-less group
        let r = rect(item)
        return Extra(app: app, element: item, x: r.minX, y: r.minY, width: r.width, height: r.height, index: i)
    }
}

func extras(screens: [BarScreen]) -> [Extra] {
    // Each query is a ~20 ms IPC round trip (300 ms on a timeout) for ~130 processes: ask them all in parallel.
    let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != getpid() }
    var per = [[Extra]](repeating: [], count: apps.count)
    per.withUnsafeMutableBufferPointer { buf in  // each slot written by exactly one iteration
        DispatchQueue.concurrentPerform(iterations: apps.count) { buf[$0] = items(of: apps[$0]) }
    }
    let all = per.flatMap { $0 }.sorted { $0.x > $1.x }
    // Hidden = left of the notch, or overlapping its right-hand neighbour past its midpoint (macOS stacks overflow items there),
    // or parked off the bar (macOS 27 moves items it hides — e.g. via an allow-list — to ≈(0, screen bottom)).
    var result = all
    let visible = barVisibility(all.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }, screens: screens)
    for i in result.indices { result[i].isVisible = visible[i] }
    return result
}

/// Which items (AX frames sorted by x, largest first) count as on the bar: on a display's bar, right of that display's
/// notch (or its left edge), and not stacked under the nearest item to its right on the same display.
func barVisibility(_ frames: [CGRect], screens: [BarScreen]) -> [Bool] {
    var rightNeighbour = [Int: CGFloat]()  // per display: minX of the last item seen (the nearest one to the right)
    return frames.map { f in
        guard let d = barDisplay(f.midX, f.minY, screens: screens) else { return false }
        defer { rightNeighbour[d] = f.minX }
        return f.minX >= (screens[d].notchMinX ?? screens[d].frame.minX) && f.midX <= (rightNeighbour[d] ?? .infinity)
    }
}

func rect(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = ax(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = ax(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}

/// A display as the bar logic sees it: AppKit frame (primary first in a list) and where the area right of its notch starts.
struct BarScreen {
    var frame: CGRect
    var notchMinX: CGFloat?
    static var current: [BarScreen] { NSScreen.screens.map { BarScreen(frame: $0.frame, notchMinX: notchStart($0.auxiliaryTopRightArea, frame: $0.frame)) } }
}

/// Global x where the area right of the notch starts. auxiliaryTopRightArea's space is undocumented; the area ends at the
/// screen's right edge, so a rect that does not reach frame.maxX is screen-local (Roy: manual check on a notch secondary).
func notchStart(_ area: CGRect?, frame: CGRect) -> CGFloat? {
    area.map { abs($0.maxX - frame.maxX) < 1 ? $0.minX : $0.minX + frame.minX }
}

/// AX y within a few points of some screen's top edge. ponytail: 10 pt slack, seen y = 0…2 on macOS 27.
func onBar(_ y: CGFloat) -> Bool { onBar(y, screens: BarScreen.current) }
func onBar(_ y: CGFloat, screens: [BarScreen]) -> Bool {
    let h = screens.first?.frame.maxY ?? 0
    return screens.contains { (-1..<10).contains(y - (h - $0.frame.maxY)) }
}

/// Index of the display whose menu bar holds AX (x, y); nil = none (parked, or a stale frame from an old arrangement).
func barDisplay(_ x: CGFloat, _ y: CGFloat, screens: [BarScreen]) -> Int? {
    let h = screens.first?.frame.maxY ?? 0
    return screens.firstIndex { ($0.frame.minX..<$0.frame.maxX).contains(x) && (-1..<10).contains(y - (h - $0.frame.maxY)) }
}

/// Distance of AX x from the right edge of the display whose menu bar holds (x, y). Every display's bar is right-aligned
/// with the same items, and our item reports the active display's bar while other apps may still report another one,
/// so left/right of us is decided on this, not on raw x. No matching display = raw x mirrored: meaningless, callers
/// check `barDisplay` first.
func fromRight(_ x: CGFloat, _ y: CGFloat) -> CGFloat { fromRight(x, y, screens: BarScreen.current) }
func fromRight(_ x: CGFloat, _ y: CGFloat, screens: [BarScreen]) -> CGFloat {
    (barDisplay(x, y, screens: screens).map { screens[$0].frame.maxX } ?? 0) - x
}

/// Whether MenuBarAgent can show this app while an allow-list is active. It matches an allowed bundle id only for a copy
/// inside /Applications (nested helpers too) that LaunchServices also resolves the id to; anything else stays hidden while
/// we hide, wherever it sits (probe matrix 2026-10-30; `~/Library/Application Support` copies never show).
func menuBarCanShow(running: URL?, resolved: URL?) -> Bool {
    guard let running, running.standardizedFileURL == resolved?.standardizedFileURL else { return false }
    return running.standardizedFileURL.path.hasPrefix("/Applications/")
}

/// Bundles the allow-list keeps on the bar, before the always-hidden list. An item created while its app is off the list is
/// never placed and never shows up in AX (relaunch repro 2026-11-04), so we would never see it to allow it: known menu bar
/// apps (`knownApps`) are allowed ahead, running or not, unless seen left of us.
// shortcut: knownApps skips com.apple.* bundles; an Apple menu extra that showed an item this launch (`hadItem`) is allowed again by
// `unseenBundles` when it relaunches, one that showed none before our restart is not; add them if reported.
func visibleBundles(hidden: Bool, right: Set<String>, left: Set<String>, parked: Set<String>, known: Set<String>,
                    denied: Set<String>) -> Set<String> {
    hidden ? right.union(parked.union(known).subtracting(denied)) : right.union(left).union(parked).union(known)
}

/// Running bundles none of whose processes has shown an item on the bar yet (`seen`): allowed whatever the other rules say.
/// An item reaches the bar and the AX tree only while its bundle is allowed, and stays listed once seen even if hidden later
/// (live probes 2026-12-11), so a never-allowed item (a new install, a relaunched always-hidden or left app) was invisible
/// to us and to the user for good. Per bundle over all its pids (Espanso, OneDrive run an item-less sibling); nil path
/// counts, since a nil bundleURL isn't proof it runs outside /Applications. Elsewhere MenuBarAgent never shows it anyway,
/// except an Apple menu extra that showed an item this launch (`hadItem`): it lives outside /Applications and relaunches
/// (non-Apple bundles outside /Applications cannot show while hiding: PD-4 A).
func unseenBundles(_ running: [(id: String, path: String?, pid: pid_t)], seen: Set<pid_t>, hadItem: Set<String> = []) -> Set<String> {
    let candidates = running.filter { ($0.id.hasPrefix("com.apple.") && hadItem.contains($0.id)) || ($0.path.map { $0.hasPrefix("/Applications/") } ?? true) }
    let seenIds = Set(running.filter { seen.contains($0.pid) }.map(\.id))
    return Set(candidates.map(\.id)).subtracting(seenIds)
}

/// Bundles hidden while hiding: seen left of us, until seen right of us. New apps kept shown (`shownNew`, Settings › New
/// menu bar apps = Shown) stay out until the user next hides items.
func nextDenied(_ denied: Set<String>, left: Set<String>, right: Set<String>, shownNew: Set<String>) -> Set<String> {
    denied.union(left).subtracting(right).subtracting(shownNew)
}

/// Bundles kept on the bar while hiding. The allow-list is per bundle, so an app with items on both sides of our icon is
/// shown whole, or hidden whole with Settings › "Apps on both sides of the icon" = Hide (`splitHides`).
func rightOfUs(_ right: Set<String>, _ left: Set<String>, splitHides: Bool) -> Set<String> {
    splitHides ? right.subtracting(left) : right
}

/// One walk plus our own frame, sampled every 20 ms from `settle` s before the walk to its end. Our item moving meanwhile =
/// the bar re-laid out (an allow-list just dropped items right of us, or one changed width), so the walk mixes old and new
/// x for apps that moved with us and left/right of us is wrong: nil = read again. Sampled, not just before/after: an item
/// flipping width and back within one walk leaves both ends equal. The settle window: other apps' AX frames trail a
/// re-layout (iStat Menus, Slack: more than one walk behind in the 2026-10-30 live repro), so the bar must have been still
/// for a while before we read them, not just during the walk.
/// Call off the main thread; `own` runs on main (blocks on it, so main must never wait on a read).
// ponytail: 0.5 s covers the lag seen; an app trailing longer can still read on the old side for one poll.
func settledRead<T>(_ walk: () -> T, _ own: @escaping () -> CGRect?, settle: TimeInterval = 0.5) -> (T, CGRect?)? {
    dispatchPrecondition(condition: .notOnQueue(.main))  // own() hops to main below: on main this would deadlock
    let read = { DispatchQueue.main.sync(execute: own) }
    let first = read(), lock = NSLock(), sampler = DispatchGroup()
    var done = false, moved = false
    DispatchQueue.global(qos: .userInitiated).async(group: sampler) {
        while !lock.withLock({ done }) {
            if !sameSpot(read(), first) { lock.withLock { moved = true } }
            usleep(20_000)
        }
    }
    usleep(useconds_t(settle * 1_000_000))
    let all = walk()
    lock.withLock { done = true }
    sampler.wait()
    let me = read()
    return moved || !sameSpot(me, first) ? nil : (all, me)
}

func sameSpot(_ a: CGRect?, _ b: CGRect?) -> Bool {
    switch (a, b) {
    case (nil, nil): true
    case let (a?, b?): abs(a.midX - b.midX) < 1
    default: false
    }
}

/// Our own status item's AX frame. Main thread only: AX for our own pid is answered in-process by AppKit on the calling thread (crash 2026-12-07, C2); settledRead hops here.
func ownFrame() -> CGRect? {
    guard let bar = ax(AXUIElementCreateApplication(getpid()), "AXExtrasMenuBar"), let raw = kids(bar as! AXUIElement).first else { return nil }
    return rect(actions(raw).isEmpty ? (kids(raw).first ?? raw) : raw)
}

/// Closed status menus stay in the AX tree at 0×0 (static NSStatusItem.menu), so "open" means "has a size".
func isOpen(_ menu: AXUIElement) -> Bool {
    var s = CGSize.zero
    if let v = ax(menu, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return s.width > 0
}

/// Presses the real item and waits for its menu. nil = not a menu (a panel or a plain click action);
/// the press has already triggered it.
func openMenu(_ item: AXUIElement) -> AXUIElement? {
    AXUIElementSetMessagingTimeout(item, 0.05)  // the press blocks until timeout; shorter = shorter real-menu flash
    press(item)
    AXUIElementSetMessagingTimeout(item, 0)  // back to the global timeout
    for _ in 0..<100 {
        if let m = submenu(item), isOpen(m) { return m }  // a static menu is present while still closed
        usleep(10_000)
    }
    return nil
}

/// Waits up to ~150 ms for the real menu to go away.
func closed(_ menu: AXUIElement) -> Bool {
    for _ in 0..<15 {
        if !isOpen(menu) { return true }
        usleep(10_000)
    }
    return false
}

/// Closes another app's open menu with Escape posted to that app's own event queue, which its
/// menu-tracking loop consumes (AXCancel is advertised on every AXMenu but ignored). Only while it's open.
// ponytail: tiny race — if the menu closes between the check and the post, Escape reaches that app's key window.
func close(_ menu: AXUIElement, of item: AXUIElement) {
    guard isOpen(menu) else { return }
    for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.postToPid(pid(item)) }
    _ = closed(menu)
}

struct Pick {
    let item: AXUIElement
    let path: [Int]  // menu-item indexes from the top menu down
}

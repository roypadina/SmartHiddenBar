import Carbon
import CoreGraphics
import Foundation

// Pure hide decisions (QA harness H3-H10): no NSScreen, UserDefaults, AX, log, Lister.

/// Each item on the bar of its display: parked (off every bar, on no display (stale frame), or anything when our own spot
/// is unknown), right of our icon, or left of it (distance from its own display's right edge, see `fromRight`). `me` is our item's AX frame; items carry their AX frame (one per item).
func barSides(_ items: [(id: String, frame: CGRect)], me: CGRect, screens: [BarScreen])
    -> (right: Set<String>, left: Set<String>, parked: Set<String>) {
    var right = Set<String>(), left = Set<String>(), parked = Set<String>()
    let mine = barDisplay(me.midX, me.minY, screens: screens).map { _ in fromRight(me.midX, me.minY, screens: screens) }
    for (b, f) in items {
        guard let mine, barDisplay(f.midX, f.minY, screens: screens) != nil else { parked.insert(b); continue }
        if fromRight(f.midX, f.minY, screens: screens) < mine { right.insert(b) } else { left.insert(b) }
    }
    return (right, left, parked)
}

/// Bundle ids MenuBarAgent keeps on the bar: us + system owners + visible (minus always-hidden) + running apps with no item seen yet.
func allowList(own: String, visible: Set<String>, always: Set<String>, unseen: Set<String>) -> [String] {
    // System owners too: phase 1 never hides macOS's own items (Now Playing may be bundle-owned, not a system id).
    let system = ["com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver"]
    return Set([own] + system).union(visible.subtracting(always)).union(unseen).sorted()
}

enum HideStep { case skip, release, apply }
/// Where our own item is in the last read.
enum OwnItem { case onBar, parked, notFound }

/// The gate in front of an allow-list apply. `latched` = "do not retry" (`Lister.broken`: activation failed, or our item
/// parked while a list was held); `held` = an allow-list is active and no screen event came in the last 8 s (`Lister.assertion != nil && !burst.recent`); `missing` = our item was not found (or parked with none held) and hiding is already released for it (`Lister.ownMissing`).
func hideStep(disabled: Bool, wanted: Bool, latched: Bool, missing: Bool, held: Bool, ncOpen: Bool, own: OwnItem)
    -> (step: HideStep, latched: Bool, missing: Bool) {
    guard !disabled, wanted, !latched, !ncOpen else { return (.skip, latched, missing) }
    switch own {
    case .onBar: return (.apply, latched, false)
    // Parked while a list is held in steady state = our allow-list (or macOS) hides us: release and wait for the user (PD-1 A), or a retry would loop.
    case .parked where held: return (.release, true, false)
    // Not found (lock screen, display sleep), or parked with no list held (nothing of ours parks us; a transient re-layout):
    // release once, retry on every read until it is back (I5).
    case .parked, .notFound: return (missing ? .skip : .release, latched, true)
    }
}

/// A click on the status item: after a failure it retries instead of flipping.
func clickToggle(hidden: Bool, latched: Bool) -> (hidden: Bool, latched: Bool) {
    latched ? (hidden, false) : (!hidden, latched)
}

/// Our status window (AppKit frame) moved since the last read (`lastMe`, AX frame): the cached left/right split is for the
/// old spot. Compared as distance from each one's own display's right edge (bars are right-aligned), so a display switch
/// alone is not a move; either one on no display = moved (skip the cache, read fresh).
func ownItemMoved(window: CGRect, lastMe: CGRect, screens: [BarScreen]) -> Bool {
    guard let w = screens.first(where: { $0.frame.contains(CGPoint(x: window.midX, y: window.midY)) }),
          barDisplay(lastMe.midX, lastMe.minY, screens: screens) != nil else { return true }
    return abs((w.frame.maxX - window.midX) - fromRight(lastMe.midX, lastMe.minY, screens: screens)) > 1
}

/// Screen-change / wake events (PD-3 B): events less than 3 s apart are one burst. Release at the first event of a burst,
/// and, defensively, at any event that finds a list held (D-07); with the hold-off nothing activates mid-burst except
/// after a user action, which already starts a new burst. Only the burst's last event gets its read, scheduled 3 s after it.
/// Events less than 8 s apart form one chain; the hold-off and the per-event release end 15 s after the chain's first event (PD-5 B, D-20),
/// so a display that flaps every few seconds cannot keep every item shown either.
struct ReapplyBurst {
    private var count = 0, last = -TimeInterval.infinity, start = -TimeInterval.infinity
    mutating func event(at t: TimeInterval, restricted: Bool) -> (release: Bool, token: Int) {
        defer { last = t }
        count += 1
        if t - last >= 8 { start = t }  // a chain's first event: events less than 8 s apart share one 15 s cap (D-20)
        return (t - start < 15 && (t - last >= 3 || restricted), count)  // a burst's first event, or a list held (D-07); nothing past the cap (PD-5 B)
    }
    mutating func due(_ token: Int, at: TimeInterval) -> Bool { token == count }
    /// Inside a burst's window and within 15 s of its chain's first event: no activation until its trailing read.
    func settling(at t: TimeInterval) -> Bool { t - last < 3 && t - start < 15 }
    /// A screen event less than 8 s ago: our own item parked now is that event's re-layout, not our list (K-12).
    func recent(at t: TimeInterval) -> Bool { t - last < 8 }
    /// A user action ends the hold-off at once; the next event starts a new chain and releases (D-07).
    mutating func userAction() { last = -.infinity }
}

/// Serialises bar reads: `ask` = start a read now?; `finished` = start one follow-up read now?
struct ReadGate {
    private var running = false, pending = false
    mutating func ask() -> Bool {
        guard !running else { pending = true; return false }
        running = true; return true
    }
    mutating func finished() -> Bool {
        running = false
        defer { pending = false }
        return pending
    }
}

/// "keyCode:carbonMods" as stored; nil for anything else (corrupt defaults must not trap in `UInt32(…)`).
func parseShortcut(_ s: String?) -> (key: Int, mods: Int)? {
    let p = (s ?? "").split(separator: ":").compactMap { Int($0) }
    guard p.count == 2, (0...0xFFFF).contains(p[0]), (0...Int(UInt32.max)).contains(p[1]) else { return nil }
    return (p[0], p[1])
}

/// The old preset picker value ("hotkey", nil = default ⌃⌥B) as a stored shortcut; "" = off.
func legacyBarShortcut(_ preset: String?) -> String {
    let presets = ["ctrl-opt-b": (kVK_ANSI_B, controlKey | optionKey), "ctrl-opt-cmd-m": (kVK_ANSI_M, controlKey | optionKey | cmdKey),
                   "ctrl-opt-h": (kVK_ANSI_H, controlKey | optionKey), "ctrl-opt-m": (kVK_ANSI_M, controlKey | optionKey)]
    return presets[preset ?? "ctrl-opt-b"].map { "\($0.0):\($0.1)" } ?? ""
}

/// Known-apps bookkeeping: `known` nil = first run (records, nothing fresh). com.apple.* is never tracked.
func freshApps(_ ids: [String], known: [String]?) -> (known: [String], fresh: Set<String>) {
    let seen = Set(ids.filter { !$0.hasPrefix("com.apple.") })
    guard let known else { return (seen.sorted(), []) }
    let fresh = seen.subtracting(known)
    return (Set(known).union(fresh).sorted(), fresh)
}

/// Pids that have shown an item: kept until they exit. `listed` and `ownFound` are unused today (PD-4).
func nextSeen(_ seen: Set<pid_t>, listed: Set<pid_t>, onBar: Set<pid_t>, alive: Set<pid_t>, ownFound: Bool) -> Set<pid_t> {
    seen.union(onBar).intersection(alive)
}

enum ClickAction { case toggle, showBar, hideBar, hideBarThenToggle }
/// Left click on the status item per the display's click mode ("toggle" | "bar" | anything else = cycle).
func clickAction(mode: String, hidden: Bool, barUp: Bool, anyOffBar: Bool) -> ClickAction {
    switch mode {
    case "toggle": return .toggle
    case "bar": return barUp ? .hideBar : .showBar
    default:
        if hidden { return .toggle }
        if !barUp, anyOffBar { return .showBar }
        return .hideBarThenToggle
    }
}

/// Icon-bar membership: parked by macOS, or ours while hidden, or always-hidden while a restriction is held.
func isOffBar(visible: Bool, bundle: String, hidden: Bool, disabled: Bool, denied: Set<String>, restricted: Bool, always: Set<String>) -> Bool {
    !visible || (hidden && !disabled && denied.contains(bundle)) || (restricted && always.contains(bundle))
}

/// Settings window takes activation back once, within 1.5 s, and never after user input.
func mayRetakeFront(done: Bool, elapsed: TimeInterval, sinceInput: TimeInterval, regular: Bool, windowVisible: Bool) -> Bool {
    !done && elapsed < 1.5 && sinceInput > elapsed && regular && windowVisible
}

/// Whether an AX hit-test point (AppKit coordinates) is clear of our own status window `own` (read on main), so the
/// hit test cannot land on our own item. 1 pt of vertical slack: a pointer on the screen's top row reports y = frame.maxY.
func clearOfOwnIcon(_ p: CGPoint, own: CGRect?) -> Bool { !(own?.insetBy(dx: 0, dy: -1).contains(p) ?? false) }

/// The Ko-fi card anchors on our icon only while macOS shows it: AX frame `me` visible on its own display's bar (`barVisibility`).
func cardAnchored(me: CGRect?, screens: [BarScreen]) -> Bool {
    me.map { barVisibility([$0], screens: screens)[0] } ?? false
}

/// Other registered copies of our bundle (paths already symlink-resolved) to unregister from LaunchServices: only when
/// we run from /Applications and LaunchServices resolves elsewhere. Never our own path.
func staleCopies(me: String, resolved: String?, copies: [String]) -> [String] {
    guard resolved != me, me.hasPrefix("/Applications/") else { return [] }
    return copies.filter { $0 != me }
}

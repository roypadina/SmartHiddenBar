import CoreGraphics
import Foundation

// Pure hide decisions (QA harness H3-H5): no NSScreen, UserDefaults, AX, log, Lister.

/// Each item on the bar of its display: parked (off every bar), right of our icon, or left of it (distance from its own
/// display's right edge, see `fromRight`). `me` is our item's AX frame; items carry their AX frame (one per item).
func barSides(_ items: [(id: String, frame: CGRect)], me: CGRect, screens: [BarScreen])
    -> (right: Set<String>, left: Set<String>, parked: Set<String>) {
    var right = Set<String>(), left = Set<String>(), parked = Set<String>()
    let mine = fromRight(me.midX, me.minY, screens: screens)
    for (b, f) in items {
        if !onBar(f.minY, screens: screens) { parked.insert(b) }
        else if fromRight(f.midX, f.minY, screens: screens) < mine { right.insert(b) }
        else { left.insert(b) }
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

/// The gate in front of an allow-list apply. `latched` = "do not retry" (`Lister.broken`); returns the new latch.
func hideStep(disabled: Bool, wanted: Bool, latched: Bool, ncOpen: Bool, own: OwnItem) -> (step: HideStep, latched: Bool) {
    guard !disabled, wanted, !latched, !ncOpen else { return (.skip, latched) }
    // Our own item parked (or gone) = the allow-list is hiding us too: release rather than leave nothing to click.
    guard own == .onBar else { return (.release, true) }
    return (.apply, latched)
}

/// A click on the status item: after a failure it retries instead of flipping.
func clickToggle(hidden: Bool, latched: Bool) -> (hidden: Bool, latched: Bool) {
    latched ? (hidden, false) : (!hidden, latched)
}

/// Our status window (AppKit frame) moved since the last read (`lastMe`, AX frame): the cached left/right split is for the old spot.
func ownItemMoved(window: CGRect, lastMe: CGRect, screens: [BarScreen]) -> Bool { abs(window.midX - lastMe.midX) > 1 }

/// Screen-change / wake events: whether to release the bar now, and whether a delayed read is still due.
struct ReapplyBurst {
    private var count = 0
    mutating func event() -> (release: Bool, token: Int) { count += 1; return (true, count) }
    mutating func due(_ token: Int) -> Bool { true }
}

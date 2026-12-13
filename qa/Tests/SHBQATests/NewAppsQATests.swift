import XCTest
@testable import SHBCore

final class NewAppsQATests: QACase {
    func test_N01_firstInventoryRecordsThenNewAppReportedOnce() {
        let r1 = freshApps(["com.example.a", "com.apple.x"], known: nil)
        XCTAssertEqual(r1.known, ["com.example.a"])
        XCTAssertTrue(r1.fresh.isEmpty)
        let r2 = freshApps(["com.example.a", "com.example.b", "com.apple.y"], known: r1.known)
        XCTAssertEqual(r2.fresh, ["com.example.b"])
        XCTAssertEqual(r2.known, ["com.example.a", "com.example.b"])
        let r3 = freshApps(["com.example.a", "com.example.b", "com.apple.y"], known: r2.known)
        XCTAssertTrue(r3.fresh.isEmpty)
        XCTAssertFalse((r1.known + r2.known + r3.known).contains { $0.hasPrefix("com.apple.") })
    }

    func test_N02_processWhoseItemLeftTheListStaysSeen() {
        let seen = nextSeen([10], listed: [], onBar: [], alive: [10], ownFound: true)
        let unseen = unseenBundles([(id: "com.example.toggler", path: "/Applications/Toggler.app", pid: 10)], seen: seen)
        XCTAssertTrue(seen.contains(10))
        XCTAssertFalse(unseen.contains("com.example.toggler"))
    }

    func test_N03_readWithoutOurItemForgetsNoProcess() {
        XCTAssertEqual(nextSeen([10, 11], listed: [], onBar: [], alive: [10, 11], ownFound: false), [10, 11])
    }

    func test_N04_appleMenuExtraThatRelaunchesIsAllowedAgain() {
        let running: [(id: String, path: String?, pid: pid_t)] = [
            ("com.apple.example.menu", "/System/Applications/Example.app", 21),
            ("com.apple.example.agent", "/System/Library/CoreServices/Agent.app", 22)]
        let got = unseenBundles(running, seen: [], hadItem: ["com.apple.example.menu"])
        evidence("given-running.txt", running.map { "\($0.id) \($0.path ?? "nil") pid \($0.pid)" }.joined(separator: "\n") + "\nhadItem = [com.apple.example.menu]")
        evidence("then-unseen.txt", got.sorted().joined(separator: "\n"))
        XCTAssertTrue(got.contains("com.apple.example.menu"))
        XCTAssertFalse(got.contains("com.apple.example.agent"), "an Apple process that never showed an item must not join the list")
    }

    func test_N05_appleMenuExtraThatShowedAnItemStaysOffTheListWhileSeenOrGone() {
        let menu = ["com.apple.example.menu"]
        let a = unseenBundles([("com.apple.example.menu", "/System/Applications/Example.app", 21)], seen: [21], hadItem: Set(menu))
        let b = unseenBundles([], seen: [], hadItem: Set(menu))
        let c = unseenBundles([("com.example.tool", "/Users/u/Applications/Tool.app", 30)], seen: [], hadItem: ["com.example.tool"])
        evidence("then-unseen.txt", "a (seen pid 21): \(a.sorted())\nb (not running): \(b.sorted())\nc (non-Apple outside /Applications): \(c.sorted())")
        XCTAssertEqual(a, [], "a seen process must not be allowed again")
        XCTAssertEqual(b, [], "an extra that quit must not stay on the list")
        XCTAssertEqual(c, [], "only com.apple.* bundles are re-added through hadItem (others: PD-4 A)")
    }
}

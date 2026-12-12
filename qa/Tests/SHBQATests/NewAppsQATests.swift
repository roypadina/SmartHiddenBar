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

    func test_N02_processWhoseItemLeftTheListIsUnseenAgain() {
        let seen = nextSeen([10], listed: [], onBar: [], alive: [10], ownFound: true)
        let unseen = unseenBundles([(id: "com.example.toggler", path: "/Applications/Toggler.app", pid: 10)], seen: seen)
        knownBug("N-02", "PD-4 open") {
            XCTAssertFalse(seen.contains(10))
            XCTAssertTrue(unseen.contains("com.example.toggler"))
        }
    }

    func test_N03_readWithoutOurItemForgetsNoProcess() {
        XCTAssertEqual(nextSeen([10, 11], listed: [], onBar: [], alive: [10, 11], ownFound: false), [10, 11])
    }
}

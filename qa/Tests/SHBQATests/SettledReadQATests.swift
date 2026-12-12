import XCTest
@testable import SHBCore

final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var main: [Bool] = []
    func note() { let m = Thread.isMainThread; lock.withLock { main.append(m) } }
    var all: [Bool] { lock.withLock { main } }
}
final class Box<T>: @unchecked Sendable { var value: T?; init() {} }

final class SettledReadQATests: QACase {
    /// Calls `settledRead` from a background queue while the test's main thread serves the run loop (the app's pattern).
    private func read(_ bar: Bar, own: (() -> CGRect?)? = nil, walk: @escaping @Sendable () -> Int) -> (Int, CGRect?)? {
        let out = Box<(Int, CGRect?)?>()
        let f = own ?? { bar.own() }
        offMain(self) { out.value = .some(settledRead(walk, f, settle: 0.1)) }
        return out.value ?? nil
    }

    func test_T01_ownFrameIsReadOnlyOnTheMainThread() {
        let bar = Bar(2929), calls = Calls()
        _ = read(bar, own: { calls.note(); return bar.own() }) { usleep(60_000); return 1 }
        let seen = calls.all
        if seen.count < 3 { XCTFail("HARNESS: own called \(seen.count) times") }
        XCTAssertTrue(seen.allSatisfy { $0 }, "own called off the main thread: \(seen)")
    }

    func test_T02_stillBarGivesWalkAndFrameMovedBarGivesReread() {
        let bar = Bar(2929)
        let a = read(bar) { usleep(50_000); return 7 }
        XCTAssertEqual(a?.0, 7)
        XCTAssertEqual(a?.1?.minX, 2929)
        let b = read(bar) { bar.move(3289); usleep(50_000); return 7 }
        XCTAssertNil(b)
    }

    func test_T03_wholePointMoveMeansReread() {
        let bar1 = Bar(3000)
        let one = read(bar1) { bar1.move(3001); usleep(50_000); return 7 }
        XCTAssertNil(one)
        let bar2 = Bar(3000)
        let half = read(bar2) { bar2.move(3000.5); usleep(50_000); return 7 }
        XCTAssertEqual(half?.0, 7)
    }

    func test_T05_readsNeverOverlapAndFoldIntoOneFollowUp() {
        var g = ReadGate()
        if !g.ask() { XCTFail("HARNESS: first read refused") }
        let started = (0..<3).filter { _ in g.ask() }.count
        let followUp = g.finished()
        XCTAssertEqual(started, 0)
        XCTAssertTrue(followUp)
    }

    func test_T06_finishedReadWithNothingAskedStartsNoFollowUp() {
        var g = ReadGate()
        XCTAssertTrue(g.ask())
        XCTAssertFalse(g.finished())
        XCTAssertTrue(g.ask())
    }

    func test_T07_readsAskedDuringAFollowUpFoldIntoOneMore() {
        var g = ReadGate()
        XCTAssertTrue(g.ask())
        XCTAssertFalse(g.ask())
        XCTAssertTrue(g.finished())
        XCTAssertTrue(g.ask())
        XCTAssertFalse(g.ask())
        XCTAssertFalse(g.ask())
        XCTAssertTrue(g.finished())
        XCTAssertTrue(g.ask())
        XCTAssertFalse(g.finished())
    }

    func test_T08_barHitTestPointOverOwnIconIsNeverSentToAccessibility() {
        let own = CGRect(x: 1100, y: 958, width: 22, height: 24)
        let probes: [(String, CGPoint, CGRect?)] = [("a-centre", CGPoint(x: 1111, y: 970), own), ("b-left-edge", CGPoint(x: 1100, y: 970), own),
                                                    ("c-probe-20pt", CGPoint(x: 1105, y: 970), own), ("d-28pt-right", CGPoint(x: 1150, y: 970), own),
                                                    ("e-no-window", CGPoint(x: 1111, y: 970), nil)]
        evidence("given-own-frame.txt", "own status window (AppKit) = \(own)\nprobes: \(probes.map { "\($0.0)=\($0.1)" })")
        let got = probes.map { clearOfOwnIcon($0.1, own: $0.2) }
        evidence("then-clear.txt", zip(probes, got).map { "\($0.0.0): \($0.1)" }.joined(separator: "\n"))
        XCTAssertFalse(got[0], "centre of our icon is hit-tested")
        XCTAssertFalse(got[1], "left edge of our icon is hit-tested")
        XCTAssertFalse(got[2], "+20 pt probe over our icon is hit-tested")
        XCTAssertTrue(got[3])
        XCTAssertTrue(got[4])
    }

    func test_T11_pointerOnTheTopPixelRowOverOurIconIsNotHitTestedEither() {
        let own = CGRect(x: 1100, y: 958, width: 22, height: 24)
        let top = clearOfOwnIcon(CGPoint(x: 1111, y: 982), own: own), above = clearOfOwnIcon(CGPoint(x: 1111, y: 990), own: own)
        evidence("then-clear.txt", "top row (1111, 982): \(top)\n9 pt above (1111, 990): \(above)")
        XCTAssertFalse(top, "a pointer at the screen's top edge (y == frame.maxY) over our icon is hit-tested")
        XCTAssertTrue(above, "a display stacked above must keep its clicks")
    }
}

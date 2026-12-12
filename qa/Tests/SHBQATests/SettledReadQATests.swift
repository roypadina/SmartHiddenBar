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
        knownBug("T-03", "PD-2 open") { XCTAssertNil(one) }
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
}

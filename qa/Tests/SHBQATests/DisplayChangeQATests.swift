import XCTest
@testable import SHBCore

final class DisplayChangeQATests: QACase {
    private func window(midX: CGFloat) -> CGRect { CGRect(x: midX - 11, y: 958, width: 22, height: 24) }
    private func ax(midX: CGFloat) -> CGRect { CGRect(x: midX - 11, y: 0, width: 22, height: 24) }

    func test_D01_dragOfOurIconInvalidatesTheCache() {
        let s = Screens.single
        XCTAssertTrue(ownItemMoved(window: window(midX: 1151), lastMe: ax(midX: 1111), screens: s))
        XCTAssertFalse(ownItemMoved(window: window(midX: 1112), lastMe: ax(midX: 1111), screens: s))
        // sideBySide: last on the built-in bar 364 pt from its edge, now on the external display 404 pt from its edge
        XCTAssertTrue(ownItemMoved(window: window(midX: 4072 - 404), lastMe: ax(midX: 1512 - 364), screens: Screens.sideBySide))
    }

    func test_D02_displaySwitchAloneIsNotADrag() {
        let moved = ownItemMoved(window: window(midX: 3708), lastMe: ax(midX: 1148), screens: Screens.sideBySide)
        knownBug("D-02", "C3 raw x compared") { XCTAssertFalse(moved) }
    }

    func test_D03_burstReleasesOnceAndReadsOnce() {
        var b = ReapplyBurst()
        var releases = 0, reads = 0
        var tokens = [Int]()
        func e() { let r = b.event(); tokens.append(r.token); if r.release { releases += 1 } }
        func r(_ i: Int) { if b.due(tokens[i]) { reads += 1 } }
        // e(0) e(.4) e(.9) r0(1.0) r1(1.4) e(1.5) r2(1.9) e(2.2) r3(2.5) e(2.9) r4(3.2) r5(3.9)
        e(); e(); e(); r(0); r(1); e(); r(2); e(); r(3); e(); r(4); r(5)
        knownBug("D-03", "C4 bursts") {
            XCTAssertEqual(releases, 1)
            XCTAssertEqual(reads, 1)
        }
    }

    func test_D04_singleChangeReleasesAndReads() {
        var b = ReapplyBurst()
        let ev = b.event()
        XCTAssertTrue(ev.release)
        XCTAssertTrue(b.due(ev.token))
    }

    func test_D05_changesApartAreTwoFullCycles() {
        var b = ReapplyBurst()
        var releases = 0, reads = 0
        for _ in 0..<2 {
            let ev = b.event()
            if ev.release { releases += 1 }
            if b.due(ev.token) { reads += 1 }
        }
        XCTAssertEqual(releases, 2)
        XCTAssertEqual(reads, 2)
    }
}

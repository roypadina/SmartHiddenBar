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
        XCTAssertFalse(moved)
    }

    func test_D08_lastOwnFrameOnNoDisplayCountsAsMoved() {
        // lastMe midX -300 is on no display; its garbage distance 300 would equal the window's 300 from the primary's edge
        XCTAssertTrue(ownItemMoved(window: window(midX: 1212), lastMe: ax(midX: -300), screens: Screens.sideBySide))
    }

    func test_D14_windowOnNoDisplayCountsAsMoved() {
        // window centre above every display (AppKit y 5000); lastMe on the primary bar 364 from its edge, same raw x
        XCTAssertTrue(ownItemMoved(window: CGRect(x: 1137, y: 5000, width: 22, height: 24), lastMe: ax(midX: 1148), screens: Screens.sideBySide))
    }

    func test_D09_dragOnTheExternalDisplayAfterASwitchIsStillAMove() {
        // last read: built-in bar, 364 from its edge; now on the external display, 300 from its edge
        XCTAssertTrue(ownItemMoved(window: window(midX: 4072 - 300), lastMe: ax(midX: 1512 - 364), screens: Screens.sideBySide))
    }

    func test_D03_burstReleasesOnceAndReadsOnce() {
        var b = ReapplyBurst()
        var releases = 0, reads = 0
        var tokens = [Int]()
        // the first release drops the list; nothing activates in this replay, so only the first event finds one held
        func e(_ t: TimeInterval) { let r = b.event(at: t, restricted: tokens.isEmpty); tokens.append(r.token); if r.release { releases += 1 } }
        func r(_ i: Int, _ t: TimeInterval) { if b.due(tokens[i], at: t) { reads += 1 } }
        e(0); e(0.4); e(0.9); e(1.5); e(2.2); e(2.9); r(0, 3.0); r(1, 3.4); r(2, 3.9); r(3, 4.5); r(4, 5.2); r(5, 5.9)
        XCTAssertEqual(releases, 1)
        XCTAssertEqual(reads, 1)
    }

    func test_D04_singleChangeReleasesAndReads() {
        var b = ReapplyBurst()
        let ev = b.event(at: 0, restricted: false)
        XCTAssertTrue(ev.release)
        XCTAssertTrue(b.due(ev.token, at: 3))
    }

    func test_D05_changesApartAreTwoFullCycles() {
        var b = ReapplyBurst()
        var releases = 0, reads = 0
        for t: TimeInterval in [0, 4] {
            let ev = b.event(at: t, restricted: false)
            if ev.release { releases += 1 }
            if b.due(ev.token, at: t + 3) { reads += 1 }
        }
        XCTAssertEqual(releases, 2)
        XCTAssertEqual(reads, 2)
    }

    func test_D06_eventsOneToThreeSecondsApartAreOneBurst() {
        var b = ReapplyBurst()
        var reads = [TimeInterval]()
        let t0 = b.event(at: 0, restricted: true), t1 = b.event(at: 1.6, restricted: true)
        if b.due(t0.token, at: 3) { reads.append(3) }
        let t2 = b.event(at: 3.8, restricted: true)
        if b.due(t1.token, at: 4.6) { reads.append(4.6) }
        if b.due(t2.token, at: 6.8) { reads.append(6.8) }
        XCTAssertEqual(reads.count, 1)
        XCTAssertGreaterThanOrEqual(reads.first ?? 0, 6.8)
    }

    func test_D07_everyEventWhileRestrictedReleases() {
        var b = ReapplyBurst()
        _ = b.event(at: 0, restricted: false)
        // a list is activated at t = 0.8 (only after a user action now; defensively tested): the next event holds a restriction
        XCTAssertTrue(b.event(at: 1.2, restricted: true).release)
    }

    func test_D10_midBurstEventWithNoListHeldDoesNotRelease() {
        var b = ReapplyBurst()
        XCTAssertTrue(b.event(at: 0, restricted: false).release)
        XCTAssertFalse(b.event(at: 1.0, restricted: false).release)
    }

    func test_D11_eventsExactlyThreeSecondsApartAreTwoBursts() {
        var b = ReapplyBurst()
        XCTAssertTrue(b.event(at: 0, restricted: false).release)
        XCTAssertTrue(b.event(at: 3.0, restricted: false).release)
    }

    func test_D12_noActivationUntilThreeSecondsAfterLastEvent() {
        var b = ReapplyBurst()
        XCTAssertFalse(b.settling(at: 0))  // a Mac that never had a screen change hides at once
        _ = b.event(at: 0, restricted: false)
        _ = b.event(at: 1.5, restricted: false)
        XCTAssertTrue(b.settling(at: 4.4))
        XCTAssertFalse(b.settling(at: 4.5))
    }

    func test_D13_userActionEndsHoldOffAndNextEventReArms() {
        var b = ReapplyBurst()
        _ = b.event(at: 0, restricted: false)
        _ = b.event(at: 1.0, restricted: false)
        XCTAssertTrue(b.settling(at: 1.1))
        b.userAction()
        XCTAssertFalse(b.settling(at: 1.1))
        XCTAssertTrue(b.event(at: 1.5, restricted: true).release)
        XCTAssertTrue(b.settling(at: 1.6))
    }
}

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

    func test_D15_flappingDisplayHoldsHidingOffForAtMostFifteenSeconds() {
        var b = ReapplyBurst()
        for t in stride(from: 0.0, through: 14, by: 2) { _ = b.event(at: t, restricted: false) }
        let inside = b.settling(at: 14.5)
        _ = b.event(at: 16, restricted: false)
        let past = b.settling(at: 16.5)
        evidence("given-events.txt", "events at t = 0, 2, ..., 14, 16 (none restricted)")
        evidence("then-settling.txt", "settling(14.5) = \(inside)\nsettling(16.5) = \(past)")
        XCTAssertTrue(inside)
        XCTAssertFalse(past, "burst started at 0 is past its 15 s cap at 16.5")
    }

    func test_D16_pastTheBurstCapAnEventNoLongerReleasesAHeldList() {
        var b = ReapplyBurst()
        _ = b.event(at: 0, restricted: false)
        _ = b.event(at: 2, restricted: false)
        let inside = b.event(at: 4, restricted: true).release
        for t in stride(from: 6.0, through: 16, by: 2) { _ = b.event(at: t, restricted: false) }
        let past = b.event(at: 18, restricted: true).release
        evidence("given-events.txt", "events 0, 2 (none); 4 (list held); 6..16 (none); 18 (list held)")
        evidence("then-release.txt", "t=4 release = \(inside)\nt=18 release = \(past)")
        XCTAssertTrue(inside)
        XCTAssertFalse(past, "past the cap a held list stays held")
    }

    func test_D17_aNewBurstStartsItsOwnCap() {
        var b = ReapplyBurst()
        for t in stride(from: 0.0, through: 20, by: 2) { _ = b.event(at: t, restricted: false) }
        let release = b.event(at: 30, restricted: false).release
        let settling = b.settling(at: 31)
        evidence("given-events.txt", "events every 2 s 0..20, then t = 30")
        evidence("then-result.txt", "t=30 release = \(release)\nsettling(31) = \(settling)")
        XCTAssertTrue(release)
        XCTAssertTrue(settling)
    }

    func test_D18_afterAUserActionTheNextEventStartsANewBurstAndReleases() {
        var b = ReapplyBurst()
        _ = b.event(at: 0, restricted: false)
        _ = b.event(at: 1.0, restricted: false)
        b.userAction()
        let release = b.event(at: 1.5, restricted: false).release
        evidence("given-events.txt", "events 0, 1.0; userAction(); event 1.5 (no list held)")
        evidence("then-release.txt", "release = \(release)")
        XCTAssertTrue(release)
    }

    func test_D19_theBurstCapEndsExactlyFifteenSecondsAfterTheFirstEvent() {
        var b = ReapplyBurst()
        for t in stride(from: 0.0, through: 14, by: 2) { _ = b.event(at: t, restricted: false) }
        _ = b.event(at: 14.9, restricted: false)
        let inside = b.settling(at: 14.95)
        let release = b.event(at: 15.0, restricted: true).release
        let settling = b.settling(at: 15.0)
        evidence("given-events.txt", "events 0, 2, ..., 14, 14.9 (none held); event 15.0 (list held)")
        evidence("then-result.txt", "settling(14.95) = \(inside)\nt=15.0 release = \(release)\nsettling(15.0) = \(settling)")
        XCTAssertTrue(inside)
        XCTAssertFalse(release, "15.0 is the cap: a held list stays held")
        XCTAssertFalse(settling)
    }

    func test_D21_insideAChainsFifteenSecondsEachBurstStillReleases() {
        var b = ReapplyBurst()
        var rel = [Bool]()
        for t: TimeInterval in [0, 4, 8, 12] { rel.append(b.event(at: t, restricted: false).release) }
        evidence("given-events.txt", "events 0, 4, 8, 12 (no list held)")
        evidence("then-release.txt", "release = \(rel)")
        XCTAssertEqual(rel, [true, true, true, true])
    }

    func test_D22_pastAChainsFifteenSecondsNoActivationIsHeldOff() {
        var b = ReapplyBurst()
        for t: TimeInterval in [0, 4, 8, 12, 13.5] { _ = b.event(at: t, restricted: false) }
        let inside = b.settling(at: 14.9), past = b.settling(at: 15.5)
        evidence("given-events.txt", "events 0, 4, 8, 12, 13.5 (no list held)")
        evidence("then-settling.txt", "settling(14.9) = \(inside)\nsettling(15.5) = \(past)")
        XCTAssertTrue(inside)
        XCTAssertFalse(past, "15.5 is past the chain's 15 s, although the last event was 2 s ago")
    }

    func test_D23_anEventEightSecondsAfterThePreviousStartsANewChain() {
        var a = ReapplyBurst(), c = ReapplyBurst()
        for t: TimeInterval in [0, 4, 8, 12] { _ = a.event(at: t, restricted: false); _ = c.event(at: t, restricted: false) }
        let gap8 = a.event(at: 20.0, restricted: true).release, settling = a.settling(at: 21)
        let gap79 = c.event(at: 19.9, restricted: true).release
        evidence("given-events.txt", "two bursts, events 0, 4, 8, 12; then 20.0 (gap 8.0) and 19.9 (gap 7.9), list held")
        evidence("then-result.txt", "20.0 release = \(gap8), settling(21) = \(settling)\n19.9 release = \(gap79)")
        XCTAssertTrue(gap8)
        XCTAssertTrue(settling)
        XCTAssertFalse(gap79, "7.9 s after the previous event is the same chain, 19.9 s in")
    }
}

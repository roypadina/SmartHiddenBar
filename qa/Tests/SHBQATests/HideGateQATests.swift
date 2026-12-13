import XCTest
@testable import SHBCore

final class HideGateQATests: QACase {
    private func step(_ latched: Bool, _ own: OwnItem, missing: Bool = false, wanted: Bool = true, held: Bool = false)
        -> (step: HideStep, latched: Bool, missing: Bool) {
        hideStep(disabled: false, wanted: wanted, latched: latched, missing: missing, held: held, ncOpen: false, own: own)
    }

    func test_K01_hidingComesBackOnFirstReadThatFindsOurItem() {
        // Sequence 1: not found, then on the bar 5 s later.
        var r = step(false, .notFound)
        r = step(r.latched, .onBar, missing: r.missing)
        let first = r.step
        // Sequence 2: a wake clears the latch; three reads without our item, then it is back.
        r = (.skip, false, false)
        for _ in 0..<3 { r = step(r.latched, .notFound, missing: r.missing) }
        r = step(r.latched, .onBar, missing: r.missing)
        let second = r.step
        XCTAssertEqual(first, .apply)
        XCTAssertEqual(second, .apply)
    }

    func test_K06_missingOwnItemReleasesOncePerTransition() {
        var latched = false, missing = false, releases = 0
        for _ in 0..<10 {
            let r = step(latched, .notFound, missing: missing)
            if r.step == .release { releases += 1 }
            latched = r.latched
            missing = r.missing
        }
        XCTAssertEqual(releases, 1)
    }

    func test_K02_noAllowListHeldWhileOurItemIsNotOnTheBar() {
        let r1 = step(false, .notFound)
        XCTAssertEqual(r1.step, .release)
        XCTAssertNotEqual(step(r1.latched, .notFound, missing: r1.missing).step, .apply)
    }

    func test_K03_failedActivationIsNotRetriedByThePoll() {
        var latched = true
        for _ in 0..<3 {
            let r = step(latched, .onBar)
            XCTAssertEqual(r.step, .skip)
            latched = r.latched
        }
        XCTAssertTrue(latched)
    }

    func test_K04_parkedOwnItemReleasesAndWaitsForUser() {
        let r1 = step(false, .parked, held: true)
        XCTAssertEqual(r1.step, .release)
        let r2 = step(r1.latched, .onBar)
        XCTAssertEqual(r2.step, .skip)
        XCTAssertTrue(r2.latched)
    }

    func test_K05_clickWhileLatchedRetriesWithoutFlipping() {
        let c = clickToggle(hidden: true, latched: true)
        XCTAssertTrue(c.hidden)
        XCTAssertFalse(c.latched)
        XCTAssertFalse(clickToggle(hidden: true, latched: false).hidden)
    }

    func test_K07_missingWhileLatchedByFailedActivationStaysLatchedAndQuiet() {
        let r = step(true, .notFound)
        XCTAssertEqual(r.step, .skip)
        XCTAssertTrue(r.latched)
    }

    func test_K08_parkedAfterNotFoundStillLatches() {
        let r1 = step(false, .notFound)
        XCTAssertEqual(r1.step, .release)
        XCTAssertTrue(r1.missing)
        let r2 = step(r1.latched, .parked, missing: r1.missing, held: true)
        XCTAssertEqual(r2.step, .release)
        XCTAssertTrue(r2.latched)
        XCTAssertFalse(r2.missing)
    }

    func test_K09_notWantedChangesNothingThenApplyClearsMissing() {
        let r1 = step(false, .onBar, missing: true, wanted: false)
        XCTAssertEqual(r1.step, .skip)
        XCTAssertTrue(r1.missing)
        let r2 = step(r1.latched, .onBar, missing: r1.missing)
        XCTAssertEqual(r2.step, .apply)
        XCTAssertFalse(r2.missing)
    }

    func test_K10_parkedWithNoListHeldIsATransientLikeNotFound() {
        let r1 = step(false, .parked)
        XCTAssertEqual(r1.step, .release)
        let r2 = step(r1.latched, .onBar, missing: r1.missing)
        XCTAssertFalse(r1.latched)
        XCTAssertEqual(r2.step, .apply)
    }

    func test_K11_parkedWithNoListHeldReleasesOnceNotEveryPoll() {
        var latched = false, missing = false, releases = 0
        for _ in 0..<10 {
            let r = step(latched, .parked, missing: missing)
            if r.step == .release { releases += 1 }
            latched = r.latched; missing = r.missing
        }
        XCTAssertEqual(releases, 1)
        XCTAssertFalse(latched)
        XCTAssertEqual(step(latched, .onBar, missing: missing).step, .apply)
    }
}

import XCTest
@testable import SHBCore

final class HideGateQATests: QACase {
    private func step(_ latched: Bool, _ own: OwnItem) -> (step: HideStep, latched: Bool) {
        hideStep(disabled: false, wanted: true, latched: latched, ncOpen: false, own: own)
    }

    func test_K01_hidingComesBackOnFirstReadThatFindsOurItem() {
        // Sequence 1: not found, then on the bar 5 s later.
        var r = step(false, .notFound)
        r = step(r.latched, .onBar)
        let first = r.step
        // Sequence 2: a wake clears the latch; three reads without our item, then it is back.
        r = (.skip, false)
        for _ in 0..<3 { r = step(r.latched, .notFound) }
        r = step(r.latched, .onBar)
        let second = r.step
        knownBug("K-01", "C1 latch") {
            XCTAssertEqual(first, .apply)
            XCTAssertEqual(second, .apply)
        }
    }

    func test_K06_missingOwnItemReleasesOncePerTransition() {
        var latched = false, releases = 0
        for _ in 0..<10 {
            let r = step(latched, .notFound)
            if r.step == .release { releases += 1 }
            latched = r.latched
        }
        XCTAssertEqual(releases, 1)
    }

    func test_K02_noAllowListHeldWhileOurItemIsNotOnTheBar() {
        let r1 = step(false, .notFound)
        XCTAssertEqual(r1.step, .release)
        XCTAssertNotEqual(step(r1.latched, .notFound).step, .apply)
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
        let r1 = step(false, .parked)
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
}

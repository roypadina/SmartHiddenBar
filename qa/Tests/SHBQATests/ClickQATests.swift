import XCTest
@testable import SHBCore

final class ClickQATests: QACase {
    func test_X03_cycleClick() {
        func a(_ m: String, hidden: Bool = false, up: Bool = false, off: Bool = false) -> ClickAction {
            clickAction(mode: m, hidden: hidden, barUp: up, anyOffBar: off)
        }
        XCTAssertEqual(a("cycle", hidden: true), .toggle)
        XCTAssertEqual(a("cycle", off: true), .showBar)
        XCTAssertEqual(a("cycle", off: false), .hideBarThenToggle)
        XCTAssertEqual(a("cycle", up: true, off: true), .hideBarThenToggle)
        XCTAssertEqual(a("toggle"), .toggle)
        XCTAssertEqual(a("bar", up: true), .hideBar)
        XCTAssertEqual(a("bar", up: false), .showBar)
    }

    func test_X04_retakeFrontOnce() {
        func m(done: Bool = false, _ e: Double, _ i: Double, regular: Bool = true, visible: Bool = true) -> Bool {
            mayRetakeFront(done: done, elapsed: e, sinceInput: i, regular: regular, windowVisible: visible)
        }
        XCTAssertTrue(m(0.5, 3))
        XCTAssertFalse(m(0.5, 0.2))
        XCTAssertFalse(m(1.6, 3))
        XCTAssertFalse(m(done: true, 0.5, 3))
        XCTAssertFalse(m(0.5, 3, regular: false))
        XCTAssertFalse(m(0.5, 3, visible: false))
    }

    func test_X06_iconBarListsWhatIsOffBar() {
        let denied: Set<String> = ["b"], always: Set<String> = ["e"]
        func off(_ id: String, visible: Bool = true, hidden: Bool = true, disabled: Bool = false, restricted: Bool = false) -> Bool {
            isOffBar(visible: visible, bundle: id, hidden: hidden, disabled: disabled, denied: denied, restricted: restricted, always: always)
        }
        XCTAssertTrue(off("a", visible: false))
        XCTAssertTrue(off("b"))
        XCTAssertFalse(off("b", hidden: false))
        XCTAssertFalse(off("b", disabled: true))
        XCTAssertTrue(off("e", restricted: true))
        XCTAssertFalse(off("e", restricted: false))
        XCTAssertFalse(off("g"))
    }

    func test_X05_staleDuplicatesAreUnregisteredOnlyFromTheRealInstall() {
        let p = "/Applications/Example.app", build = "/Volumes/Build/Example.app", old = "/Applications/Old/Example.app"
        let copies = [p, build, old]
        let a = staleCopies(me: p, resolved: p, copies: copies)
        let b = staleCopies(me: p, resolved: build, copies: copies)
        let c = staleCopies(me: p, resolved: nil, copies: copies)
        let d = staleCopies(me: build, resolved: p, copies: copies)
        evidence("given-copies.txt", "me = \(p)\ncopies = \(copies)")
        evidence("then-stale.txt", "a (LS = me): \(a)\nb (LS = build): \(b)\nc (LS = nil): \(c)\nd (run from build, LS = P): \(d)")
        XCTAssertEqual(a, [])
        XCTAssertEqual(Set(b), [build, old]); XCTAssertFalse(b.contains(p))
        XCTAssertEqual(Set(c), [build, old]); XCTAssertFalse(c.contains(p))
        XCTAssertEqual(d, [])
    }

    func test_X11_kofiCardAnchorsOnOurIconOnWhicheverDisplayShowsIt() {
        let sizeOf = { (x: CGFloat, y: CGFloat) in CGRect(x: x, y: y, width: 22, height: 24) }
        let a = cardAnchored(me: sizeOf(-200, 0), screens: Screens.leftExt)
        let b = cardAnchored(me: sizeOf(3000, 458), screens: Screens.notchSecondary)
        let c = cardAnchored(me: sizeOf(1100, 0), screens: Screens.single)
        let d = cardAnchored(me: sizeOf(0, 982), screens: Screens.single)
        let e = cardAnchored(me: nil, screens: Screens.single)
        evidence("then-anchored.txt", "a leftExt (-200,0): \(a)\nb notchSecondary (3000,458): \(b)\nc single (1100,0): \(c)\nd single parked (0,982): \(d)\ne nil: \(e)")
        XCTAssertTrue(a, "left display's bar")
        XCTAssertFalse(b, "behind the secondary display's notch")
        XCTAssertTrue(c)
        XCTAssertFalse(d)
        XCTAssertFalse(e)
    }

    func test_X13_kofiCardJudgesOurIconAgainstTheNotchOfTheDisplayItIsOn() {
        let f = { (x: CGFloat, y: CGFloat) in CGRect(x: x, y: y, width: 22, height: 24) }
        let a = cardAnchored(me: f(100, -1440), screens: Screens.stacked)
        let b = cardAnchored(me: f(100, 0), screens: Screens.stacked)
        let c = cardAnchored(me: f(3500, 458), screens: Screens.notchSecondary)
        evidence("then-anchored.txt", "a stacked display's bar (100,-1440): \(a)\nb stacked, primary bar behind its notch (100,0): \(b)\nc notchSecondary right of its notch (3500,458): \(c)")
        XCTAssertTrue(a, "the stacked display has no notch: x 100 is on its bar")
        XCTAssertFalse(b, "behind the primary's notch (start 860)")
        XCTAssertTrue(c, "right of the secondary display's notch (start 3420)")
    }
}

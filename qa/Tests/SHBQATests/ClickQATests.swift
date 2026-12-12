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
}

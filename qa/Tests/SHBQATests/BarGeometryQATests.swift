import XCTest
@testable import SHBCore

final class BarGeometryQATests: QACase {
    func test_G01_sideIsDecidedFromOwnDisplaysRightEdge() {
        let s = Screens.sideBySide
        let own = fromRight(3708, -458, screens: s)
        XCTAssertEqual(own, 364)
        let right = fromRight(1212, 0, screens: s), left = fromRight(1012, 0, screens: s)
        XCTAssertEqual(right, 300)
        XCTAssertEqual(left, 500)
        XCTAssertLessThan(right, own)
        XCTAssertGreaterThan(left, own)
    }

    func test_G02_onBarWithinTopEdgeSlack() {
        let sbs = Screens.sideBySide, st = Screens.stacked
        for y: CGFloat in [0, 2, 9, -458, -449] { XCTAssertTrue(onBar(y, screens: sbs), "sideBySide y=\(y)") }
        for y: CGFloat in [10, -2, 982] { XCTAssertFalse(onBar(y, screens: sbs), "sideBySide y=\(y)") }
        XCTAssertTrue(onBar(-1440, screens: st))
        XCTAssertFalse(onBar(982, screens: st))
        XCTAssertFalse(onBar(10, screens: st))
    }
}

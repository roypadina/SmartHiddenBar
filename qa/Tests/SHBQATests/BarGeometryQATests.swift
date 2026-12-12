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

    func test_G03_everyItemLandsInExactlyOneSidePerDisplay() {
        func item(_ id: String, _ x: CGFloat, _ y: CGFloat) -> (id: String, frame: CGRect) { ("com.example.\(id)", CGRect(x: x, y: y, width: 22, height: 24)) }
        let me = CGRect(x: 3697, y: -458, width: 22, height: 24)
        let items = [item("a", 1197, 0), item("b", 997, 0), item("c", 3857, -458), item("d", 3357, -458), item("p", 0, 982),
                     item("split", 3907, -458), item("split", 3257, -458)]
        let s = barSides(items, me: me, screens: Screens.sideBySide)
        XCTAssertEqual(s.right, ["com.example.a", "com.example.c", "com.example.split"])
        XCTAssertEqual(s.left, ["com.example.b", "com.example.d", "com.example.split"])
        XCTAssertEqual(s.parked, ["com.example.p"])
    }

    func test_G04_itemMatchingNoDisplayIsNotClassedLeft() {
        let me = CGRect(x: 2145, y: 0, width: 30, height: 24)  // midX 2160, 400 from the primary's edge
        let stale = CGRect(x: -715, y: 0, width: 30, height: 24)  // y of the primary bar, x on the left display (bar at y 200)
        let s = barSides([("com.example.stale", stale)], me: me, screens: Screens.leftLow)
        knownBug("G-04", "suspected AX.swift fromRight no-match") { XCTAssertFalse(s.left.contains("com.example.stale")) }
    }
}

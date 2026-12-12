import XCTest
@testable import SHBCore

final class VisibilityQATests: QACase {
    private func frames(_ pts: [(CGFloat, CGFloat)]) -> [CGRect] { pts.map { CGRect(x: $0.0, y: $0.1, width: 30, height: 24) } }

    func test_V01_notchStackedAndParkedAreNotVisible() {
        let f = frames([(1400, 0), (1360, 0), (1350, 0), (700, 0), (0, 982)])
        XCTAssertEqual(barVisibility(f, screens: Screens.single), [true, true, false, false, false])
    }

    func test_V02_itemsOnLeftDisplayBarAreVisible() {
        let f = frames([(2400, 0), (-200, 0), (-260, 0)])
        let v = barVisibility(f, screens: Screens.leftExt)
        XCTAssertEqual(v, [true, true, true])
    }

    func test_V03_notchRuleUsesTheItemsOwnDisplay() {
        let f = frames([(3900, 458), (3000, 458), (300, 0)])
        let v = barVisibility(f, screens: Screens.notchSecondary)
        XCTAssertEqual(v, [true, false, true])
    }

    func test_V04_stackedOnlyAgainstOwnDisplaysItems() {
        let f = frames([(1310, -1440), (1300, 0)])  // B on the upper display's bar, A on the primary's
        let v = barVisibility(f, screens: Screens.stacked)
        XCTAssertEqual(v, [true, true])
    }

    func test_V05_itemsRightOfASecondaryNotchStayVisible() {
        let f = frames([(3900, 458), (3700, 458)])  // both right of the notch start 3420, not overlapping
        XCTAssertEqual(barVisibility(f, screens: Screens.notchSecondary), [true, true])
    }

    func test_V06_itemOnABarByYButOnNoDisplayByXIsNotVisible() {
        // (2700, 0): right of every display; (-715, 0): the left display by x, but its bar is at y 200
        XCTAssertEqual(barVisibility(frames([(2700, 0), (-715, 0)]), screens: Screens.leftLow), [false, false])
    }

    func test_V07_notchStartIsGlobalWhetherReportedGlobalOrLocal() {
        let ext = CGRect(x: 524, y: -982, width: 1512, height: 982)  // MacBook centred under a 2560-pt primary
        XCTAssertEqual(notchStart(CGRect(x: 1374, y: 0, width: 662, height: 38), frame: ext), 1374)  // global
        XCTAssertEqual(notchStart(CGRect(x: 850, y: 0, width: 662, height: 38), frame: ext), 1374)  // screen-local
        XCTAssertEqual(notchStart(CGRect(x: 850, y: 0, width: 662, height: 38), frame: CGRect(x: 0, y: 0, width: 1512, height: 982)), 850)
        XCTAssertNil(notchStart(nil, frame: ext))
    }
}

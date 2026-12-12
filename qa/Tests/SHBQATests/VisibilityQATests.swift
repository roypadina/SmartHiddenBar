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
        knownBug("V-02", "S2 primary only") { XCTAssertEqual(v, [true, true, true]) }
    }

    func test_V03_notchRuleUsesTheItemsOwnDisplay() {
        let f = frames([(3900, 458), (3000, 458), (300, 0)])
        let v = barVisibility(f, screens: Screens.notchSecondary)
        knownBug("V-03", "S2 first screen notch") { XCTAssertEqual(v, [true, false, true]) }
    }

    func test_V04_stackedOnlyAgainstOwnDisplaysItems() {
        let f = frames([(1310, -1440), (1300, 0)])  // B on the upper display's bar, A on the primary's
        let v = barVisibility(f, screens: Screens.stacked)
        knownBug("V-04", "S2 one row by raw x") { XCTAssertEqual(v, [true, true]) }
    }
}

import XCTest
@testable import SHBCore

final class AllowListQATests: QACase {
    func test_L01_ownIdAndSystemOwnersAreAlwaysAllowed() {
        let list = allowList(own: "com.example.shb", visible: [], always: ["com.example.shb", "com.apple.controlcenter"], unseen: [])
        XCTAssertEqual(list, ["com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver", "com.example.shb"])
        XCTAssertEqual(list, list.sorted())
    }

    func test_L02_hidingKeepsRightDropsLeftAndAlwaysHidden() {
        let own = "com.example.shb"
        func item(_ id: String, _ x: CGFloat, _ y: CGFloat = 0) -> (id: String, frame: CGRect) { ("com.example.\(id)", CGRect(x: x, y: y, width: 22, height: 24)) }
        let me = CGRect(x: 1100, y: 0, width: 22, height: 24)
        let items = [item("right1", 1200), item("right2", 1300), item("left1", 1000), item("left2", 900), item("split", 950),
                     item("split", 1250), item("parked", 0, 982), item("always", 1350)]
        let known: Set = ["com.example.gone", "com.example.left1"], always: Set = ["com.example.always"]
        func apps(hidden: Bool) -> Set<String> {
            let s = barSides(items, me: me, screens: Screens.single)
            let right = rightOfUs(s.right, s.left, splitHides: false)
            let denied = nextDenied([], left: s.left, right: right, shownNew: [])
            let visible = visibleBundles(hidden: hidden, right: right, left: s.left, parked: s.parked, known: known, denied: denied)
            let list = allowList(own: own, visible: visible, always: always, unseen: [])
            return Set(list).filter { $0.hasPrefix("com.example.") && $0 != own }
        }
        func ids(_ n: [String]) -> Set<String> { Set(n.map { "com.example.\($0)" }) }
        XCTAssertEqual(apps(hidden: true), ids(["right1", "right2", "split", "parked", "gone"]))
        XCTAssertEqual(apps(hidden: false), ids(["right1", "right2", "left1", "left2", "split", "parked", "gone"]))
    }

    func test_L03_unseenRunningAppIsAllowedEvenWhenAlwaysHidden() {
        let list = allowList(own: "com.example.shb", visible: [], always: ["com.example.always"],
                             unseen: ["com.example.always", "com.example.new"])
        XCTAssertTrue(list.contains("com.example.always"))
        XCTAssertTrue(list.contains("com.example.new"))
    }
}

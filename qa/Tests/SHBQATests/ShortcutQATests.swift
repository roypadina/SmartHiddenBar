import Carbon
import XCTest
@testable import SHBCore

final class ShortcutQATests: QACase {
    func test_HK01_corruptStoredShortcutIsNil() {
        let bad: [String?] = [nil, "", "abc", "11", "11:6144:1", "-1:0", "65536:0", "11:-5", "11:4294967296", "11:99999999999999999999"]
        for s in bad { XCTAssertNil(parseShortcut(s), "\(s ?? "nil")") }
        let a = parseShortcut("11:6144"), b = parseShortcut("65535:4294967295")
        XCTAssertEqual(a?.key, 11); XCTAssertEqual(a?.mods, 6144)
        XCTAssertEqual(b?.key, 65535); XCTAssertEqual(b?.mods, 4294967295)
    }

    func test_HK02_legacyPresetsMigrate() {
        let co = controlKey | optionKey
        let cases: [(String?, String)] = [
            (nil, "\(kVK_ANSI_B):\(co)"), ("ctrl-opt-b", "\(kVK_ANSI_B):\(co)"),
            ("ctrl-opt-cmd-m", "\(kVK_ANSI_M):\(co | cmdKey)"), ("ctrl-opt-h", "\(kVK_ANSI_H):\(co)"),
            ("ctrl-opt-m", "\(kVK_ANSI_M):\(co)"), ("something-else", ""),
        ]
        for (preset, want) in cases {
            let got = legacyBarShortcut(preset)
            XCTAssertEqual(got, want, "\(preset ?? "nil")")
            if !want.isEmpty { XCTAssertNotNil(parseShortcut(got)) }
        }
    }
}

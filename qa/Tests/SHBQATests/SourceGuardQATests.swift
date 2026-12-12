import XCTest

final class SourceGuardQATests: QACase {
    func test_X01_statusItemNeverGetsTooltip() {
        let uses = appSources().flatMap { f in f.lines.filter { $0.contains(".toolTip") }.map { (f.file, $0) } }
        guard uses.contains(where: { $0.1.contains("b.toolTip = e.name") }) else {
            XCTFail("HARNESS: icon-bar toolTip line not found, scan broken"); return
        }
        for (file, line) in uses where !line.contains("b.toolTip = e.name") || line.lowercased().contains("status") {
            XCTFail("unexpected toolTip use in \(file): \(line)")
        }
        XCTAssertEqual(uses.count, 1)
    }

    func test_X02_quitRowTargetsApplication() {
        let src = appSource("main.swift")
        guard let i = src.firstIndex(where: { $0.contains("= row(\"Quit SmartHiddenBar\"") }),
              let name = src[i].split(separator: " ").drop { $0 != "let" }.dropFirst().first else {
            XCTFail("HARNESS: Quit row not found"); return
        }
        let rest = src[(i + 1)...].prefix { !$0.contains("menu.addItem(\(name))") }
        XCTAssertTrue(rest.contains { $0.contains("\(name).target = NSApp") }, "Quit row target must be NSApp")
    }
}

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

    func test_U01_usageCountersMatchRelayList() {
        let call = try! NSRegularExpression(pattern: #"(?<![\w.])count\(([^)]*)\)|UsageData\.count\(([^)]*)\)"#)
        let lit = try! NSRegularExpression(pattern: #""((?:supportCard|feedbackCard)_\w+)""#)
        var names = Set<String>(), calls = 0
        for (file, lines) in appSources() {
            for l in lines where !l.contains("func count(") {
                let r = NSRange(l.startIndex..., in: l)
                for m in call.matches(in: l, range: r) {
                    calls += 1
                    let arg = (0...2).compactMap { Range(m.range(at: $0), in: l).map { String(l[$0]) } }.last!.trimmingCharacters(in: .whitespaces)
                    if arg.hasPrefix("\"") { names.insert(arg.trimmingCharacters(in: CharacterSet(charactersIn: "\""))) }
                    else if !["FeedbackWiring.swift", "UsageData.swift"].contains(file), arg != "name" {
                        XCTFail("count() in \(file) with non-literal argument: \(l)")
                    }
                }
                for m in lit.matches(in: l, range: r) { names.insert((l as NSString).substring(with: m.range(at: 1))) }
            }
        }
        if calls < 4 { XCTFail("HARNESS: scan found \(calls) count( calls"); return }
        XCTAssertEqual(names, ["reveals", "tidyUps", "appMenuOpened", "iconBarOpened", "supportCard_tip", "supportCard_snooze",
                               "supportCard_never", "feedbackCard_report", "feedbackCard_notNow", "feedbackCard_never"])
    }

    func test_X07_iconCaptureCropsOnlyThePrimaryBar() {
        let line = appSource("Icons.swift").first { $0.contains("let items = extras()") }
        XCTAssertNotNil(line, "HARNESS: captureIcons filter line not found, scan broken")
        XCTAssertTrue(line?.contains("(-1..<10).contains($0.y)") ?? false, "captureIcons filter must keep the primary bar's y band")
    }

    func test_X08_everyUserEntryPointEndsTheBurstHoldOff() {
        for (file, marker, isFunc) in [("main.swift", "func toggleHidden", true), ("main.swift", "func toggleDisabled", true),
                                       ("main.swift", "func alwaysHiddenChanged", true), ("Settings.swift", ".onChange(of: splitApps)", false)] {
            let src = appSource(file)
            guard let i = src.firstIndex(where: { $0.contains(marker) }) else { XCTFail("HARNESS: \(marker) not found"); continue }
            let body = isFunc ? [src[i]] + src[(i + 1)...].prefix(while: { !$0.contains("func ") }).prefix(6) : [src[i]]
            XCTAssertTrue(body.contains { $0.contains("burst.userAction()") }, "\(marker) must call burst.userAction()")
        }
    }

    func test_X09_applyHideHoldsOffWhileSettlingAndReapplyReadsThreeSecondsLater() {
        let src = appSource("Hiding.swift")
        func body(_ marker: String) -> [String]? {
            guard let i = src.firstIndex(where: { $0.contains(marker) }) else { return nil }
            return [src[i]] + src[(i + 1)...].prefix { !$0.contains("func ") }
        }
        guard let apply = body("func applyHide"), let re = body("func reapply") else { XCTFail("HARNESS: applyHide/reapply not found"); return }
        guard let a = apply.firstIndex(where: { $0.contains("case .apply") }) else { XCTFail("HARNESS: case .apply not found"); return }
        XCTAssertTrue(apply[(a + 1)...].contains { $0.contains("burst.settling(") }, "applyHide must hold off on burst.settling( after case .apply")
        XCTAssertTrue(re.contains { $0.contains(".now() + 3") }, "reapply must read 3 s after the event")
    }

    func test_X10_readAndHideExitsReleaseTheReadGate() {
        let src = appSource("Hiding.swift")
        guard let i = src.firstIndex(where: { $0.contains("func readAndHide") }) else { XCTFail("HARNESS: readAndHide not found"); return }
        let body = [src[i]] + src[(i + 1)...].prefix { !$0.contains("func ") }
        XCTAssertFalse(body.contains { $0.contains("readGate.ask") }, "readAndHide must never ask the gate: the retry would be refused")
        guard let k = body.firstIndex(where: { $0.contains("kept moving") }),
              let n = body.firstIndex(where: { $0.contains("inventoryChanged") }) else { XCTFail("HARNESS: exit markers not found"); return }
        XCTAssertTrue(body[k...].prefix(3).contains { $0.contains("readDone()") }, "the retry closure's last-try exit must call readDone()")
        XCTAssertTrue(body[(n + 1)...].contains { $0.contains("readDone()") }, "the main block must call readDone() after its last statement")
        XCTAssertFalse(body[1...].contains { $0.contains("return") && !$0.contains("readDone()") && !$0.contains("return DispatchQueue.main.asyncAfter") },
                       "no other early return in readAndHide")
    }
}

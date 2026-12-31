import XCTest

final class SourceGuardQATests: QACase {
    func testUpdateMenuItemUsesAppKitValidation() {
        let source = appSource("main.swift")
        XCTAssertTrue(source.contains { $0.contains("class Lister:") && $0.contains("NSMenuItemValidation") })
        XCTAssertTrue(funcBody(source, "validateMenuItem")?.contains {
            $0.contains("#selector(checkForUpdates)") && $0.contains("Updates.canCheck")
        } ?? false)
    }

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
                               "supportCard_never", "feedbackCard_report", "feedbackCard_notNow", "feedbackCard_never", "settingsOpened"])
        // The kit's own counts (launches, uncleanExits, guideOpened, whatsNewOpened) live in UsageData.swift; the relay lists them too.
    }

    func test_X07_iconCaptureCropsOnlyThePrimaryBar() {
        let line = appSource("Icons.swift").first { $0.contains("let items = extras(") }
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

    /// Lines of the function whose declaration line contains `marker`, up to the next `func ` line.
    private func funcBody(_ src: [String], _ marker: String) -> [String]? {
        guard let i = src.firstIndex(where: { $0.contains("func ") && $0.contains(marker) }) else { return nil }
        return [src[i]] + src[(i + 1)...].prefix { !$0.contains("func ") }
    }

    func test_T09_everyBarHitTestSkipsPointsOverOwnIconAndNeverQueriesOwnElementOffMain() {
        let hit = "AXUIElementCopyElementAtPosition("
        var found: [(String, [String])] = []
        for file in ["main.swift", "SupportPrompt.swift"] {
            let src = appSource(file)
            for m in ["clockClicked", "whenOverEmptyBar", "revealedBarClick"] {
                if let b = funcBody(src, m + "("), b.contains(where: { $0.contains(hit) }) { found.append((m, b)) }
            }
        }
        if found.count < 3 { XCTFail("HARNESS: found \(found.count) hit-test functions, expected 3") }
        var report: [String] = []
        var problems: [String] = []
        for (name, b) in found {
            let frame = b.firstIndex { $0.contains("status.button?.window?.frame") }, global = b.firstIndex { $0.contains("DispatchQueue.global") }
            let clear = b.firstIndex { $0.contains("clearOfOwnIcon(") }, at = b.firstIndex { $0.contains(hit) }
            let ownPid = b.firstIndex { $0.contains("getpid()") && $0.range(of: #"\bpid\("#, options: .regularExpression) != nil }
            let text = b.firstIndex { $0.contains("text(") }
            report.append("\(name): frame@\(frame.map(String.init) ?? "-") global@\(global.map(String.init) ?? "-") clearOfOwnIcon@\(clear.map(String.init) ?? "-") hit@\(at.map(String.init) ?? "-") pidCheck@\(ownPid.map(String.init) ?? "-") text@\(text.map(String.init) ?? "-")")
            if !(frame != nil && global != nil && frame! < global!) { problems.append("\(name): own window frame is not read on main before the hop") }
            if !(clear != nil && at != nil && clear! < at!) { problems.append("\(name): no clearOfOwnIcon( before the hit test") }
            if name != "revealedBarClick", let t = text, !(ownPid != nil && ownPid! < t) { problems.append("\(name): no pid(...) vs getpid() check before the first text(") }
        }
        evidence("given-functions.txt", report.joined(separator: "\n"))
        evidence("then-problems.txt", problems.isEmpty ? "none" : problems.joined(separator: "\n"))
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "; "))
    }

    func test_T10_screenListOfABarReadIsCapturedOnTheMainThread() {
        guard let ex = funcBody(appSource("AX.swift"), "extras("), let rh = funcBody(appSource("Hiding.swift"), "readAndHide"),
              let ci = funcBody(appSource("Icons.swift"), "captureIcons") else { XCTFail("HARNESS: extras / readAndHide / captureIcons not found"); return }
        func before(_ b: [String], _ marker: String) -> Bool {
            guard let c = b.firstIndex(where: { $0.contains("BarScreen.current") }), let m = b.firstIndex(where: { $0.contains(marker) }) else { return false }
            return c < m
        }
        let sig = ex[0].contains("screens:")
        let reads = ex.dropFirst().contains { $0.contains("BarScreen.current") || $0.contains("NSScreen") }
        let rhOk = before(rh, "DispatchQueue.global"), ciOk = before(ci, "SCShareableContent")
        evidence("then-checks.txt", "extras takes screens: \(sig)\nextras body reads BarScreen.current / NSScreen: \(reads)\nreadAndHide captures before global: \(rhOk)\ncaptureIcons captures before SCShareableContent: \(ciOk)")
        XCTAssertTrue(sig, "extras must take screens:")
        XCTAssertFalse(reads, "extras must not read BarScreen.current / NSScreen")
        XCTAssertTrue(rhOk, "readAndHide must capture BarScreen.current before DispatchQueue.global")
        XCTAssertTrue(ciOk, "captureIcons must capture BarScreen.current before SCShareableContent")
    }

    func test_T12_barHitTestsAreSkippedWhileOurOwnWindowIsFront() {
        let hit = "AXUIElementCopyElementAtPosition("
        var report: [String] = [], problems: [String] = []
        for (file, m) in [("main.swift", "whenOverEmptyBar"), ("SupportPrompt.swift", "revealedBarClick")] {
            guard let b = funcBody(appSource(file), m + "("), b.contains(where: { $0.contains(hit) }) else { XCTFail("HARNESS: \(m) with a hit test not found"); continue }
            let skip = b.firstIndex { $0.contains("NSApp.isActive") && $0.contains("return") }, global = b.firstIndex { $0.contains("DispatchQueue.global") }
            report.append("\(m): skip@\(skip.map(String.init) ?? "-") global@\(global.map(String.init) ?? "-")")
            if !(skip != nil && global != nil && skip! < global!) { problems.append("\(m): no `NSApp.isActive ... return` guard before the hop to the hit-test queue") }
        }
        // clockClicked must stay unguarded: with Settings in front the clock still has to open Notification Center
        if let c = funcBody(appSource("main.swift"), "clockClicked("), c.contains(where: { $0.contains("NSApp.isActive") }) {
            problems.append("clockClicked must not have an NSApp.isActive guard")
        }
        evidence("then-skips.txt", report.joined(separator: "\n"))
        XCTAssertTrue(problems.isEmpty, problems.joined(separator: "; "))
    }

    func test_U02_unchangedAllowListReHideStillCountsAsATidyUp() {
        let src = appSource("Hiding.swift")
        guard let i = src.firstIndex(where: { $0.contains("guard allow != allowed || assertion == nil else") }) else { XCTFail("HARNESS: the unchanged-list guard is not found"); return }
        let branch = src[i...].prefix(4)
        var text = ""
        for l in branch { text += l + "\n"; if l.contains("return") { break } }
        let afterElse = text.components(separatedBy: "else").dropFirst().joined(separator: "else")
        let t = afterElse.range(of: "tidyHidden("), r = afterElse.range(of: "return")
        let ok = t != nil && r != nil && t!.lowerBound < r!.lowerBound
        evidence("given-branch.txt", text)
        evidence("then-check.txt", "tidyHidden( before return in the else branch: \(ok)")
        XCTAssertTrue(ok, "applyHide's unchanged-list exit must call tidyHidden() before returning")
    }

    func test_U03_aTidyUpIsCountedAtMostOncePerReHide() {
        guard let b = funcBody(appSource("SupportPrompt.swift"), "tidyHidden()") else { XCTFail("HARNESS: func tidyHidden not found"); return }
        let guardAt = b.firstIndex { $0.contains("guard case .hiding") }, reset = b.firstIndex { $0.contains("tidy = .idle") }, count = b.firstIndex { $0.contains("count(\"tidyUps\")") }
        evidence("given-body.txt", b.joined(separator: "\n"))
        evidence("then-order.txt", "guard case .hiding@\(guardAt.map(String.init) ?? "-") tidy = .idle@\(reset.map(String.init) ?? "-") count(tidyUps)@\(count.map(String.init) ?? "-")")
        guard let c = count else { XCTFail("HARNESS: count(\"tidyUps\") not found in tidyHidden"); return }
        XCTAssertEqual(guardAt, 1, "the `guard case .hiding` line comes first")
        XCTAssertTrue(reset.map { $0 < c } ?? false, "tidy = .idle comes before the count, so a repeated call is a no-op")
    }

    func test_X12_hideGateInputsAreWiredToTheAppsState() {
        guard let b = funcBody(appSource("Hiding.swift"), "applyHide"), let i = b.firstIndex(where: { $0.contains("hideStep(") }) else {
            XCTFail("HARNESS: hideStep( not found in applyHide"); return
        }
        let call = b[i]
        let store = b[(i + 1)...].contains { $0.contains("ownMissing = gate.missing") }
        evidence("given-call.txt", call.trimmingCharacters(in: .whitespaces))
        evidence("then-store.txt", "ownMissing = gate.missing after the call: \(store)")
        let code = call.components(separatedBy: "//")[0]  // a trailing comment must not satisfy the checks
        XCTAssertTrue(code.contains("missing: ownMissing"), "hideStep must be passed missing: ownMissing")
        XCTAssertTrue(code.contains("held: assertion != nil && !burst.recent(at: ProcessInfo.processInfo.systemUptime)"), "hideStep must be passed held: assertion != nil && !burst.recent(at: ProcessInfo.processInfo.systemUptime) (K-12)")
        XCTAssertTrue(store, "ownMissing = gate.missing must follow the call")
    }
}

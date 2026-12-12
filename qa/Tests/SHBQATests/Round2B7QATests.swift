import XCTest
@testable import SHBCore

final class Round2B7QATests: QACase {
    /// K-12: past the 15 s burst cap a list stays held; an own item parked at the next read must release once and retry, not latch.
    func test_K12_pastCapParkedOwnItemDoesNotLatch() {
        var b = ReapplyBurst()
        var log = ""
        for t: TimeInterval in [0, 2, 4, 6, 8, 10, 12, 14] { _ = b.event(at: t, restricted: true) }  // one 14 s burst
        let ev = b.event(at: 16, restricted: true)  // past the cap, list held
        let g = hideStep(disabled: false, wanted: true, latched: false, missing: false, held: true, ncOpen: false, own: .parked)
        log = "event@16 release=\(ev.release)\nhideStep(held: true, own: .parked) -> step=\(g.step) latched=\(g.latched) missing=\(g.missing)"
        evidence("given-events.txt", "screen events at 0,2,...,14 then 16 s, list held (restricted: true); next read: own item parked")
        evidence("then-gate.txt", log)
        knownBug("K-12", "check-r2-b item 1 (F-11 x F-8)") {
            XCTAssertFalse(g.latched, "past the cap a parked own item must not latch hiding off (release once, retry like K-10)")
            XCTAssertTrue(g.missing, "the retry-on-read state must be set")
        }
    }

    /// D-20: a chain of events 4 s apart (each a new burst) is capped after 15 s too.
    func test_D20_longChainOfSeparateBurstsIsCapped() {
        var b = ReapplyBurst()
        var rel = [TimeInterval: Bool]()
        for t: TimeInterval in [0, 4, 8, 12, 16, 20, 24] { rel[t] = b.event(at: t, restricted: true).release }
        evidence("given-events.txt", "screen events at t = 0,4,8,12,16,20,24 s, list held at each")
        evidence("then-release.txt", rel.sorted { $0.key < $1.key }.map { "t=\(Int($0.key)) release=\($0.value)" }.joined(separator: "\n"))
        knownBug("D-20", "check-r2-b item 2 (field: 16 s and 24 s flap chains)") {
            for t: TimeInterval in [16, 20, 24] { XCTAssertEqual(rel[t], false, "event at \(Int(t)) s, past 15 s of the chain, must not release the held list") }
        }
    }

    /// N-06: the bar read records bundles in hadItem before applyHide, and the unseen query passes it.
    func test_N06_hadItemIsFedAndRead() {
        let src = appSource("Hiding.swift")
        let feed = src.firstIndex { $0.contains("hadItem.formUnion(") }, apply = src.firstIndex { $0.contains("self.applyHide(") }
        let query = src.first { $0.contains("unseenBundles(") && $0.contains("hadItem: hadItem") }
        evidence("then-check.txt", "hadItem.formUnion line: \(feed.map(String.init) ?? "-"), self.applyHide line: \(apply.map(String.init) ?? "-"), unseen query: \(query?.trimmingCharacters(in: .whitespaces) ?? "-")")
        XCTAssertTrue(feed != nil && apply != nil && feed! < apply!, "the read block must call hadItem.formUnion(...) before self.applyHide(")
        XCTAssertNotNil(query, "the unseen query must pass hadItem: hadItem to unseenBundles")
    }

    /// X-14: an unchanged-list exit must bump `generation`, so a late show activation is dropped.
    func test_X14_unchangedListExitBumpsGeneration() {
        let src = appSource("Hiding.swift")
        guard let i = src.firstIndex(where: { $0.contains("guard allow != allowed || assertion == nil else") }) else { XCTFail("HARNESS: the unchanged-list guard is not found"); return }
        var text = ""
        for l in src[i...].prefix(4) { text += l + "\n"; if l.contains("return") { break } }
        let afterElse = text.components(separatedBy: "else").dropFirst().joined(separator: "else")
        let bumps = afterElse.contains("generation")
        evidence("given-branch.txt", text)
        evidence("then-check.txt", "generation touched in the unchanged-list exit: \(bumps)")
        knownBug("X-14", "check-r2-b item 6") {
            XCTAssertTrue(bumps, "the unchanged-list exit of applyHide must bump generation (drop in-flight activations)")
        }
    }
}

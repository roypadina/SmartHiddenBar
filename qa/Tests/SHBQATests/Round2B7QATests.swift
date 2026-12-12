import XCTest
@testable import SHBCore

final class Round2B7QATests: QACase {
    /// K-12: past the 15 s burst cap a list stays held; an own item parked at the next read must release once and retry, not latch.
    func test_K12_pastCapParkedOwnItemDoesNotLatch() {
        var b = ReapplyBurst()
        var log = ""
        for t: TimeInterval in [0, 2, 4, 6, 8, 10, 12, 14] { _ = b.event(at: t, restricted: true) }  // one 14 s burst
        let ev = b.event(at: 16, restricted: true)  // past the cap, list held
        let g = hideStep(disabled: false, wanted: true, latched: false, missing: false, held: !b.recent(at: 17), ncOpen: false, own: .parked)  // list held, read at 17 s
        log = "event@16 release=\(ev.release)\nhideStep(held: !b.recent(at: 17) = \(!b.recent(at: 17)), own: .parked) -> step=\(g.step) latched=\(g.latched) missing=\(g.missing)"
        evidence("given-events.txt", "screen events at 0,2,...,14 then 16 s, list held (restricted: true); next read: own item parked")
        evidence("then-gate.txt", log)
        XCTAssertFalse(g.latched, "past the cap a parked own item must not latch hiding off (release once, retry like K-10)")
        XCTAssertTrue(g.missing, "the retry-on-read state must be set")
    }

    private func gate(held: Bool) -> (step: HideStep, latched: Bool, missing: Bool) {
        hideStep(disabled: false, wanted: true, latched: false, missing: false, held: held, ncOpen: false, own: .parked)
    }

    /// K-13: the 8 s window closes: parked with a list held 8 s or more after the last event latches (K-04).
    func test_K13_parkedWithAListHeldEightSecondsAfterTheLastEventStillLatches() {
        var b = ReapplyBurst()
        for t: TimeInterval in [0, 2, 4, 6, 8, 10, 12, 14, 16] { _ = b.event(at: t, restricted: true) }
        let early = gate(held: !b.recent(at: 23.9)), late = gate(held: !b.recent(at: 24.0)), fresh = gate(held: !ReapplyBurst().recent(at: 0))
        evidence("given-events.txt", "events 0, 2, ..., 14, 16 (list held); own item parked, list held; read at 23.9 s, at 24.0 s; a fresh ReapplyBurst at t = 0")
        evidence("then-gate.txt", "23.9: \(early)\n24.0: \(late)\nfresh: \(fresh)")
        XCTAssertEqual(early.step, .release); XCTAssertFalse(early.latched); XCTAssertTrue(early.missing)
        XCTAssertEqual(late.step, .release); XCTAssertTrue(late.latched, "8 s after the last event is steady state: latch")
        XCTAssertTrue(fresh.latched, "no screen event ever (a fresh burst) behaves as before: latch (K-04)")
    }

    /// K-14: after a user action the burst forgets its last event, so a parked own item with a list held latches as in steady state.
    func test_K14_afterAUserActionAParkedOwnItemWithAListHeldLatches() {
        var b = ReapplyBurst()
        _ = b.event(at: 0, restricted: false)
        _ = b.event(at: 1.0, restricted: false)
        b.userAction()
        let g = gate(held: !b.recent(at: 1.5))
        evidence("given-events.txt", "events 0, 1.0; userAction(); own item parked, list held, read at 1.5 s")
        evidence("then-gate.txt", "recent(at: 1.5) = \(b.recent(at: 1.5)); step=\(g.step) latched=\(g.latched)")
        XCTAssertTrue(g.latched, "userAction resets last: the window is closed, today's latch holds")
    }

    /// D-20: a chain of events 4 s apart (each a new burst) is capped after 15 s too.
    func test_D20_longChainOfSeparateBurstsIsCapped() {
        var b = ReapplyBurst()
        var rel = [TimeInterval: Bool]()
        for t: TimeInterval in [0, 4, 8, 12, 16, 20, 24] { rel[t] = b.event(at: t, restricted: true).release }
        evidence("given-events.txt", "screen events at t = 0,4,8,12,16,20,24 s, list held at each")
        evidence("then-release.txt", rel.sorted { $0.key < $1.key }.map { "t=\(Int($0.key)) release=\($0.value)" }.joined(separator: "\n"))
        for t: TimeInterval in [16, 20, 24] { XCTAssertEqual(rel[t], false, "event at \(Int(t)) s, past 15 s of the chain, must not release the held list") }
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

    /// X-14: an unchanged-list exit must run `generation += 1` before `return` (comments ignored), so a late show activation is dropped.
    func test_X14_unchangedListExitBumpsGeneration() {
        let src = appSource("Hiding.swift")
        guard let i = src.firstIndex(where: { $0.contains("guard allow != allowed || assertion == nil else") }) else { XCTFail("HARNESS: the unchanged-list guard is not found"); return }
        var text = ""
        var raw = ""
        for l in src[i...].prefix(4) { raw += l + "\n"; let c = l.components(separatedBy: "//")[0]; text += c + "\n"; if c.contains("return") { break } }  // comments stripped: a comment must not satisfy the check
        let afterElse = text.components(separatedBy: "else").dropFirst().joined(separator: "else")
        let bump = afterElse.range(of: "generation += 1"), ret = afterElse.range(of: "return")
        evidence("given-branch.txt", raw)
        evidence("then-check.txt", "`generation += 1` before `return` in the unchanged-list exit: \(bump != nil && ret != nil && bump!.lowerBound < ret!.lowerBound)")
        XCTAssertTrue(bump != nil && ret != nil && bump!.lowerBound < ret!.lowerBound, "the unchanged-list exit of applyHide must run `generation += 1` before `return` (drop in-flight activations)")
    }

    /// X-15: the stale-activation branch resets `allowed` (comments ignored), so the next read re-activates a list that is still held.
    func test_X15_droppedActivationForcesReactivation() {
        let src = appSource("Hiding.swift")
        guard let i = src.firstIndex(where: { $0.contains("guard g == generation") }) else { XCTFail("HARNESS: the stale-activation guard is not found"); return }
        var text = ""
        for l in src[i...].prefix(4) { let c = l.components(separatedBy: "//")[0]; text += c + "\n"; if c.contains("return") { break } }
        let afterElse = text.components(separatedBy: "else").dropFirst().joined(separator: "else")
        let reset = afterElse.range(of: "allowed = []"), ret = afterElse.range(of: "return")
        let ok = reset != nil && ret != nil && reset!.lowerBound < ret!.lowerBound
        evidence("given-branch.txt", text)
        evidence("then-check.txt", "`allowed = []` before `return` in the stale-activation branch: \(ok)")
        XCTAssertTrue(ok, "the stale-activation branch must run `allowed = []` before `return` (X-15)")
    }
}

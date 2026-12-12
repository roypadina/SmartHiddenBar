import AppKit
import XCTest
@testable import SHBCore

/// Our item's frame as the bar lays it out (fake of tests/main.swift `Bar`).
final class Bar: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: CGRect?
    init(_ x: CGFloat?) { frame = x.map(barItem) }
    func own() -> CGRect? { lock.withLock { frame } }
    func move(_ x: CGFloat?) { lock.withLock { frame = x.map(barItem) } }
}
func barItem(_ x: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: 22, height: 24) }

/// Runs `body` on a global queue and waits for it (5 s).
func offMain(_ case_: XCTestCase, _ body: @escaping @Sendable () -> Void) {
    let done = case_.expectation(description: "offMain")
    DispatchQueue.global().async { body(); done.fulfill() }
    if XCTWaiter().wait(for: [done], timeout: 5) != .completed { XCTFail("HARNESS: offMain timed out") }
}

/// Screen fixtures of the plan (AppKit frames, primary first).
enum Screens {
    static let single = [BarScreen(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), notchMinX: 860)]
    static let sideBySide = single + [BarScreen(frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), notchMinX: nil)]
    static let leftExt = [BarScreen(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), notchMinX: nil),
                          BarScreen(frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440), notchMinX: nil)]
    static let leftLow = [BarScreen(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), notchMinX: nil),
                          BarScreen(frame: CGRect(x: -2560, y: -200, width: 2560, height: 1440), notchMinX: nil)]
    static let notchSecondary = [BarScreen(frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), notchMinX: nil),
                                 BarScreen(frame: CGRect(x: 2560, y: 0, width: 1512, height: 982), notchMinX: 3420)]
    static let stacked = single + [BarScreen(frame: CGRect(x: -524, y: 982, width: 2560, height: 1440), notchMinX: nil)]
}

private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

/// Lines of an app source file in the repo root, comment-only lines dropped.
func appSource(_ file: String) -> [String] {
    guard let text = try? String(contentsOf: repoRoot.appendingPathComponent(file), encoding: .utf8) else {
        XCTFail("HARNESS: cannot read \(file)"); return []
    }
    return text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}

/// (file, line) pairs of every root `*.swift`.
func appSources() -> [(file: String, lines: [String])] {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: repoRoot.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
    if names.isEmpty { XCTFail("HARNESS: no root sources found") }
    return names.map { ($0, appSource($0)) }
}

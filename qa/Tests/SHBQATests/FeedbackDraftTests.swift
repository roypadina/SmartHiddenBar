import AppKit
import XCTest
@testable import SHBCore

@MainActor
final class FeedbackDraftTests: XCTestCase {
    func testTypedReportComesBackUntilItIsSentOrCleared() throws {
        let suite = "FeedbackDraftTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        FeedbackDraft.defaults = defaults
        defer {
            FeedbackDraft.defaults = .standard
            defaults.removePersistentDomain(forName: suite)
        }
        let app = FeedbackApp(name: "Test", slug: "test", repo: "roypadina/Test")
        func openedForm() -> FeedbackFormModel {  // what the window does; nothing but the preferences links two of them
            let form = FeedbackFormModel(app: app, kind: .bug)
            form.keepDraft()
            return form
        }

        let typed = openedForm()
        typed.title = "Title"
        typed.details = "שלום 👋\nsecond line"
        typed.includeDiagnostics = false
        typed.includeLog = true
        let back = openedForm()
        XCTAssertEqual([back.title, back.details], ["Title", "שלום 👋\nsecond line"])
        XCTAssertEqual([back.includeDiagnostics, back.includeLog], [false, true])

        FeedbackFormModel(app: app, kind: .bug).title = "Picture"
        XCTAssertEqual(FeedbackDraft.stored?.title, "Title", "a form without the window leaves the draft alone")

        back.title = "Newer"
        typed.dropSentDraft()
        XCTAssertEqual(FeedbackDraft.stored?.title, "Newer", "the older report was sent: the newer text stays")
        back.dropSentDraft()
        XCTAssertNil(FeedbackDraft.stored, "sent")

        back.title = "Again"
        XCTAssertNotNil(FeedbackDraft.stored)
        back.title = ""
        back.details = ""
        XCTAssertNil(FeedbackDraft.stored, "cleared by the user")
        XCTAssertEqual(openedForm().title, "")
    }
}

@MainActor
final class UsageDataWelcomeTests: XCTestCase {
    func testWelcomeHoldsUsageChecksAndKeepsOptOut() {
        let defaults = UserDefaults.standard
        let keys = ["usageDataEnabled", "usageDataInstallID", "usageDataCounts", "usageDataSentDay",
                    "usageDataLastReport", "usageDataRunning", "usageDataFirstSeen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let endpoint = UsageData.endpoint
        let blocked = UsageData.blocked
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            UsageData.endpoint = endpoint
            UsageData.blocked = blocked
        }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        UsageData.endpoint = { "http://127.0.0.1:8787" }
        UsageData.blocked = false
        UsageData.enabled = true
        for key in keys.dropFirst() { defaults.removeObject(forKey: key) }
        let now = Date()

        // With no first-seen date, an eligible check starts the grace period and cannot send.
        UsageData.holdUntilClosed(window)
        XCTAssertTrue(UsageData.awaitingWelcome)
        UsageData.sendIfDue(installDate: nil, settings: [:], now: now)
        XCTAssertNil(defaults.object(forKey: "usageDataFirstSeen"))
        window.close()
        XCTAssertFalse(UsageData.awaitingWelcome)
        UsageData.sendIfDue(installDate: nil, settings: [:], now: now)
        XCTAssertEqual(defaults.object(forKey: "usageDataFirstSeen") as? Date, now)

        UsageData.holdUntilClosed(window)
        UsageData.enabled = false
        window.close()
        XCTAssertFalse(UsageData.enabled)
        defaults.removeObject(forKey: "usageDataFirstSeen")
        UsageData.sendIfDue(installDate: nil, settings: [:], now: now)
        XCTAssertNil(defaults.object(forKey: "usageDataFirstSeen"))
    }
}

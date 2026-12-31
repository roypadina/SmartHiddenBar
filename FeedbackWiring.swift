import AppKit
import ServiceManagement

// Report a Bug / Request a Feature, the feedback card and the daily usage data. Kit files (copied from MeetAlert, never
// edited here): FeedbackKit.swift, FeedbackCard.swift, UsageData.swift. The card asks at the same settled moment as the
// Ko-fi card (`maybeShowSupportPrompt`); "uses" = completed tidy-ups (`supportTidyUpsKey`).
extension Lister {
    static let feedbackPromptKey = "feedbackPrompt"
    static let feedbackAnswers: [FeedbackPromptState.Answer] = [.report(.bug), .report(.feature), .notNow, .never]  // menu mirror tags

    var feedbackPrompt: FeedbackPromptState {
        get {
            UserDefaults.standard.data(forKey: Self.feedbackPromptKey)
                .flatMap { try? JSONDecoder().decode(FeedbackPromptState.self, from: $0) } ?? FeedbackPromptState()
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.feedbackPromptKey) }
    }

    @MainActor func setUpFeedback() {
        FeedbackWindow.app = FeedbackApp(
            name: "SmartHiddenBar", slug: "smarthiddenbar", repo: "roypadina/SmartHiddenBar",
            diagnostics: {
                ["Accessibility: \(AXIsProcessTrusted() ? "granted" : "not granted")",
                 "Screen Recording: \(CGPreflightScreenCaptureAccess() ? "granted" : "not granted")",
                 "Items: \(UserDefaults.standard.bool(forKey: "disabled") ? "disabled" : UserDefaults.standard.bool(forKey: "hidden") ? "hidden" : "shown")"]
            },
            recentLog: { Self.recentLog() },
            present: { AccessoryWindows.shared.show($0) },
            supporterNote: "Tipped on Ko-fi? Add your Ko-fi name and your request goes to the front of my queue.",
            onBugSent: { [weak self] in self?.feedbackPrompt.recordBugSent(now: Date(), appVersion: Self.appVersion) })
        UsageData.slug = "smarthiddenbar"
        UsageData.endpoint = { FeedbackWindow.app.endpoint }
        UsageData.updateChoice = UpdatePreferences.usageValue
        UsageData.start()
        usageTick()
        Timer.scheduledTimer(timeInterval: 900, target: self, selector: #selector(usageTick), userInfo: nil, repeats: true)
    }

    /// Sends at most one report per UTC day (UsageData decides); the settings snapshot is built only when one is due.
    @objc func usageTick() {
        MainActor.assumeIsolated {
            UsageData.sendIfDue(installDate: UserDefaults.standard.object(forKey: Self.supportInstallDateKey) as? Date,
                                settings: UsageSettings.snapshot(
                                    .standard, clickModes: NSScreen.screens.map { clickMode($0) },
                                    launchAtLogin: SMAppService.mainApp.status == .enabled,
                                    accessibility: AXIsProcessTrusted(), screenRecording: CGPreflightScreenCaptureAccess()))
        }
    }

    func count(_ name: String) { MainActor.assumeIsolated { UsageData.count(name) } }

    /// The last lines of SmartHiddenBar.log for a bug report, other apps and paths hidden.
    static func recentLog(lines: Int = 30) -> [String] {
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").suffix(lines).map { UsageSettings.redact(String($0)) }
    }

    /// `record: false` = the ⌥ menu preview: the real card, but the ask bookkeeping stays untouched.
    @MainActor func presentFeedbackCard(record: Bool = true) {
        guard !feedbackCardShowing, !supportPromptShowing else { return }
        feedbackCardShowing = true
        FeedbackCardPanel.show(appName: "SmartHiddenBar", accent: Theme.calm, onAccent: Theme.onCalm, hasRelay: !FeedbackWindow.app.endpoint.isEmpty,
                               giveUp: { SupportPanel.idleSeconds() > 120 || SupportPanel.micInUse() },
                               onAnswer: { [weak self] answer in self?.answerFeedbackCard(answer, record: record) },
                               onClosed: { [weak self] in self?.feedbackCardShowing = false })
    }

    @objc func previewFeedbackCard() {
        MainActor.assumeIsolated { presentFeedbackCard(record: false) }
    }

    func answerFeedbackCard(_ answer: FeedbackPromptState.Answer, record: Bool) {
        // Next turn of the run loop: opening the form makes way for cards, which would answer this one a second time.
        if case .report(let kind) = answer { DispatchQueue.main.async { MainActor.assumeIsolated { FeedbackWindow.show(kind) } } }
        guard record else { return }
        let name = switch answer { case .report: "feedbackCard_report"; case .notNow: "feedbackCard_notNow"; case .never: "feedbackCard_never" }
        count(name)
        feedbackPrompt.record(answer, now: Date())
    }

    /// The card is mouse-only: the same four answers head the status menu while it shows.
    func addFeedbackAnswers(to menu: NSMenu) {
        menu.addItem(.sectionHeader(title: "Feedback for SmartHiddenBar"))
        for (tag, title) in ["Report a Bug…", "Request a Feature…", "Not Now", "Don't Ask Again"].enumerated() {
            let item = NSMenuItem(title: title, action: #selector(answerFeedbackMenu(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag  // index into feedbackAnswers
            menu.addItem(item)
        }
        menu.addItem(.separator())
    }

    @objc func answerFeedbackMenu(_ sender: NSMenuItem) {
        MainActor.assumeIsolated { FeedbackCardPanel.answer(Self.feedbackAnswers[sender.tag]) }
    }

    @MainActor @objc func reportBug() { FeedbackWindow.show(.bug) }
    @MainActor @objc func requestFeature() { FeedbackWindow.show(.feature) }
}

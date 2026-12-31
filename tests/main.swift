import AppKit

// Self-check for the pure hide logic, the Ko-fi and feedback cards' ask rules and the usage-data report (no app, no Accessibility needed):
//   swiftc -target arm64-apple-macos27.0 AX.swift SupportPromptState.swift Changelog.swift GuideState.swift FeedbackKit.swift UsageData.swift UsageSettings.swift tests/main.swift -o build/selfcheck && build/selfcheck

/// Our item's frame as the bar currently lays it out; the walks below re-lay it out while they run, like MenuBarAgent.
final class Bar: @unchecked Sendable {
    private let lock = NSLock()
    private var frame: CGRect?
    init(_ x: CGFloat?) { frame = x.map(at) }
    func own() -> CGRect? { lock.withLock { frame } }
    func move(_ x: CGFloat?) { lock.withLock { frame = x.map(at) } }
}
func at(_ x: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: 22, height: 24) }
/// settledRead must run off main (its own() hops to main): run it on a global queue and serve main until it returns.
func offMain<T>(_ body: @escaping () -> T) -> T {
    var out: T?
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { out = body(); done.signal() }
    while done.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date() + 0.01) }
    return out!
}

// Issue #7 follow-up (1.3.4 log 15:50:06): the cached hide had just made macOS drop iStat Menus' items right of us, so our
// item moved 2929 → 3289 while the walk still held a neighbour's pre-shift x: it read left of us and was hidden too.
var bar = Bar(2929)
precondition(offMain { settledRead({ bar.move(3289); return "walk" }, bar.own) } == nil, "our item moved during the walk: re-read")

// Live repro 2026-10-30 (PFLIP, width flipping every 0.4 s): wide and back within one walk, so before == after, yet the
// walk read the other apps in the other layout (iStat, left of us, flipped allowed/denied).
bar = Bar(3717)
precondition(offMain { settledRead({ bar.move(3897); usleep(100_000); bar.move(3717); return "walk" }, bar.own) } == nil,
             "our item moved and came back during the walk: re-read")

// Same live repro, sampled build: our item stayed put through the whole walk, yet iStat and Slack still came back in the
// previous layout — other apps' AX frames trail a re-layout. A move shortly before the walk must count too.
bar = Bar(1156)
DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { bar.move(1336) }
precondition(offMain { settledRead({ "walk" }, bar.own) } == nil, "our item moved just before the walk: other apps may still lag")

bar = Bar(2929)
let still = offMain { settledRead({ usleep(50_000); return "walk" }, bar.own) }
precondition(still?.0 == "walk" && still?.1 == at(2929), "still: use the walk and our frame from the same read")
precondition(offMain { settledRead({ "walk" }, Bar(nil).own) }?.0 == "walk", "own item not found throughout: pass on, applyHide releases")
bar = Bar(2929)
precondition(offMain { settledRead({ bar.move(nil); return "walk" }, bar.own) } == nil, "own item vanished mid-walk: re-read")

// MenuBarAgent shows an allowed bundle only when it runs from inside /Applications and LaunchServices resolves its id to
// that same copy (probe matrix 2026-10-30: top-level and nested-in-/Applications shown, ~/Library/Application Support not).
let u = { (p: String) in URL(fileURLWithPath: p) }
let top = u("/Applications/SHBP Top.app"), nested = u("/Applications/iStat Menus.app/Contents/Resources/iStat Menus Menubar.app")
let support = u("/Users/x/Library/Application Support/iStat Menus 7/iStat Menus Menubar.app")
precondition(menuBarCanShow(running: top, resolved: top), "top-level /Applications app")
precondition(menuBarCanShow(running: nested, resolved: nested), "helper nested in an /Applications app")
precondition(!menuBarCanShow(running: support, resolved: support), "runs from Application Support")
precondition(!menuBarCanShow(running: nested, resolved: support), "LaunchServices picks another copy")
precondition(!menuBarCanShow(running: nested, resolved: nil), "id unknown to LaunchServices")
precondition(!menuBarCanShow(running: u("/Applications-old/X.app"), resolved: u("/Applications-old/X.app")), "prefix, not a folder")

// Settings › "Apps on both sides of the icon": the allow-list is per bundle, so an app with items left and right of us
// (iStat Menus) is shown whole (default) or hidden whole.
let seenRight: Set = ["com.bjango.istatmenus.status", "HamedElfayome.Claude-Usage"]
let seenLeft: Set = ["com.bjango.istatmenus.status", "ru.keepcoder.Telegram"]
precondition(rightOfUs(seenRight, seenLeft, splitHides: false) == seenRight, "split app shown: default, as before")
precondition(rightOfUs(seenRight, seenLeft, splitHides: true) == ["HamedElfayome.Claude-Usage"], "split app hidden")

// Relaunch repro 2026-11-04: Agents Monitor quit and relaunched while hiding never showed up in the walk (an item created
// while its app is off the list is not placed, so AX never lists it): known apps are allowed though absent from the walk.
let known: Set = ["com.roy.agentsmonitor", "com.padina.vaultbar"]
precondition(visibleBundles(hidden: true, right: ["com.roy.meetalert"], left: [], parked: [], known: known,
                            denied: ["com.padina.vaultbar"]) == ["com.roy.meetalert", "com.roy.agentsmonitor"],
             "hidden: relaunched known app allowed ahead, one seen left of us still denied")
precondition(visibleBundles(hidden: false, right: [], left: [], parked: [], known: known, denied: ["com.padina.vaultbar"])
             == known, "shown: every known app, denied ones too")

// New-app repro 2026-12-11: a never-seen app launched under a list without it was neither on
// the bar nor in AX until its id was allowed; an always-hidden app relaunched the same way vanished from the icon bar.
// Running bundles none of whose pids has shown an item yet are allowed, whatever the other rules say.
let running: [(id: String, path: String?, pid: pid_t)] = [
    ("com.example.newapp", "/Applications/New App.app", 10),
    ("com.espanso.espanso", "/Applications/Espanso.app", 11),  // its item is on pid 11 ...
    ("com.espanso.espanso", "/Applications/Espanso.app", 12),  // ... pid 12 has none
    ("com.vpn.helper", nil, 13),  // no bundleURL: can't rule out /Applications
    ("com.apps.old", "/Applications-old/Old.app", 14),  // prefix trap
    ("com.helper.nested", "/Applications/Host.app/Contents/Library/LoginItems/Helper.app", 15),
    ("com.appsupport.agent", "/Users/x/Library/Application Support/Agent.app", 16),  // never shows anyway
]
precondition(unseenBundles(running, seen: [11]) == ["com.example.newapp", "com.vpn.helper", "com.helper.nested"],
             "unseen: new app, nil path and nested helper allowed; seen sibling, /Applications-old and App Support not")
precondition(unseenBundles(running, seen: [10, 11, 13, 15]).isEmpty, "every candidate seen: nothing extra allowed")

// New menu bar apps = Shown: a new app seen left of us stays allowed until the next hide; Hidden (shownNew empty): denied.
precondition(nextDenied([], left: ["com.example.newapp"], right: [], shownNew: ["com.example.newapp"]).isEmpty,
             "shown new app: not denied while it waits for the next hide")
precondition(nextDenied(["com.a"], left: ["com.example.newapp"], right: ["com.a"], shownNew: [])
             == ["com.example.newapp"], "hidden new app: denied like any app left of us; one seen right of us leaves")

// Ko-fi support card: MeetAlert's ask rules, counted in tidy-ups (reveal → use → auto-hide).
let day = SupportPromptState.day, install = Date(timeIntervalSince1970: 1_794_528_000)  // 2026-11-13
func mayAsk(_ s: SupportPromptState, day d: Double, tidyUps: Int = 50, version: String = "1.7.0") -> Bool {
    s.mayAsk(now: install.addingTimeInterval(d * day), installDate: install, tidyUps: tidyUps, appVersion: version)
}
var ask = SupportPromptState()
precondition(!mayAsk(ask, day: 6.9), "first ask: not before 7 days")
precondition(!mayAsk(ask, day: 60, tidyUps: 40) && !mayAsk(ask, day: 60, tidyUps: 0), "never at 40 tidy-ups or fewer")
precondition(mayAsk(ask, day: 7, tidyUps: 41), "7 days and more than 40 tidy-ups")
ask.record(.snooze, now: install.addingTimeInterval(10 * day), appVersion: "1.7.0")
precondition(!mayAsk(ask, day: 23.9) && mayAsk(ask, day: 24), "snooze: 14 days")
ask = SupportPromptState()
ask.record(.support, now: install.addingTimeInterval(10 * day), appVersion: "1.7.0")
precondition(!mayAsk(ask, day: 189) && mayAsk(ask, day: 190), "a tip: 180 days quiet")
ask = SupportPromptState()
ask.record(.never, now: install.addingTimeInterval(10 * day), appVersion: "1.7.0")
precondition(!mayAsk(ask, day: 300, version: "1.9.0"), "never: a feature release must not undo it")
precondition(!mayAsk(ask, day: 50, version: "2.0.0"), "never: a major release within 90 days must not undo it")
precondition(mayAsk(ask, day: 100, version: "2.0.0"), "never: next major and 90 days")
ask = SupportPromptState()
for d in [10.0, 40, 70] { ask.recordShown(install.addingTimeInterval(d * day)) }
precondition(!mayAsk(ask, day: 300) && mayAsk(ask, day: 376), "at most 3 asks per rolling 365 days")
ask = SupportPromptState()
ask.recordShown(install.addingTimeInterval(10 * day))
precondition(!mayAsk(ask, day: 10.1) && mayAsk(ask, day: 24), "a card cut off by a quit counts as a snooze")
precondition((try? JSONDecoder().decode(SupportPromptState.self, from: Data("{}".utf8))) == SupportPromptState(), "empty state decodes")
let partial = try! JSONDecoder().decode(SupportPromptState.self, from: Data(#"{"snoozedUntil":0,"futureKey":1}"#.utf8))
precondition(partial.snoozedUntil == Date(timeIntervalSinceReferenceDate: 0) && partial.shownAt.isEmpty,
             "old or partial state: known keys survive missing and unknown ones")

// Guide pages (GuideContent.swift, read as text: it needs the whole app): each opens with its list, id and stamps on one line,
// as the release script greps them; ids unique per list; stamps "NEXT" or a version. Lengths and fit: `--render-guide`.
let guideSource = try! String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("GuideContent.swift"), encoding: .utf8)
let pageLine = try! NSRegularExpression(pattern: #"GuidePage\((tour|news): "([^"]+)", introduced: "([^"]+)"(, updated: "([^"]+)")?,$"#,
                                        options: .anchorsMatchLines)
let pageHits = pageLine.matches(in: guideSource, range: NSRange(guideSource.startIndex..., in: guideSource)).map { m in
    (1...5).map { Range(m.range(at: $0), in: guideSource).map { String(guideSource[$0]) } }
}
precondition(!pageHits.isEmpty && pageHits.count == guideSource.components(separatedBy: "GuidePage(").count - 1,
             "every GuidePage( opens with its list, id and stamps on one line")
precondition(Set(pageHits.map { "\($0[0]!) \($0[1]!)" }).count == pageHits.count, "guide page ids unique per list")
precondition(pageHits.allSatisfy { [$0[2], $0[4]].allSatisfy { s in s.map { $0 == "NEXT" || GuideVersion($0) != nil } ?? true } },
             "guide stamps are NEXT or a version")
precondition(guideSource.range(of: #"static let reviewedFor = "[0-9.]+""#, options: .regularExpression) != nil, "reviewedFor on its own line")

// Feedback card (MeetAlert's FeedbackTests): first ask after 7 days and 10 tidy-ups, 60 days between asks, 3 per install,
// ≥ 14 days from the Ko-fi card; a sent bug report holds the Ko-fi ask until the next version or 30 days.
func mayFeedback(_ s: FeedbackPromptState, day d: Double, uses: Int = 20, other: Date? = nil) -> Bool {
    s.mayAsk(now: install.addingTimeInterval(d * day), installDate: install, uses: uses, otherCardShownAt: other)
}
var fb = FeedbackPromptState()
precondition(!mayFeedback(fb, day: 6.9) && !mayFeedback(fb, day: 8, uses: 9) && mayFeedback(fb, day: 7, uses: 10), "feedback: first ask 7 days and 10 tidy-ups")
precondition(!fb.holdsSupportAsk(now: install, appVersion: "1.9.0"), "no bug sent: no hold")
fb.recordBugSent(now: install, appVersion: "1.9.0")
precondition(fb.holdsSupportAsk(now: install.addingTimeInterval(29 * day), appVersion: "1.9.0"), "bug sent: Ko-fi ask held for 29 days")
precondition(!fb.holdsSupportAsk(now: install.addingTimeInterval(30 * day), appVersion: "1.9.0"), "... but not 30")
precondition(!fb.holdsSupportAsk(now: install.addingTimeInterval(day), appVersion: "1.9.1"), "... nor in the next version")
precondition(try! JSONDecoder().decode(FeedbackPromptState.self, from: JSONEncoder().encode(fb)) == fb, "feedback state round-trips")
precondition(try! JSONDecoder().decode(FeedbackPromptState.self, from: Data("{}".utf8)) == FeedbackPromptState(), "empty feedback state decodes")
fb = FeedbackPromptState()
let fbShown = install.addingTimeInterval(8 * day)
fb.recordShown(fbShown); fb.record(.notNow, now: fbShown)
precondition(!mayFeedback(fb, day: 8 + 59) && mayFeedback(fb, day: 8 + 60), "feedback: not now = 60 days")
fb.record(.report(.bug), now: fbShown)
precondition(!mayFeedback(fb, day: 8 + 119) && mayFeedback(fb, day: 8 + 120), "feedback: a report = 120 days quiet")
fb = FeedbackPromptState(); fb.record(.never, now: install)
precondition(!mayFeedback(fb, day: 5000), "feedback: never is forever")
fb = FeedbackPromptState()
for i in 0..<3 { fb.recordShown(install.addingTimeInterval(Double(10 + i * 100) * day)) }
precondition(!mayFeedback(fb, day: 1000), "feedback: 3 asks per install")
let koFiShown = install.addingTimeInterval(10 * day)
precondition(!mayFeedback(FeedbackPromptState(), day: 23.9, other: koFiShown) && mayFeedback(FeedbackPromptState(), day: 24, other: koFiShown),
             "feedback: 14 days from the Ko-fi card")

// GitHub fallback (no relay): the URL stays short for Hebrew and emoji and prefills the issue-form fields.
let fbApp = FeedbackApp(name: "SmartHiddenBar", slug: "smarthiddenbar", repo: "roypadina/SmartHiddenBar")
let longURL = FeedbackClient.githubURL(fbApp, kind: .bug, title: "באג", details: String(repeating: "סמל 🔔 ", count: 600), diagnostics: ["v1"])
precondition(longURL.absoluteString.utf8.count <= 6000 && longURL.absoluteString.contains("what-happened="), "fallback URL: short, bug field")
let featureItems = URLComponents(url: FeedbackClient.githubURL(fbApp, kind: .feature, title: "Zoom & Meet", details: "x", diagnostics: ["v1"]),
                                 resolvingAgainstBaseURL: false)!.queryItems!
precondition(featureItems.first { $0.name == "template" }?.value == "feature_request.yml" && featureItems.first { $0.name == "title" }?.value == "Zoom & Meet"
             && featureItems.first { $0.name == "problem" }?.value == "x\n\nv1", "fallback URL: feature template, title, problem field")

// Usage data: the report is the whole list of what is ever sent; pin its keys and the settings snapshot's keys and values.
precondition(MainActor.assumeIsolated { UsageData.blocked }, "never sends or counts from the self-check")
let usage = UserDefaults(suiteName: "SmartHiddenBarSelfCheck")!
usage.removePersistentDomain(forName: "SmartHiddenBarSelfCheck")
usage.set(["com.secret.app", "com.private.thing"], forKey: "alwaysHidden")
usage.set("A1:B2", forKey: "toggleShortcut")
usage.set(["Studio Display": "toggle"], forKey: "clickModes")
usage.set(-1, forKey: "autoRehideSeconds")
let snap = UsageSettings.snapshot(usage, clickModes: ["cycle", "toggle"], launchAtLogin: true, accessibility: true, screenRecording: false)
precondition(Set(snap.keys) == ["itemsHidden", "disabled", "autoRehide", "hoverReveal", "clickEmptyBar", "splitApps", "newApps", "clickMode", "multiDisplay",
                                "iconStyle", "iconBarNames", "iconBarSizeDefault", "iconBarSize", "alwaysHidden", "shortcutToggle", "shortcutBar", "shortcutApps",
                                "shortcutSettings", "shortcutQuit", "accessibility", "screenRecording", "launchAtLogin"], "settings snapshot keys")
precondition(snap["alwaysHidden"] == "1-2" && snap["shortcutToggle"] == "true" && snap["shortcutBar"] == "false" && snap["autoRehide"] == "leave"
             && snap["clickMode"] == "cycle+toggle" && snap["multiDisplay"] == "true" && snap["itemsHidden"] == "true", "settings snapshot values")
precondition(snap.values.allSatisfy { $0.count <= 12 }, "settings carry enums/bools/buckets only")
precondition(UsageData.launchCounts(wasRunning: true) == ["launches", "uncleanExits"]
             && MainActor.assumeIsolated { UsageData.updateSettings(info: [:], defaults: usage, sparkle: false) } == ["updateChecks": "none"]
             && UsageData.installSource(app: URL(fileURLWithPath: "/tmp/X.app"), sandboxed: true, caskrooms: ["/nonexistent"]) == "unknown", "usage kit")
precondition(UsageSettings.snapshot(usage, clickModes: [], launchAtLogin: false, accessibility: false, screenRecording: false)["clickMode"] == "none", "no screens: none")
precondition(UsageSettings.snapshot(usage, clickModes: ["cycle", "toggle", "bar", "x"], launchAtLogin: false, accessibility: false, screenRecording: false)["clickMode"] == "other",
             "click mode value stays within the relay's 16 characters")
let report = MainActor.assumeIsolated { UsageData.report(installDate: Date(timeIntervalSinceNow: -10 * 86400), settings: snap, counts: ["tidyUps": 3], now: Date()) }
precondition(Set(report.keys) == ["app", "install", "day", "version", "build", "os", "arch", "lang", "installAge", "settings", "counts", "otherApps"], "report keys")
precondition(report["installAge"] as? String == "8-30", "install age bucket")
let reportText = String(data: try! JSONSerialization.data(withJSONObject: report), encoding: .utf8)!
precondition(!reportText.contains("secret") && !reportText.contains("Studio") && !reportText.contains("A1:B2"), "report holds no app names, displays or shortcuts")
precondition(UsageData.bucket(0) == "0" && UsageData.bucket(4) == "3-5" && UsageData.bucket(50) == "11+", "buckets")
usage.removePersistentDomain(forName: "SmartHiddenBarSelfCheck")

// Bug-report log: other apps' names, bundle ids and paths are hidden; plain hide results stay.
let logLines = [
    ("2026-12-11T21:25:11Z hide: me 2033 denied +[] -[\"com.example.one\", \"com.example.two\"]", "2026-12-11T21:25:11Z hide: me 2033 denied +[] -[<app>, <app>]"),
    ("2026-12-11T21:36:37Z apps: +[\"com.example.three x=2252\"] -[]", "2026-12-11T21:36:37Z apps: +[<app>] -[]"),
    ("2026-12-11T21:40:22Z hide: active 54 allowed, 26 denied", "2026-12-11T21:40:22Z hide: active 54 allowed, 26 denied"),
    ("2026-12-11T21:40:59Z hide: Secret Tool can't stay on the bar while hiding: macOS shows only apps run from /Applications (runs from /Users/someone/Library/Application Support/Secret Tool/Helper.app, LaunchServices: none)",
     "2026-12-11T21:40:59Z hide: <app> can't stay on the bar while hiding: macOS shows only apps run from /Applications (runs from <path>, LaunchServices: <path>)"),
    ("2026-12-11T21:41:00Z hide: My Private App kept off the bar by macOS (System Settings › Menu Bar › Allow in the Menu Bar), not by us",
     "2026-12-11T21:41:00Z hide: <app> kept off the bar by macOS (System Settings › Menu Bar › Allow in the Menu Bar), not by us"),
    ("2026-12-11T21:40:59Z hide: Foo can't stay on the bar while hiding: macOS shows only apps run from /Applications (runs from /Users/someone/Applications/Foo.app/Contents/Library/LoginItems/Foo Helper.app, LaunchServices: /Applications/Foo.app/Contents/Library/LoginItems/Foo Helper.app)",
     "2026-12-11T21:40:59Z hide: <app> can't stay on the bar while hiding: macOS shows only apps run from /Applications (runs from <path>, LaunchServices: <path>)"),
    ("2026-12-11T21:42:00Z launch: running /Users/someone/Dev/Some App.app, LaunchServices resolves /Applications/Some App.app", "2026-12-11T21:42:00Z launch: running <path>, LaunchServices resolves <path>"),
    ("2026-12-11T21:42:01Z launch: unregistering duplicate /Volumes/X/SmartHiddenBar.app from LaunchServices", "2026-12-11T21:42:01Z launch: unregistering duplicate <path> from LaunchServices"),
    ("2026-12-11T21:41:01Z new menu bar apps, hidden: [\"com.example.newapp\"]", "2026-12-11T21:41:01Z new menu bar apps, hidden: [<app>]"),
]
for (raw, expected) in logLines { precondition(UsageSettings.redact(raw) == expected, "log redaction: \(UsageSettings.redact(raw))") }

print("selfcheck: ok")

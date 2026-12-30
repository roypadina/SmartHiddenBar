import SwiftUI

/// Match the active switch appearance without ordering the window onscreen.
private final class FeedbackRenderActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    @objc(_hasActiveAppearance) var active: Bool { true }
    @objc(hasKeyAppearance) var keyAppearance: Bool { true }
}

/// `--render-feedback <dir>`: the feedback card and the report form as PNGs, light and dark (review only). Draws offscreen:
/// no status item, Accessibility, Sparkle, defaults or log.
@MainActor
func renderFeedback(to dir: URL, welcomeStage: String? = nil) -> Bool {
    _ = NSApplication.shared
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let app = FeedbackApp(name: "SmartHiddenBar", slug: "smarthiddenbar", repo: "roypadina/SmartHiddenBar", compiledEndpoint: "http://127.0.0.1:8787",
                          diagnostics: { ["Accessibility: granted", "Screen Recording: not granted", "Items: hidden"] },
                          supporterNote: "Tipped on Ko-fi? Add your Ko-fi name and your request goes to the front of my queue.")
    func png<V: View>(_ view: V, width: CGFloat, name: String, dark: Bool) -> Bool {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        host.frame.size = CGSize(width: width, height: host.fittingSize.height)
        let window = welcomeStage != nil
            ? FeedbackRenderActiveWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            : NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))  // let SwiftUI settle before drawing
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        return (try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))) != nil
    }
    var ok = true
    if let welcomeStage {
        let endpoint = UsageData.endpoint
        defer { UsageData.endpoint = endpoint }
        UsageData.endpoint = { app.endpoint }
        for dark in [false, true] {
            ok = png(WelcomeView(onOpenSettings: {}, onDone: {}).environment(\.controlActiveState, .key), width: 440,
                     name: "SmartHiddenBar-\(welcomeStage)", dark: dark) && ok
        }
        return ok
    }
    for dark in [false, true] {
        ok = png(FeedbackCardView(appName: "SmartHiddenBar", accent: Theme.calm, onAccent: Theme.onCalm), width: 396, name: "card", dark: dark) && ok
        for kind in FeedbackKind.allCases {
            let model = FeedbackFormModel(app: app, kind: kind)
            if kind == .bug { model.title = "Icons reappear after sleep"; model.details = "After waking the Mac the hidden items are back on the bar." }
            ok = png(FeedbackForm(model: model), width: 500, name: "form-\(kind.rawValue)", dark: dark) && ok
        }
        let sent = FeedbackFormModel(app: app, kind: .bug)
        sent.phase = .sent(42, URL(string: "https://github.com/roypadina/SmartHiddenBar/issues/42")!)
        ok = png(FeedbackForm(model: sent), width: 500, name: "form-sent", dark: dark) && ok
        let failed = FeedbackFormModel(app: app, kind: .bug)
        failed.title = "Crash on wake"; failed.details = "x"; failed.phase = .failed(.offline)
        ok = png(FeedbackForm(model: failed), width: 500, name: "form-failed", dark: dark) && ok
    }
    if ok { print("wrote \(dir.path)") }
    return ok
}

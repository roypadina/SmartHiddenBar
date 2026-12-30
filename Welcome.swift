import PadinaDesignSystem
import ServiceManagement
import SwiftUI

/// First-launch welcome (MBX-18): why the app exists, how to use it, how to get back in without the icon (MBX-8),
/// the login item (MBX-17) and the Accessibility grant. Shown once from applicationDidFinishLaunching, again from Settings.
@MainActor
enum WelcomeWindow {
    private static var window: NSWindow?
    static var isShowing: Bool { window?.isVisible == true }  // the guide waits for it

    static func show() {
        if window?.isVisible != true {  // rebuilt each time so the shortcut text is current
            let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView(
                onOpenSettings: { lister.openSettings(); window?.close() },
                onDone: { window?.close() })))
            w.title = "Welcome"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        if let window {
            UsageData.holdUntilClosed(window)
            AccessoryWindows.shared.show(window)
        }
    }
}

struct WelcomeView: View {
    let onOpenSettings: () -> Void
    let onDone: () -> Void
    @State private var trusted = AXIsProcessTrusted()
    @Environment(\.pdTheme) private var theme

    var body: some View {
        PDSetupSheet("Welcome to SmartHiddenBar") {
            HStack(alignment: .top, spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                Text("A MacBook notch leaves little room in the menu bar, and macOS quietly drops the icons that don't fit. SmartHiddenBar tucks away the ones you rarely need and keeps them one click away.")
                    .foregroundStyle(theme.secondaryInk).fixedSize(horizontal: false, vertical: true)
            }
            PDGroup {
                row("menubar.rectangle", "SmartHiddenBar lives in the menu bar.",
                    "⌘-drag its icon to the right. Everything to its left hides. Click the icon to show or hide those items.")
                row("rectangle.split.3x1", "Hidden items stay one click away.",
                    "⌥-click the icon\(Shortcut.stored("barShortcut").map { ", or press \($0.label)," } ?? "") to open the icon bar. Pick an item to use its menu without unhiding anything.")
                row("hand.raised", "Needs Accessibility access.",
                    "SmartHiddenBar reads other apps' menu bar items through Accessibility. Without it, nothing hides.")
                row("questionmark.circle", "Icon missing?",
                    "Open SmartHiddenBar again from Applications to get Settings, or check System Settings > Menu Bar.")
            }
            PDGroup { LaunchAtLoginToggle() }
            UsageDataWelcomeToggle()
            SupportBox()
        } leading: {
            if trusted {
                Button("Open Settings", action: onOpenSettings).pdButton(tip: "Clicks, shortcuts and what stays hidden")
            } else {
                // Adds SmartHiddenBar to System Settings > Privacy & Security > Accessibility.
                Button("Allow Accessibility…") {
                    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                }
                .pdButton(tip: "macOS asks for your OK")
            }
        } buttons: {
            Button("Done", action: onDone).keyboardShortcut(.defaultAction).pdButton(.filled, tip: "Close this window (Return)")
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)  // the window takes all of it: without this the rows are squeezed
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()  // the user may have granted it in System Settings
        }
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        PDBlock {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(theme.accent).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(PDType.rowTitle)
                    Text(detail).font(PDType.meta).foregroundStyle(theme.secondaryInk).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Settings > General and the welcome window (MBX-17): user action only, status re-read on activation.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status

    var body: some View {
        Group {
            PDToggle("Open at Login", caption: status == .notFound ? "Move SmartHiddenBar to Applications to open it at login." : "", isOn: Binding(
                get: { status == .enabled },
                set: { on in
                    do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
                    catch { log("login item: \(error)") }
                    status = SMAppService.mainApp.status
                }))
            if status == .requiresApproval {
                PDBlock {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        .pdButton(small: true, tip: "Opens System Settings, where macOS asks for your OK")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status  // the user may change it in System Settings
        }
    }
}

/// Quiet Ko-fi box (house style H1): the app's own next step stays the primary button, so this one is quiet.
struct SupportBox: View {
    var body: some View {
        PDGroup {
            PDLine("Free and open source", caption: "If SmartHiddenBar saves you time, a coffee on Ko-fi keeps the next one coming.", strong: true) {
                Link("Support on Ko-fi ☕", destination: kofiURL).pdButton(tip: "Open ko-fi.com in the browser")
            }
        }
    }
}

/// The switch with one short line, for the Welcome window. The same in every app.
private struct UsageDataWelcomeToggle: View {
    @State private var on = UsageData.enabled

    private var binding: Binding<Bool> {
        Binding(get: { on }, set: { value in
            on = value
            UsageData.enabled = value
        })
    }

    var body: some View {
        if !UsageData.endpoint().isEmpty {
            PDGroup {
                PDToggle(
                    "Share anonymous usage data",
                    caption: "Once a day, with a random ID: app and macOS versions, settings, use counts and which of my other apps are installed. Change it later in Settings › Usage Data.",
                    isOn: binding
                )
            }
        }
    }
}

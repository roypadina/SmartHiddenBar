import PadinaDesignSystem
import SwiftUI

/// SmartHiddenBar's side of the guide kit (GuideState.swift + GuideWindow.swift are vendored and identical in every app):
/// the adapter, the pages and their pictures. A change users can see updates this file in the same change: a `news` page
/// stamped NEXT (or, for a feature that has one, an updated stamp of NEXT plus a changed line), every `tour` page that
/// describes it, and the CHANGELOG.
@MainActor
enum GuideApp {
    static let name = "SmartHiddenBar"
    /// The shared look with the app's accent: the guide window's colours.
    static let theme = PDTheme()
    static let releaseNotes = URL(string: "https://apps.roypadina.synology.me/apps/smarthiddenbar/")!
    static var version: String { Lister.appVersion }
    /// Other things the guide waits for: Welcome, the Ko-fi and feedback cards, the icon bar, a shortcut being recorded.
    static var isBusy: Bool {
        WelcomeWindow.isShowing || lister.supportPromptShowing || lister.feedbackCardShowing || lister.bar.isVisible || HotKeys.shared.recording != nil
    }
    /// The app's other windows open the same way: Dock tile while open, forceful activation (AccessoryWindows).
    static func present(_ window: NSWindow) { AccessoryWindows.shared.show(window) }

    /// A release with Added/Changed entries that deliberately gets no What's New page: set to that version.
    static let reviewedFor = "1.10.1"

    static let tour: [GuidePage] = [
        GuidePage(tour: "menu-bar", introduced: "1.8.0",
                  title: "SmartHiddenBar lives in the menu bar",
                  text: "⌘-drag the SmartHiddenBar icon to the right in the menu bar. Every item to its left hides. Right-click the icon for its menu, where this guide lives too.",
                  picture: "A menu bar with a notch, a few app icons and the SmartHiddenBar icon to their right.", art: .menuBar),
        GuidePage(tour: "click", introduced: "1.8.0",
                  title: "Click to show, click again for more",
                  text: "On the built-in display, one click shows the hidden items, a second opens the icon bar with what is still off the menu bar, a third hides them. Settings › Click sets this per display.",
                  picture: "Three menu bars: items hidden, items shown, and the icon bar open.", art: .click),
        GuidePage(tour: "icon-bar", introduced: "1.8.0",
                  title: "The icon bar holds the overflow",
                  text: "⌥-click the icon, or press ⌃⌥B (the default shortcut), to open the icon bar: every item that is off the menu bar right now. Click one to use its menu without showing the rest.",
                  picture: "The icon bar open under the SmartHiddenBar icon, with three app icons.", art: .iconBar),
        GuidePage(tour: "apps", introduced: "1.8.0",
                  title: "Every menu bar app in one list",
                  text: "Right-click the icon and open Menu Bar Apps: every third-party menu bar app, by name. Pick one to use its menu under the SmartHiddenBar icon, even while it is hidden.",
                  picture: "The right-click menu with Menu Bar Apps open on a list of apps.", art: .apps),
        GuidePage(tour: "always-hidden", introduced: "1.8.0", updated: "1.8.2",
                  changed: "New menu bar apps: Shown or Hidden, never Always Hidden.",
                  title: "Keep some apps always hidden",
                  text: "In Settings › Always Hidden, switch on the apps that stay off the menu bar even while items are shown. Reach them from the icon bar. Above the list, choose whether a newly installed menu bar app starts Shown or Hidden.",
                  picture: "The Always Hidden section of Settings with two apps switched on.", art: .alwaysHidden),
        GuidePage(tour: "rehide", introduced: "1.8.0",
                  title: "Items can hide again by themselves",
                  text: "Settings › General › Auto-rehide after hides the items again after a few seconds, or when the pointer leaves the menu bar. Hovering or clicking empty menu bar space can show them too.",
                  picture: "The General section of Settings with auto-rehide and the empty menu bar space switches.", art: .general),
        GuidePage(tour: "reopen", introduced: "1.8.0",
                  title: "If the icon goes missing",
                  text: "macOS can drop the SmartHiddenBar icon when the menu bar is full. Open SmartHiddenBar again from Applications to get Settings, or press a shortcut you set in Settings › Shortcuts.",
                  picture: "The SmartHiddenBar app icon opening the Settings window.", art: .reopen)
    ]

    /// What's New pages, one per feature worth showing after an update.
    static let news: [GuidePage] = [
        GuidePage(news: "guide", introduced: "1.8.0",
                  title: "New: the SmartHiddenBar Guide",
                  text: "A short guide walks through hiding items, the icon bar and Settings. Open it any time from the right-click menu, About or Settings › General.",
                  picture: "The first page of the SmartHiddenBar Guide.", art: .menuBar, guide: "menu-bar"),
        GuidePage(news: "new-apps", introduced: "1.8.2",
                  title: "New menu bar apps always show up",
                  text: "A menu bar app installed or relaunched while items were hidden no longer goes missing. In Settings › Always Hidden, choose whether new apps start Shown or Hidden; it never puts them on the Always Hidden list.",
                  picture: "The Always Hidden section of Settings with New menu bar apps set to Shown.", art: .alwaysHidden, guide: "always-hidden"),
        GuidePage(news: "update-choice", introduced: "1.11.0",
                  title: "Choose when updates appear",
                  text: "In Settings › Updates, choose when a pop-up tells you about a new version: when it is out, once a week or never. Settings and the menu always show it. Drag the pop-up to move it or click Later for a reminder.",
                  picture: "The update choices in Settings.", art: .updates),
        GuidePage(news: "fixes", introduced: "1.9.1", updated: "1.10.1",
                  changed: "Lists the fixes in this update",
                  title: "Fixes in this update",
                  text: "A report or a request you typed but did not send is back when you open its window again, also after a quit, an update or a crash.",
                  picture: "A menu bar with a notch, a few app icons and the SmartHiddenBar icon to their right.", art: .menuBar)
    ]
}

/// One picture per page; a What's New page adds its case here and its view in `GuidePicture`.
enum GuideArt: CaseIterable { case menuBar, click, iconBar, apps, alwaysHidden, general, reopen, updates }

/// One page's picture. Drawn mocks with made-up apps: the real menu bar and Settings list the user's own apps,
/// which must never show in a picture. Only SmartHiddenBar's own icons are real.
struct GuidePicture: View {
    let art: GuideArt

    var body: some View {
        switch art {
        case .updates:
            UpdateSettingsRows(checks: .constant(true), choice: .constant(.weekly),
                               automaticInstall: false, version: "2.4.0", canCheck: true,
                               showWhatsNew: {}, openReleaseNotes: {}, check: {})
                .frame(width: 470)
        case .menuBar: menuBar(shown: true, wide: true, mark: true)
        case .click: click
        case .iconBar: iconBar
        case .apps: apps
        case .alwaysHidden: alwaysHidden
        case .general: general
        case .reopen: reopen
        }
    }

    /// Made-up menu bar apps: a symbol and a colour each.
    private static let samples: [(name: String, symbol: String, color: Color)] = [
        ("Cloud Notes", "cloud", .blue), ("Radio Player", "music.note", .pink), ("Power Meter", "bolt", .orange),
        ("Rain Watch", "drop", .teal), ("Focus Timer", "timer", .purple)
    ]

    /// SmartHiddenBar's own menu bar icon for that state (as `updateIcon` draws it).
    private func shbIcon(shown: Bool) -> some View {
        Image(nsImage: NSImage(named: shown ? "menubar-shown" : "menubar-hidden")
              ?? NSImage(systemSymbolName: shown ? "chevron.left" : "chevron.right", accessibilityDescription: nil)!)
            .renderingMode(.template)
    }

    /// A menu bar with a notch: menu titles left, the hideable items, our icon, the system items right.
    private func menuBar(shown: Bool, wide: Bool = false, mark: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "apple.logo")
            Text("File").fontWeight(.semibold).fixedSize()
            if wide { Text("Edit").fixedSize() }
            Spacer(minLength: 6)
            if shown { ForEach(Self.samples.prefix(3), id: \.name) { Image(systemName: $0.symbol) } }
            shbIcon(shown: shown)
                .padding(3)
                .background(mark ? AnyShapeStyle(.tint.opacity(0.3)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
            Image(systemName: "battery.75percent")
            Image(systemName: "wifi")
            Text("Mon 9:41").fixedSize()
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .frame(width: wide ? 470 : 400, height: 26)
        .overlay(alignment: .leading) {  // the notch, at the same place in every bar
            RoundedRectangle(cornerRadius: 6).fill(.black).frame(width: wide ? 100 : 80, height: 22).padding(.leading, wide ? 110 : 90)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator, lineWidth: 0.5))
    }

    private func appIcon(_ app: (name: String, symbol: String, color: Color), size: CGFloat = 26) -> some View {
        Image(systemName: app.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(app.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }

    /// The icon bar: a row of app icons on the menu material.
    private func strip(_ apps: ArraySlice<(name: String, symbol: String, color: Color)>) -> some View {
        HStack(spacing: 10) { ForEach(apps, id: \.name) { appIcon($0) } }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }

    private func step(_ label: String) -> some View {
        Text(label).font(.callout.weight(.semibold)).foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
    }

    private var click: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) { step("Hidden"); menuBar(shown: false, mark: true) }
            HStack(alignment: .top) { step("Click 1"); menuBar(shown: true, mark: true) }
            HStack(alignment: .top) {
                step("Click 2")
                VStack(alignment: .trailing, spacing: 4) {
                    menuBar(shown: true, mark: true)
                    strip(Self.samples.suffix(2)).padding(.trailing, 70)
                }
            }
        }
    }

    private var iconBar: some View {
        VStack(alignment: .trailing, spacing: 6) {
            menuBar(shown: false, wide: true, mark: true)
            strip(Self.samples.prefix(3)).padding(.trailing, 60)
        }
    }

    private func card<C: View>(width: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }

    private func menuRow(_ text: String, image: AnyView? = nil, submenu: Bool = false, selected: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let image { image }
            Text(text).lineLimit(1)
            Spacer(minLength: 4)
            if submenu { Image(systemName: "chevron.right").font(.caption) }
        }
        .font(.callout)
        .foregroundStyle(selected ? .white : .primary)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 5))
    }

    private var apps: some View {
        HStack(alignment: .top, spacing: 4) {
            card(width: 200) {
                VStack(alignment: .leading, spacing: 1) {
                    menuRow("Show Items")
                    menuRow("Disable SmartHiddenBar")
                    menuRow("Menu Bar Apps", submenu: true, selected: true)
                    Divider().padding(.vertical, 3)
                    menuRow("Check for Updates…")
                    Divider().padding(.vertical, 3)
                    menuRow("Settings…")
                    Divider().padding(.vertical, 3)
                    menuRow("About SmartHiddenBar")
                    menuRow("SmartHiddenBar Guide")
                }
                .padding(5)
            }
            card(width: 170) {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Self.samples.sorted { $0.name < $1.name }, id: \.name) { app in menuRow(app.name, image: AnyView(appIcon(app, size: 16))) }
                }
                .padding(5)
            }
            .padding(.top, 50)
        }
    }

    /// A Settings row: label left, a pop-up button's value right.
    private func popUp(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            HStack(spacing: 4) {
                Text(value)
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(.background, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.separator))
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            card(width: 440) {
                VStack(alignment: .leading, spacing: 10, content: content).padding(12)
            }
        }
        .font(.callout)
    }

    /// A Settings switch row: label left, switch right, as in the grouped form.
    private func switchRow<L: View>(_ on: Bool, @ViewBuilder _ label: () -> L) -> some View {
        HStack {
            label()
            Spacer()
            Toggle("", isOn: .constant(on)).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }

    private var alwaysHidden: some View {
        section("Always Hidden") {
            popUp("New menu bar apps", "Shown")
            ForEach(Array(Self.samples.suffix(4).enumerated()), id: \.offset) { i, app in
                switchRow(i >= 2) { Label { Text(app.name) } icon: { appIcon(app, size: 16) } }
            }
        }
    }

    private var general: some View {
        section("General") {
            popUp("Auto-rehide after", "When the pointer leaves the menu bar")
            switchRow(true) { Text("Show items when hovering empty menu bar space") }
            switchRow(false) { Text("Click empty menu bar space to show / hide") }
        }
    }

    private var reopen: some View {
        HStack(spacing: 24) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                Text("SmartHiddenBar").font(.callout)
            }
            Image(systemName: "arrow.right").font(.title).foregroundStyle(.secondary)
            card(width: 240) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SmartHiddenBar Settings").font(.callout.weight(.semibold)).frame(maxWidth: .infinity)
                    Divider()
                    Text("General").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    switchRow(true) { Text("Open at Login") }
                    popUp("Auto-rehide after", "Never")
                }
                .font(.callout)
                .padding(12)
            }
        }
    }
}

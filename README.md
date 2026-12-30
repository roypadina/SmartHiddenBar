<div align="center">

<img src="docs/AppIcon-1024.png" alt="SmartHiddenBar app icon" width="160">

# SmartHiddenBar

### Hide the menu bar clutter. Reach it in one click.

A small native **macOS 27** menu-bar app that hides every menu-bar item to the left of its icon,
shows them again in a tidy icon bar on demand, and lets you use a hidden item's menu **without unhiding anything**.

[![macOS 27+](https://img.shields.io/badge/macOS-27%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-only-555555?logo=apple&logoColor=white)](#requirements)
[![Release](https://img.shields.io/github/v/release/roypadina/SmartHiddenBar?logo=github)](https://github.com/roypadina/SmartHiddenBar/releases/latest)
[![Homebrew](https://img.shields.io/badge/Homebrew-cask-FBB040?logo=homebrew&logoColor=white)](#install)
[![Swift](https://img.shields.io/badge/Swift-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Website](https://img.shields.io/badge/website-apps.roypadina-2F62E6)](https://apps.roypadina.synology.me/apps/smarthiddenbar/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?logo=opensourceinitiative&logoColor=white)](LICENSE)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-support-F16061?logo=ko-fi&logoColor=white)](https://ko-fi.com/roypadina)
[![Stars](https://img.shields.io/github/stars/roypadina/SmartHiddenBar?style=social)](https://github.com/roypadina/SmartHiddenBar/stargazers)

<br>

<img src="docs/demo.gif" alt="SmartHiddenBar in action: one click hides every menu-bar icon left of its icon, Option-click opens an icon bar of the hidden apps, and picking one opens its menu without unhiding anything." width="720">

<br>

<img src="docs/screenshots/icon-bar.png" alt="The SmartHiddenBar icon bar: a row of the hidden apps' icons under the menu bar, below the SmartHiddenBar icon." width="600">

<sub><i>The icon bar: everything currently off the menu bar, one click from its menu.</i></sub>

```bash
brew install --cask roypadina/tap/smarthiddenbar
```

</div>

---

## Features

- **One-click hiding.** Move the SmartHiddenBar icon (⌘-drag) and every item to its left hides. Click it (or press your own shortcut, set in Settings) to hide or show them.
- **Click mode per display.** Show → icon bar → hide (default on the built-in display), plain show / hide (default on external displays), or icon bar only.
- **Always hidden.** Pick apps that stay off the bar even while items are shown; reach them from the icon bar. Choose whether newly installed menu bar apps start shown or hidden.
- **Icon bar.** Everything currently off the bar, as a row of icons under SmartHiddenBar's icon: ⌥-click, the click mode, or a keyboard shortcut (⌃⌥B by default, recordable in Settings). Hover an icon for its name; adjustable icon size.
- **Hover or click empty menu bar space** to show / hide (both optional; paused while a SmartHiddenBar window is in front).
- **Right-click menu.** Show Items / Hide Items, Disable/Enable SmartHiddenBar (disabled = nothing hidden, always-hidden included, as if quit), a **Menu Bar Apps** submenu listing every third-party menu bar app (icon + name), Settings…, About, Support and Quit SmartHiddenBar. Most have their own recordable shortcut.
- **Menu mirroring.** Pick a hidden item and use its menu from under the icon you clicked, without unhiding it.
- **Real menu bar icons (optional).** With Screen Recording, the icon bar shows each item's actual menu-bar icon instead of the app icon.
- **Auto-rehide** after 5 / 10 / 30 / 60 s or as soon as the pointer leaves the menu bar, and **Open at Login**.
- **Welcome window.** First launch (and once after updating to 1.4.0) explains what SmartHiddenBar does, how to hide and reach items and why it needs Accessibility, and asks for it. Reopen it from Settings → About → Welcome Guide…
- **Tells you when it can't hide.** The menu bar icon turns into a warning triangle when Accessibility isn't granted (its right-click menu starts with **Grant Accessibility…**) or hiding failed (a click tries again).
- **Notification Center keeps working:** clicking the clock lifts hiding until Notification Center closes.

## Install

```bash
brew install --cask roypadina/tap/smarthiddenbar
```

## Requirements

macOS 27 or later · Apple Silicon only (macOS 27 does not run on Intel Macs)

It will not work on earlier versions (see [Limitations](#limitations)).

### First launch

**Not notarized.** SmartHiddenBar is signed with my own certificate (no Apple Developer ID), so macOS may block the first launch. Open
**System Settings → Privacy & Security**, scroll down and click **Open Anyway** (right-click → Open
no longer works on macOS 15+), or clear quarantine once:

```bash
xattr -dr com.apple.quarantine "/Applications/SmartHiddenBar.app"
```

### Required setup

- **Run it from `/Applications`.** On macOS 27, MenuBarAgent resolves the allow-listed app through
  LaunchServices, which picks the `/Applications` copy; a copy anywhere else gets hidden along with the rest, so the app says so, offers Show in Finder and quits.
- **Accessibility (required).** It reads other apps' menu bar items through the Accessibility API. **Since 1.3.2 releases share one stable signature, so the grant survives updates; after updating from an older version re-grant it once**: toggle SmartHiddenBar off and on in System Settings → Privacy & Security → Accessibility, or reset and grant again:
  ```bash
  tccutil reset Accessibility com.roypadina.SmartHiddenBar
  ```
  The Welcome window asks for it on first launch; until it is granted the menu bar icon is a warning triangle and its menu starts with **Grant Accessibility…**.
- **Screen Recording (optional).** Only for "Real menu bar icons" in Settings. macOS asks about once a month whether to keep allowing it.

On first run, follow the Welcome window, then ⌘-drag the SmartHiddenBar icon to the right of the items you want hidden. Opening SmartHiddenBar again from Finder or Raycast shows Settings, so you can always get in, even when macOS has dropped its icon from the menu bar. While Settings, About or Welcome is open it also shows in the Dock and Cmd-Tab.

## Usage

| Action | Result |
|---|---|
| Click | The display's click mode (Settings → Click): show → icon bar → hide, show / hide, or icon bar only |
| Show/hide shortcut (off by default) | Hide / show everything left of the icon |
| ⌥-click, or the icon-bar shortcut (⌃⌥B default) | Icon bar with every item currently off the bar |
| Hover / click empty menu bar space (off by default) | Show items (hover: until the pointer leaves the bar) / show or hide |
| Click (or right-click) an icon in the icon bar | That item's menu, under the icon you clicked |
| Hover an icon in the icon bar | Its app name |
| Right-click (or ⌃-click) | Show Items / Hide Items · Disable/Enable SmartHiddenBar · Menu Bar Apps ▸ (every third-party menu bar app; pick one to use its menu) · Settings… · About · Support · Quit SmartHiddenBar |

New to SmartHiddenBar? **SmartHiddenBar Guide** in the right-click menu (also in About and Settings › General) opens a short tour. After an update with new features, a short What's New window shows them once.

Settings (sections: General, Click, Shortcuts, Icon Bar, Permissions, Always Hidden, About): Open at Login, auto-rehide (after a delay or when the pointer leaves the bar), hover / empty-space click, what happens to apps with items on both sides of the icon, click mode per display, always-hidden apps and what happens to new ones, five recordable shortcuts (show/hide items, icon bar, list apps, settings, quit; all off by default except the icon bar: click the shortcut, press a combo with ⌃, ⌥ or ⌘; Esc cancels, Delete or Off clears), app icons vs. real menu bar icons, icon size and names in the icon bar, and permission status.

## How it works

macOS 27's `MenuBarAgent` has a private "assessment mode" allow-list (`MenuBarClientCore`): while a
process holds it, the bar shows only the allowed apps plus system items. SmartHiddenBar allows
itself, the system items, every app whose item sits to the right of its icon, apps it has seen before that never sat left of it (so a reopened app's icon comes back), and running apps that have not shown an item yet (so a new or relaunched app appears, 1.8.2); apps left of the icon are denied. Hiding is
therefore **per app, not per item** (the API takes app ids only; there is no per-item call). Nothing is moved or modified: quitting SmartHiddenBar
(or "Show Items") releases the allow-list and the full bar comes back. Item lists and menus are read, and
menu items pressed, through the Accessibility API (`AXExtrasMenuBar`). Mirroring copies the real menu, closes it, and replays your pick on the real one.

## Limitations

- **macOS 27 only.** It relies on a **private API** that Apple can change or remove in any update; if it is missing, SmartHiddenBar tells you and leaves everything visible.
- Hiding is **per app**: macOS only hides whole apps, so an app with several items (iStat Menus, for example) hides or shows them together. If its items sit on both sides of the SmartHiddenBar icon, Settings → General → **Apps on both sides of the icon** decides: Show (default) keeps all of them, Hide hides all of them. To split such an app, ⌘-drag all its items to one side of the icon.
- **Apple's own items** (Control Center, Wi-Fi, clock, ...) can't be hidden.
- Only items **left of SmartHiddenBar's icon** are hidden (plus your always-hidden apps).
- macOS blocks Notification Center while hiding is active, so a click on the clock shows the hidden items until it closes.
- An app switched off in System Settings → Menu Bar → **Allow in the Menu Bar** never shows on the bar, with or without SmartHiddenBar; turn it on there.
- While hiding, macOS keeps an app on the bar only if it runs from inside `/Applications`; an app running from anywhere else (e.g. `~/Library/Application Support`) is hidden even right of the icon. The log names it: `<app> can't stay on the bar while hiding`.
- Mirrored menus are a snapshot: titles that change while the menu is open may be stale.

## Privacy

**Usage data (on by default).** Once a day SmartHiddenBar sends one anonymous report, so I can see which versions and features are used and what to fix next. The report never holds the names of your menu bar apps (except my own apps, see below), your shortcuts, display names, file paths or anything that identifies you. It holds:

- a random ID made on your Mac (not tied to you, your Mac or your Apple ID), the day, the app version and build, the macOS major version (for example 27), Apple Silicon or Intel, and your language;
- how long ago SmartHiddenBar was first run (or first run with the version that added the Ko-fi card), in ranges (0, 1, 2–7, 8–30, 31–90, 91+ days);
- which of my other apps are installed on this Mac: only their names, checked against a fixed list of my apps (for example MeetAlert or PullPing);
- which settings are on: booleans, choices and count ranges (0, 1–2, 3–5, 6–10, 11+), such as items hidden or shown, auto-rehide time, click mode, whether a shortcut is set (never which keys), the icon bar size, how many apps are always hidden, and whether Accessibility and Screen Recording are granted ([the full list](UsageSettings.swift), `UsageSettings.snapshot`);
- how SmartHiddenBar was installed (Homebrew, downloaded into Applications, or elsewhere; found from Homebrew's folder names and links, no file is read) and its update settings (automatic checks on, off or not asked yet, automatic install on/off, whether you skipped a version);
- counts since the last report: launches, launches after a run that did not quit normally (a crash, force quit or power loss), Settings, the Guide and What's New opened by you, tidy-ups, times items were shown, icon bar and mirrored menus opened, and which button you chose on the feedback and Ko-fi cards.

The complete list of fields is one function: `UsageData.report` in [UsageData.swift](UsageData.swift). The report goes through a small relay I run on Cloudflare, which stores it (one row per install per day, no IP address) and passes it on to [TelemetryDeck](https://telemetrydeck.com) (EU-hosted, built for privacy). Neither stores your IP address. The first report waits at least 24 hours after you install or update to a version that has the switch.

**Turn it off:** In Welcome, in Settings → Usage Data, or `defaults write com.roypadina.SmartHiddenBar usageDataEnabled -bool false`. Off deletes the random ID and any counts not yet sent, and nothing more is sent. Source builds (without the release relay) send nothing and show no switch.

**Bug reports and feature requests** you send from the app (**Report a Bug…**, **Request a Feature…** in the right-click menu) go through the same relay and become public GitHub issues. They hold what you type (title and details, plus a Ko-fi name if you add one), the app and Mac details shown under the checkbox (app version and build, macOS version, Apple Silicon or Intel, Accessibility and Screen Recording granted or not, items hidden, shown or disabled; ticked by default, untick to leave them out), how many seconds the form was open (a bot check) and, only if you tick it, the last 30 lines of the app log with other apps' names and bundle ids and file paths hidden. Source builds open GitHub in your browser instead and send nothing.

The app also writes a small log to `~/Library/Logs/SmartHiddenBar.log` (hide decisions and errors) and preferences to the defaults domain `com.roypadina.SmartHiddenBar`. The only other network access is the update check: SmartHiddenBar asks once (on its second launch) whether to check for updates automatically; with your yes it downloads the release feed from GitHub once a day, sending nothing about you.

## Updating

SmartHiddenBar asks once whether to check for updates automatically; with your yes it checks once a day and asks
before installing a new version. **Check for Updates…** (right-click menu, About window or Settings → About) checks
now, and reads **Install Update X.Y.Z…** once one is found. An in-app update needs no `xattr` step and keeps the
Accessibility grant. Homebrew users can also run `brew upgrade --cask smarthiddenbar`.

## Build from source

```bash
git clone https://github.com/roypadina/SmartHiddenBar.git
cd SmartHiddenBar
./build.sh   # builds and installs /Applications/SmartHiddenBar.app (quit a running copy first)
```

`RELEASE=1 ./build.sh` makes a `build/SmartHiddenBar.zip` (signed with the maintainer identity when present, else ad-hoc) without installing. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Uninstall

```bash
brew uninstall --zap --cask smarthiddenbar
```

Or quit it, drag `/Applications/SmartHiddenBar.app` to the Trash, and remove it from Login Items.

## Credits

The hiding approach and the private-API shim pattern come from [Hidden Bar](https://github.com/dwarvesf/hidden)
by Dwarves Foundation (MIT); see [LICENSE](LICENSE) for its notice.

## Feature requests and contributions

The quickest way is from the app: **Report a Bug…** or **Request a Feature…** in the SmartHiddenBar right-click menu. No GitHub account needed; your report becomes a public GitHub issue, so leave out anything private.

Or on GitHub: have an idea for SmartHiddenBar? [Request a feature](https://github.com/roypadina/SmartHiddenBar/issues/new?template=feature_request.yml) and say what you're trying to do; that matters more than the exact feature. Found a bug? [Report it](https://github.com/roypadina/SmartHiddenBar/issues/new?template=bug_report.yml).

Code is welcome too: small, focused pull requests, and an issue first for anything bigger. See [CONTRIBUTING.md](CONTRIBUTING.md).

Tipped on [Ko-fi](https://ko-fi.com/roypadina)? Add your Ko-fi name to the request and it goes to the front of my queue. It's a thank-you, not a purchase: no promise on what ships or when.

## More Mac apps by Roy

Free, open-source Mac menu-bar apps and terminal tools, all on one site: **[apps.roypadina.synology.me](https://apps.roypadina.synology.me/)**.

- [LanGuard](https://apps.roypadina.synology.me/apps/languard/) — Wi-Fi off when you're wired. Back on when you're not.
- [Window Organizer](https://apps.roypadina.synology.me/apps/window-organizer/) — Clear the desk in one keystroke.
- [VaultBar](https://apps.roypadina.synology.me/apps/vaultbar/) — Your encrypted vaults, one click from the menu bar.
- [MeetAlert](https://apps.roypadina.synology.me/apps/meetalert/) — Meeting alerts you can't miss: a popup that stays, a phone push that escalates.

## Support

If SmartHiddenBar tidies your menu bar, you can support its development — it's optional and always appreciated.

Once in a while, SmartHiddenBar asks too. A small receipt card shows up about 10 seconds after you tidy the bar: you showed the hidden items, used one, and they were hidden again, by you or by auto-rehide. It only appears after more than 40 of those tidy-ups, and at most 3 times a year. "Ask me in 2 weeks" snoozes it, and "Nope, don't ask again" keeps it away until the next major version. If a SmartHiddenBar window, update prompt or the icon bar opens while the card is still open, it closes and counts as a snooze; one left unanswered for 5 minutes, or when you step away (2 minutes without input, sleep or screen lock) or a call starts, fades and counts as a snooze too. It never shows while a SmartHiddenBar window, update prompt, the icon bar or any app's menu is open, never takes keyboard focus, and its count stays on your Mac.

[![Support me on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/roypadina)

A ⭐ on the repo helps just as much.

## License

[MIT](LICENSE) © Roy Padina

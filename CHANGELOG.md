# Changelog

All notable changes to SmartHiddenBar are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.11.0] - 2026-12-31

### Added
- Choose when a pop-up tells you about a new version: when it is out, once a week or never. The menu and Settings always show it, with the changes of every version you missed.
- Move update pop-ups or ask to be reminded later.

## [1.10.1] - 2026-12-30

### Added
- Added a switch for anonymous usage data to the Welcome window.

### Fixed
- A bug report or feature request you have typed but not sent is back when you open the window again after a quit, an update or a crash. It is kept only on this Mac.

## [1.10.0] - 2026-12-27

### Changed
- **Settings, About and Welcome have a new look.** Every setting keeps its name, order and default.

### Fixed
- The Guide and What's New windows use the app's own colours, and the example text in the title field of the bug report and feature request forms is dimmed.

## [1.9.2] - 2026-12-25

### Fixed
- Maintenance release: small internal fixes, nothing changes in how you use the app.

## [1.9.1] - 2026-12-22

### Changed
- Click-empty-bar and hover-reveal do nothing while Settings or another SmartHiddenBar window is in front.
- An open Ko-fi card goes away when a call starts; it counts as "Ask me in 2 weeks".
- The Ko-fi and feedback cards no longer appear while you are typing.
- The daily usage report also says which of my other apps are installed on the same Mac (app names from a fixed list, nothing else), so I can see which apps are used together.
- Usage data (when on) also says how the app was installed (Homebrew or download), Sparkle's update settings, launches and whether the last run quit normally, how often Settings, the Guide and What's New are opened, and the icon bar size. README › Privacy lists every field.

### Fixed
- After a display change or wake, the menu bar no longer flickers between shown and hidden several times: items stay shown until the displays settle, then hide once, about 3 seconds after the last change (a single change used to keep them shown about 1 second). Hiding by click or shortcut still applies at once.
- SmartHiddenBar no longer crashes now and then when displays are plugged in, rearranged or wake from sleep, or when you click or hover the menu bar right next to its icon.
- Hiding now comes back on its own after the lock screen or display sleep; it used to stay off, with a warning icon, until you clicked the SmartHiddenBar icon. The same now holds when the icon is briefly reported off the menu bar after a display change or wake.
- With a second display: the icon bar and the cycle click now judge each display's own menu bar (its notch, its items). A display left of the main one no longer makes every item count as hidden, and an app with an out-of-date position is no longer hidden or shown by mistake.
- Items next to the SmartHiddenBar icon no longer flip between hidden and shown while the bar is being read and our own icon moves by a single point.
- A macOS menu bar item that restarts while items are hidden (for example after a system component relaunches) comes back on the menu bar instead of staying gone until SmartHiddenBar restarts.
- With two displays, hiding no longer lags for a moment after the active menu bar switches to the other display.
- A display or dock that keeps sending connect/disconnect signals less than 8 seconds apart no longer keeps every menu bar item shown or flashing: hiding comes back within about 20 seconds. Slower signals still show the items for a few seconds each.
- With a second display, a snoozed Ko-fi card now flies into the SmartHiddenBar icon on whichever display shows it, and no longer aims at a spot hidden behind a notch.

## [1.9.0] - 2026-12-11

### Added
- **Report a Bug…** and **Request a Feature…** in the right-click menu: write it in the app and it becomes a GitHub issue, no GitHub account needed. You choose whether to include the app and Mac details (versions, Accessibility and Screen Recording state, items hidden or shown) and the recent app log (other apps' names and file paths are hidden).
- Now and then, after a tidy-up, a small card asks whether anything is broken or missing. "Don't Ask Again" stops it for good.
- Anonymous usage data, sent once a day (app and macOS version, which settings are on, counts such as tidy-ups). Turn it off in Settings → Usage Data. Details in the README.

### Changed
- After you send a bug report, the Ko-fi card waits until the next version or 30 days.
- Tipped on Ko-fi? Add your Ko-fi name to a feature request and it goes to the front of the queue.

## [1.8.2] - 2026-12-11

### Fixed
- A menu bar app installed or relaunched while SmartHiddenBar was hiding no longer goes missing: its icon used to appear neither on the menu bar nor in the icon bar or Menu Bar Apps until SmartHiddenBar was disabled or restarted. This also covers always-hidden apps that relaunch.

### Changed
- Settings › Always Hidden › New menu bar apps is now Shown or Hidden. Shown keeps a new app on the menu bar until you next hide items; Hidden hides it like the other apps left of the SmartHiddenBar icon. Neither adds it to the Always Hidden list (Hidden used to).

## [1.8.1] - 2026-12-10

### Changed
- What's New after updates is always on; the Settings switch is gone.

## [1.8.0] - 2026-12-09

### Added
- The SmartHiddenBar Guide: a short paged tour of hiding items, the click modes, the icon bar, Menu Bar Apps, Always Hidden and auto-rehide. It opens once on a fresh install, after the Welcome window; open it any time from the menu bar icon's right-click menu, About or Settings › General. Skip closes it on any page.
- What's New after updates: when an update brings new features, a short What's New window shows them, once. A launch at login opens nothing; the right-click menu marks "What's New in SmartHiddenBar" as New until you open it. Turn it off in Settings › General › Show What's New after updates.

### Changed
- The Ko-fi card stays away while the Guide or What's New is open, and for up to a day after either opened by itself.
- The Ko-fi card's receipt says since when it counts ("1,234 tidy-ups since 14 Nov.").

## [1.7.3] - 2026-12-05

### Fixed
- The menu bar icon no longer has a hover tooltip. On macOS 27 a menu-bar tooltip could get stuck and show up later in the middle of the screen, away from the icon. VoiceOver still reads the icon's state.

## [1.7.2] - 2026-11-15

### Fixed
- No longer takes focus back from another app you clicked into right after opening a window.

## [1.7.1] - 2026-11-15

### Fixed
- Settings (from the menu or its shortcut), About and the Welcome window opened from the menu bar now come to the front and stay there, instead of opening behind the app you were using.
- Check for Updates… brings the update window to the front.

## [1.7.0] - 2026-11-14

### Added
- Ko-fi support card: about 10 seconds after you tidy the bar — you showed the hidden items, used one (opened its menu from SmartHiddenBar or clicked it on the menu bar) and they were hidden again, by you or by auto-rehide — a small receipt card may ask for a tip. It waits until 7 days after you install or update to this version, and until more than 40 such tidy-ups. It asks at most 3 times a year, only when you used the Mac in the last 10 seconds, and never while the items are shown again, a SmartHiddenBar window, update prompt, the icon bar or any app's menu is open, a mouse button is held down, the screen is locked or the microphone is in use. "Ask me in 2 weeks" snoozes it. "Nope, don't ask again" keeps it quiet until the next major version, and for at least 90 days. A card still open when a SmartHiddenBar window, update prompt or the icon bar opens, or the Mac sleeps or locks, closes and counts as a snooze; one left unanswered for 5 minutes, or 2 minutes without input, fades and counts as a snooze too. The card never takes keyboard focus, and the same three choices head the right-click menu while it shows, for keyboard and VoiceOver users. Hold ⌥ in the right-click menu for "Show Support Prompt Now" to preview it. The tidy-up count (since this version) stays on your Mac, in the app's preferences; nothing is sent.

## [1.6.1] - 2026-11-04

### Fixed
- A menu bar app that was quit and opened again while SmartHiddenBar was hiding stayed hidden until SmartHiddenBar itself restarted, even right of the icon or while items were shown. macOS never lists an icon created while its app is off the allow-list, so SmartHiddenBar never saw it to allow it. Menu bar apps it already knows are now allowed ahead of time, running or not, unless they sit left of the icon. An app that sat left of the icon before SmartHiddenBar last started can show for a few seconds after it opens, until the next check hides it.

### Added
- The log names apps whose menu bar items appear or leave, with their position, so a missing icon can be traced.

## [1.6.0] - 2026-11-04

### Added
- Updates from inside the app, with your permission. SmartHiddenBar asks once, on its second launch, whether to check for updates automatically; with your yes it checks once a day (downloading the release feed from GitHub, which sends nothing about you) and asks before installing a new version. Check by hand with **Check for Updates…** in the right-click menu (it reads **Install Update X.Y.Z…** once one is found), the About window or Settings › About. Updates are signed, keep the Accessibility grant, and need no `xattr` step.

## [1.5.0] - 2026-10-30

### Added
- Settings › General › **Apps on both sides of the icon**: Show or Hide. macOS hides whole apps, so an app with items left and right of the SmartHiddenBar icon (iStat Menus, for example) used to stay fully visible; choose Hide to hide all of its items instead. Show stays the default.

### Changed
- README and wiki explain why hiding is per app: macOS offers no per-item way to hide another app's icons.

## [1.4.1] - 2026-10-30

### Fixed
- Apps right of the icon could be hidden after a hide when other items left the bar or changed width (for example a menu bar app macOS won't show while hiding). SmartHiddenBar now decides left and right only once the bar has stood still, and keeps the current list while items keep resizing.

### Added
- The log names any app that macOS won't keep on the bar while hiding (it runs from outside /Applications, or macOS points to another copy), with both paths.

## [1.4.0] - 2026-10-30

### Added
- A Welcome window on first launch (and once after this update) explains why SmartHiddenBar exists, how to hide and reach items, why it needs Accessibility, and asks for it. Open it again from Settings > About > Welcome Guide…
- Opening SmartHiddenBar again from Finder or Raycast now shows Settings, so you can get in even when macOS has dropped its icon from the menu bar.
- While Settings, About or Welcome is open, SmartHiddenBar shows in the Dock and Cmd-Tab with a menu bar: About, Settings… (⌘,), Close (⌘W) and Quit (⌘Q).
- The menu bar icon becomes a warning triangle when Accessibility isn't granted or hiding failed, with a tooltip that says what to do. Clicking it without Accessibility opens the menu with Grant Accessibility… at the top.
- The menu bar icon has a tooltip.
- Settings has a Shortcuts section that says Esc cancels and Delete turns a shortcut off, and a Permissions section that says Granted or Not granted and why Accessibility is needed. Permissions moves to the top while Accessibility is missing.

### Changed
- The first-run alert and the Accessibility prompt at launch are replaced by the Welcome window.
- Settings sections are reordered (General, Click, Shortcuts, Icon Bar, Permissions, Always Hidden, About), and the icon size label no longer shows the value.
- Menu titles: Show Items, Hide Items, Menu Bar Apps, Quit SmartHiddenBar; the Settings section Hidden items is now Icon Bar.
- The "run from Applications" alert says why and offers Show in Finder.
- Launch at login is now Open at Login, with a button when macOS needs your approval.
- VoiceOver no longer reads the decorative app icons.

## [1.3.4] - 2026-10-29

### Fixed
- With several displays, apps no longer flip between hidden and shown as you move between screens. The menu bar each app reports can lag behind the active display, so SmartHiddenBar now compares positions as distance from each display's right edge.

## [1.3.3] - 2026-10-29

### Fixed
- Hiding right after you ⌘-drag the icon, or soon after showing, no longer hides the apps to the right of the icon too ([#7](https://github.com/roypadina/SmartHiddenBar/issues/7)). SmartHiddenBar now re-reads the menu bar instead of trusting a position from before the move.

### Changed
- The log now names each app that moves into or out of the hidden set, with its position relative to the icon.

## [1.3.2] - 2026-10-25

### Changed
- Releases are now signed with a stable identity, so permissions survive future updates. After this one update you may need to re-allow Accessibility once.

## [1.3.1] - 2026-10-23

### Added
- About: request a feature / contribute. Two buttons open the feature-request form and CONTRIBUTING.md; Ko-fi supporters' requests go to the front of the queue.

## [1.3.0] - 2026-10-11

### Added
- **Disable SmartHiddenBar** in the right-click menu: nothing is hidden at all (always-hidden apps included), as if the app had quit, until you pick **Enable SmartHiddenBar**. While disabled the icon is dimmed, any click opens the menu, and the state survives a relaunch.

## [1.2.1] - 2026-10-07

### Fixed
- A menu bar app launched while SmartHiddenBar runs shows up without the whole bar flashing (the 1.1.3 "release once" step is gone; the next allow-list places the new item within about a second).

### Changed
- An app that stays off the bar although SmartHiddenBar allows it is logged once as "kept off the bar by macOS": System Settings → Menu Bar → "Allow in the Menu Bar" is off for it.

## [1.2.0] - 2026-10-06

### Added
- Adjustable icon size in the icon bar: Settings → Hidden items → "Icon size in icon bar" (16-48 pt, default 24; was a fixed 18).
- Hover an icon to see its app name.

### Changed
- Right-click on an icon opens its menu, same as a left click (over Accessibility, third-party menu bar items only offer a press).

## [1.1.3] - 2026-10-05

### Fixed
- Launch no longer stops at "Move SmartHiddenBar to /Applications" when another copy of the app (a build folder, Downloads) wins the LaunchServices lookup: the duplicate is unregistered and the /Applications copy starts.
- A menu bar app launched while hiding is active now appears.
- Settings → Always hidden list refreshes when menu bar apps launch or quit; uninstalled apps drop off it.

## [1.1.2] - 2026-10-03

### Changed
- Custom About window (no clipping); compact Settings About.

## [1.1.1] - 2026-10-03

### Added
- About section with Ko-fi/GitHub links; About and Support items in the right-click menu.

## [1.1.0] - 2026-10-02

### Added
- **Click mode per display**: show → icon bar → hide (default on the built-in display), show / hide (default on external displays), or icon bar only. Clicks act at once; double click is gone.
- **Always hidden**: apps that stay off the bar even while items are shown, reachable from the icon bar. Optionally, new menu bar apps go straight onto the list.
- Auto-rehide when the pointer leaves the menu bar.
- Hover or click empty menu bar space to show / hide (both optional, Settings → General).
- Notification Center works while hiding: clicking the clock lifts hiding until Notification Center closes.

### Changed
- Faster hiding: applies at once from the last scan; the menu bar scan runs in parallel.

### Fixed
- Quit in the right-click menu was disabled.
- Clicking the icon while the icon bar was open reopened the bar instead of hiding.

### Notes
- After updating, re-grant Accessibility (the app is ad-hoc signed).

## [1.0.0] - 2026-10-02

First public release.

### Added
- One click hides every menu bar item left of SmartHiddenBar's icon (⌘-drag to choose).
- Icon bar with everything off the bar: ⌥-click, double-click, or ⌃⌥B (recordable).
- Right-click menu: Show/Hide items, Apps (every third-party menu bar app; use its menu without unhiding it), Settings…, Quit.
- Optional real menu bar icons (Screen Recording), auto-rehide, launch at login, five recordable shortcuts.

### Notes
- Requires macOS 27. Ad-hoc signed, not notarized. Must run from `/Applications`. Grant Accessibility on first launch.

[Unreleased]: https://github.com/roypadina/SmartHiddenBar/compare/v1.3.0...HEAD
[1.3.0]: https://github.com/roypadina/SmartHiddenBar/compare/v1.2.1...v1.3.0
[1.2.1]: https://github.com/roypadina/SmartHiddenBar/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/roypadina/SmartHiddenBar/compare/v1.1.3...v1.2.0
[1.1.3]: https://github.com/roypadina/SmartHiddenBar/compare/v1.1.2...v1.1.3
[1.1.2]: https://github.com/roypadina/SmartHiddenBar/compare/v1.1.1...v1.1.2
[1.1.1]: https://github.com/roypadina/SmartHiddenBar/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/roypadina/SmartHiddenBar/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/roypadina/SmartHiddenBar/releases/tag/v1.0.0

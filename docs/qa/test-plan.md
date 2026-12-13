> Runner: Scripts/qa.sh fast|full. Plan IDs ↔ tests are checked strictly (a test ID not in the plan, or a
> plan ID with no test and not DEFERRED, fails the run).
> Release gate: qa.sh full green, every P0 GUARD passes, every open P0 XFAIL named in the release notes.

# SmartHiddenBar: hide logic, display handling and regression guards — QA test plan
- Baseline: main, version 1.9.0. Evidence: forensics classes C1–C4 (confirmed) and S1–S5 (suspected) of this QA run
  (run dir not committed), code read of `AX.swift`, `Hiding.swift`, `main.swift`, `Shortcuts.swift`, `Settings.swift`,
  `SupportPrompt.swift`, `FeedbackWiring.swift`, `UsageData.swift`, `UsageSettings.swift`, `tests/main.swift`.
- P0 = C1 and C2 (confirmed, user-visible: hiding stays off; crash) plus the core-promise GUARDs. C3 and C4 are confirmed
  too but cost only latency / a flash, so their XFAIL-C scenarios are P2.
- Every automated scenario is `unit`: the app cannot run under test (it needs `/Applications`, Accessibility and the
  private menu bar API). One `live` scenario (T-04) is a manual check and is never part of `qa.sh`.

## 0. How to read

| Label | Meaning |
|---|---|
| `GUARD` | Correct today, must stay. |
| `XFAIL-C` | Fails today; bug confirmed by field data + code. Asserts sit in `knownBug`. |
| `XFAIL-S` | Expected to fail; suspected from code. The first run confirms (a pass turns it into `GUARD`). |
| `DECISION` | Asserts the recommended default of an open product decision (PD-n, section 4). |
| `DEFERRED` | Planned, no test yet. The body says "Status when built: …". |

Timing words used below:

| Word | Value | Where |
|---|---|---|
| poll | every 5 s, `refreshHide` | `main.swift:110` |
| settle | bar must be still for 0.5 s before and during the AX walk | `AX.swift:130` |
| sample | our own frame is read every 20 ms during settle + walk | `AX.swift:133-137` |
| re-read | up to 3 reads, 0.3 s apart, then the list is kept | `Hiding.swift:102-110` |
| re-apply settle | 1 s between a screen change / wake and the next read | `Hiding.swift:48` |
| still | our item's midX differs by ≤ 1 pt between two reads | `AX.swift:147-151` |
| burst cap | the hold-off of one burst or chain of bursts (events less than 8 s apart) ends at most 15 s after its first event (PD-5, D-20) | `ReapplyBurst` in `HideRules.swift` |

Coordinates: AX x/y have their origin at the top-left of the primary display (y grows downward). Screen frames are
AppKit frames (origin bottom-left of the primary display). A display's menu bar sits at AX
`y = primary.maxY − display.maxY`.

## 1. Model

### Actors
- **User**: clicks our status item (toggle / cycle), ⌘-drags it, changes Settings.
- **MenuBarAgent** (macOS): lays out every display's bar, right-aligned with the same items; shows only allowed bundles
  while an allow-list (assertion) is held; parks hidden items off the bar (AX y ≈ screen bottom).
- **Other apps**: own the status items; their AX frames trail a re-layout.
- **System events**: display change, wake, lock / unlock, app launch / quit.
- **Poll**: the 5 s timer.

### State (who writes / reads / clears)

| State | Where | Written by | Read by | Cleared by |
|---|---|---|---|---|
| `hidden`, `disabled`, `alwaysHidden`, `knownApps`, `splitApps`, `newApps`, `clickModes`, shortcut keys | `UserDefaults.standard` | click, Settings, `noteNewApps`, `migrate` | `applyHide`, `hideNow`, `clicked` | user |
| `broken` (latch: "do not retry") | `Lister`, in memory | own item missing or parked (`Hiding.swift:138-143`); activation failed (`Hiding.swift:191-194`) | `applyHide` guard (`Hiding.swift:136`), `updateIcon` | `reapply` (`Hiding.swift:43`), `toggleHidden` (`main.swift:175`), `toggleDisabled` (`main.swift:307`) |
| `assertion`, `allowed`, `generation` | `Lister` | `applyHide` completion | `applyHide`, `offBar`, `clockClicked` | `stopHiding` |
| `denied` (bundles seen left of us) | `Lister` | `nextDenied` in `applyHide` | `visibleBundles`, `offBar`, `hideNow` | never (shrinks when seen right of us) |
| `seenPids` | `Lister` | `readAndHide` (`Hiding.swift:122-123`) | `unseenNow` | process exit only |
| `shownNew` | `Lister` | `noteNewApps` | `nextDenied` | next hide (`main.swift:186`) |
| `last`, `lastMe` (inventory + our frame of the same read) | `Lister` | `readAndHide` | `hideNow`, menus, icon bar | next read |
| Screen layout | `NSScreen.screens` | macOS | `onBar`, `fromRight`, `extras` (`AX.swift:53,70,78`) | — |
| Log | `~/Library/Logs/SmartHiddenBar.log` (hard-coded, `main.swift:8`) | `log()` | people | — |
| Chain start (round 2, PD-5) | `ReapplyBurst`, in memory | `event` at a chain's first event (8 s or more after the previous one) | `settling`, `event` (cap) | next chain's first event, `userAction` |
| Bundles that showed an item (round 2, N-04) | `Lister`, in memory | `readAndHide` (ids of on-bar items) | `unseenNow` | never (process lifetime) |
| `tidy` (Ko-fi tidy-up steps) | `Lister`, in memory | `tidyToggled`, `tidyUsed`, `tidyRehiding` | `tidyHidden` | `tidyHidden` |

**Not redirectable into a sandbox:** `UserDefaults.standard`, `NSScreen.screens`, the log path, the AX tree,
LaunchServices and the private allow-list API. No test may reach any of them. The plan therefore tests **decisions as
pure functions that take these as values** (harness, section 3): screens as a value list (H2), settings as plain
parameters. `log()` lives in `main.swift`, outside the test module, so no test can write the real log.
`UsageData.report` / `installID` write `UserDefaults.standard` and query LaunchServices: scenario tests never call them.

### States and transitions (hide gate)

```
              own item on bar, wanted, not latched
   RELEASED ─────────────────────────────────────────▶ APPLIED (assertion held)
      ▲   ▲                                               │
      │   └──── own item missing / parked: release ───────┤   (today: also sets the latch)
      │                                                   │
      │         activation failed: release + latch ───────┘
   LATCHED (released, `broken`, warning icon) ── click / Disable+Enable / screen change / wake ──▶ RELEASED
```

`wanted` = `hidden` or the always-hidden list is not empty. Notification Center open (`ncOpen`) and `disabled` make every
step a no-op.

### Invariants
- I1. Our own bundle id and the system owners are on every allow-list.
- I2. While hiding: a bundle seen right of our icon is allowed; one seen left of it is not; always-hidden bundles are
  never allowed, except while none of their processes has shown an item yet (it must be placed once to be seen).
- I3. Left / right is decided by distance from the right edge of the display whose bar the item reports, never by raw x.
- I4. If our own item is not on the bar, no allow-list is held (the user must never lose the only thing to click).
- I5. A transient condition (lock screen, display sleep, own item parked while no list is held) must not need a user action to recover from. *(Was broken: C1, F-1, F-8.)*
- I6. Our own status item is read only on the main thread. *(Broken today: C2.)*
- I7. A read is used only if our item was still during settle + walk.
- I8. No test and no usage report carries another app's name, bundle id or path (test ids are `com.example.*`).
- I9. (round 2) No Accessibility query that can land on our own status item, and no `NSScreen` read, runs off the main
  thread: a hit test is never sent to a point over our own icon, an element whose pid is ours is never queried off main,
  and the screen list is captured on main before a read leaves it. *(Since F-10: T-08 to T-12.)*

## 2. Scenario catalogue

### 2.0 Already covered (do not duplicate)

`tests/main.swift` (assert-based self-check, run by `qa.sh` after the scenario tests):

| Lines | Guards |
|---|---|
| 16-38 | `settledRead` called on the main thread: move during the walk, move-and-back, move just before the walk → re-read; still → walk + frame of the same read; own item not found throughout → passed on (nil frame, the caller releases); vanished mid-walk → re-read (1.4.1) |
| 40-50 | `menuBarCanShow`: `/Applications` only, LaunchServices must resolve the same copy (1.4.1) |
| 52-57 | `rightOfUs`: split apps shown whole or hidden whole (1.5.0) |
| 59-66 | `visibleBundles`: known apps allowed ahead, denied ones not; shown = all known (1.6.1) |
| 68-88 | `unseenBundles`, `nextDenied` with `shownNew` (1.8.2) |
| 90-115 | Ko-fi card ask rules, tolerant decode |
| 117-131 | Guide page stamps and ids (source read of `GuideContent.swift`) |
| 133-160 | Feedback card ask rules, bug-report hold |
| 162-169 | GitHub fallback URL |
| 171-195 | Usage report keys, settings snapshot keys and values, buckets, no names in the report |
| 197-212 | Bug-report log redaction |

Fixed bugs with no automated check and none planned (live behaviour only, manual): 1.2.1 new app without a whole-bar
flash, 1.7.1 windows opening behind the front app, 1.1.0 click on the icon while the icon bar is open (`barUp` 0.5 s,
clock-based), 1.8.2 `shownNew` reset on hide (`main.swift:186`, inline in `applyHidden`).

Screen fixtures used below (AppKit frames, primary first; `notch` = AX x where the area right of the notch starts):

| Name | Screens |
|---|---|
| `single` | built-in `(0, 0, 1512, 982)`, notch 860 |
| `sideBySide` | built-in primary `(0, 0, 1512, 982)`, notch 860; external right `(1512, 0, 2560, 1440)`, bar at AX y = −458 |
| `leftExt` | primary `(0, 0, 2560, 1440)`, no notch; external left `(−2560, 0, 2560, 1440)`, bar at AX y = 0 |
| `leftLow` | primary `(0, 0, 2560, 1440)`; external left and lower `(−2560, −200, 2560, 1440)`, bar at AX y = 200 |
| `notchSecondary` | external primary `(0, 0, 2560, 1440)`, no notch; built-in right `(2560, 0, 1512, 982)`, notch 3420, bar at AX y = 458 |
| `stacked` | built-in primary `(0, 0, 1512, 982)`, notch 860; external above `(−524, 982, 2560, 1440)`, bar at AX y = −1440 |

Items are 30 pt wide and 24 pt high unless said; our own item is 22 pt wide.

### G — Bar geometry (which display, which side)

#### G-01 | P0 | unit | GUARD | Left / right of our icon is decided by distance from the item's own display's right edge
- **Given** `sideBySide`; our item reports the external bar at AX `(3708, −458)` (364 pt from its right edge).
- **When** `fromRight` is asked for an item that still reports the built-in bar at `(1212, 0)` and one at `(1012, 0)`.
- **Then** the first is 300 pt from its edge (< 364: right of us) and the second 500 pt (> 364: left of us), although both
  raw x values are smaller than ours. Our own value is 364.
- **Evidence** fixed in 1.3.4, no check until now (`AX.swift:74-81`). Invariant I3.

#### G-02 | P1 | unit | GUARD | An item is on the bar when its AX y is within −1…<10 pt of some display's top edge
- **Given** `sideBySide` and `stacked`.
- **When** `onBar` is asked for y = 0, 2, 9, 10, −2 on the primary; −458 and −449 (`sideBySide` external); −1440
  (`stacked` external); 982 (parked at the primary's bottom).
- **Then** true for 0, 2, 9, −458, −449, −1440; false for 10, −2 and 982.
- **Evidence** `AX.swift:68-72`; the parked position is the macOS 27 behaviour noted at `AX.swift:51`.

#### G-03 | P0 | unit | GUARD | Every item lands in exactly one of right / left / parked, per display
- Status when built: GUARD.
- **Given** `sideBySide`; our item at `(3697, −458)` width 22 (midX 3708, 364 from the edge); items:
  `com.example.a` at `(1197, 0)` (centre 300 from its edge), `com.example.b` at `(997, 0)` (500),
  `com.example.c` at `(3857, −458)` (200), `com.example.d` at `(3357, −458)` (700), `com.example.p` parked at `(0, 982)`,
  `com.example.split` at `(3907, −458)` and `(3257, −458)`.
- **When** the sides are computed (`barSides`, H3).
- **Then** right = {a, c, split}, left = {b, d, split}, parked = {p}.
- **Evidence** `Hiding.swift:144-150`. Invariants I2, I3.

#### G-04 | P2 | unit | GUARD | An on-bar item whose position matches no display is not classed "left of us"
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `leftLow`; our item on the primary bar at midX 2160 (400 from the edge); `com.example.stale` reports
  `(−715, 0)`: its y matches the primary's bar, its x lies on the left display, whose bar is at y = 200.
- **When** the sides are computed.
- **Then** `com.example.stale` is not in `left` (fail open: an item we cannot place is never hidden).
- **Was** `fromRight` gave a garbage distance for a frame on no display, so it was classed left and denied; now `barSides` parks it.
- **Evidence** suspected from code; the field log has lines with our item or a denied item at negative x.

#### G-05 | P1 | unit | GUARD | An on-bar item whose x is right of every display is not classed "right of us"
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `sideBySide`; our item on the primary bar at midX 2160; `com.example.ghost` reports an on-bar y and an x
  right of every display (a stale frame from an old arrangement); `com.example.ghost` is in `denied`.
- **When** the sides are computed.
- **Then** `com.example.ghost` is in neither `right` nor `left` (fail safe: an item we cannot place changes nothing).
- **Was** a garbage negative distance classed it right, un-denying a hidden app; now it is parked (never newly denied, never un-denied).
- **Evidence** fable check A (missed bug 2), from code; no field data.

#### G-06 | P1 | unit | GUARD | When our own frame matches no display, no item is classed left or right
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `sideBySide`; our own frame on an on-bar y but an x on no display; two items on the primary bar.
- **When** the sides are computed.
- **Then** `right` and `left` are both empty (the split is unknown; parked items stay parked).
- **Was** our own garbage distance put every item on one side; now every item is parked when our own spot is unknown.
- **Evidence** fable check A (missed bug 2), from code.

#### G-07 | P1 | unit | GUARD | An item on no display while our item is placed is parked, and a placed item still gets its side
- Status when built: GUARD (added with F-5).
- **Given** `sideBySide`; our item on the primary bar at midX 1000; `com.example.stale` at x 4989 (right of every display); `com.example.normal` at midX 800 (700 from the edge).
- **When** the sides are computed.
- **Then** stale ∈ parked, normal ∈ left, right is empty.
- **Catches:** the `barDisplay(item) != nil` test removed from `barSides` (stale would be classed right); a guard that parks every item. Fails on the unfixed code (stale was classed right).

### L — Allow-list (what stays on the bar)

#### L-01 | P0 | unit | GUARD | Our own id and the system owners are on every allow-list
- Status when built: GUARD.
- **Given** own id `com.example.shb`; `visible` = {}; `always` = {`com.example.shb`, `com.apple.controlcenter`}; `unseen` = {}.
- **When** the list is built (`allowList`, H4).
- **Then** it holds `com.example.shb`, `com.apple.MenuBarAgent`, `com.apple.controlcenter`, `com.apple.systemuiserver`,
  and is sorted.
- **Evidence** `Hiding.swift:170-175`. Invariant I1.

#### L-02 | P0 | unit | GUARD | Hiding keeps what is right of our icon and drops what is left of it and the always-hidden apps
- Status when built: GUARD.
- **Given** `single`; our item at x 1100 (midX 1111); items `right1` 1200, `right2` 1300, `left1` 1000, `left2` 900,
  `split` at 950 and 1250, `parked` at `(0, 982)`, `always` 1350 (all `com.example.*`); known apps = {`gone`, `left1`};
  always-hidden = {`always`}; no denied bundles yet; nothing unseen; split apps = Show.
- **When** `barSides` → `rightOfUs` → `nextDenied` → `visibleBundles` → `allowList` run for hidden = true, then for
  hidden = false.
- **Then** hidden: the app bundles on the list are exactly {right1, right2, split, parked, gone}. Shown: exactly
  {right1, right2, left1, left2, split, parked, gone}. `always` is on neither.
- **Evidence** the app's core promise (README; `Hiding.swift:131-133`). Invariant I2. The single functions are covered
  in 2.0; this pins their composition.

#### L-03 | P1 | unit | GUARD | A running app that has not shown an item yet is allowed even when it is always-hidden
- Status when built: GUARD.
- **Given** `visible` = {}, `always` = {`com.example.always`}, `unseen` = {`com.example.always`, `com.example.new`}.
- **When** the list is built.
- **Then** both ids are on it.
- **Evidence** 1.8.2 rule: an item created while its bundle is off the list is never placed and never listed
  (`AX.swift:100-104`, `Hiding.swift:175`).

### K — Hide gate and the "do not retry" latch (C1)

All K scenarios drive `hideStep` (H5): one call per read, the returned latch fed into the next call. `own` is "on the
bar", "parked" (listed, off the bar) or "not found".

#### K-01 | P0 | unit | GUARD | Hiding comes back by itself on the first read that finds our item on the bar again
- Status when built: XFAIL-C (fixed in F-1).
- **Given** wanted, not disabled, not latched, Notification Center closed.
- **When** read 1 does not find our item (lock screen, display sleep), read 2 (next poll, 5 s later) finds it on the
  bar. Second sequence: a wake clears the latch, read 1 does not find our item (wake lands on the lock screen), reads
  2 and 3 the same, read 4 finds it.
- **Then** the last read of each sequence answers `apply`. No click, screen change or wake is needed in between.
- **Was** read 1 answered `release` and set the latch, every later read `skip`. F-1: a separate `missing` bit (release once, retry on every read) keeps the latch for failed activation / parked only.
- **Evidence** C1: 85 "own item not found" episodes in 35 days of field log; in 56 of them other apps' items were
  readable again before hiding came back. Invariant I5.

#### K-02 | P0 | unit | GUARD | While our own item is not on the bar, no allow-list is held
- Status when built: GUARD.
- **Given** wanted, not latched.
- **When** a read does not find our item; then a second read does not find it either.
- **Then** the first answers `release`; the second never answers `apply`.
- **Evidence** `HideRules.swift:33-45` (a missing own item releases once rather than leave nothing to click); the nil own frame reaches this
  step by design (`tests/main.swift:36`). Invariant I4.

#### K-03 | P1 | unit | GUARD | A failed activation is not retried by the poll
- Status when built: GUARD.
- **Given** the latch was set by a failed activation (`Hiding.swift:191-194`); our item is on the bar.
- **When** three polls run.
- **Then** each answers `skip` and the latch stays set.
- **Evidence** `main.swift:43`: retrying a failing private API every 5 s would flash the bar. A fix for K-01 must keep this.

#### K-04 | P1 | unit | DECISION | Our own item parked off the bar while a list is held releases hiding and waits for the user
- Status when built: DECISION (PD-1; the default equals today's behaviour, so no `knownBug`; narrowed to "list held" in F-8).
- **Given** wanted, not latched, an allow-list held.
- **When** read 1 lists our item parked; read 2 finds it on the bar (the release put it back).
- **Then** read 1 answers `release`, read 2 answers `skip` (latched).
- **Evidence** `HideRules.swift:33-45`. A parked own item means our own allow-list (or macOS) hides us: retrying would
  loop release → apply → parked every poll. The 5 field "parked" episodes had no list held and are K-10 (retry), not this case.

#### K-05 | P1 | unit | GUARD | A click while latched retries hiding and does not flip shown / hidden
- Status when built: GUARD.
- **Given** hidden = true, latched.
- **When** the user clicks (`clickToggle`, H5).
- **Then** hidden is still true and the latch is clear. Not latched: the same click flips hidden to false.
- **Evidence** `main.swift:173-178`.

#### K-06 | P1 | unit | GUARD | While our own item stays missing, hiding is released once, not on every poll
- Status when built: GUARD (added round 1, fable check A).
- **Given** wanted, not latched, our item on the bar and a list held.
- **When** 10 reads in a row do not find our item.
- **Then** exactly 1 of them answers `release` (log line + icon redraw happen once per transition).
- **Evidence** fable check A: a K-01 fix without this logs and redraws every 5 s while the screen is locked
  (~17 000 lines a day). The `missing` bit (F-1) makes it 1; the latch made it 1 before.

#### K-07 | P1 | unit | GUARD | Our item missing while latched by a failed activation stays latched and quiet
- Status when built: GUARD (F-1).
- **Given** latched by a failed activation, wanted.
- **When** a read does not find our item.
- **Then** `skip`, latch still set (K-03's latch is not cleared by a not-found).
- **Catches:** the `.notFound` case placed before the latch guard (it would answer `release`). Passes on the unfixed code, so it only guards the new gate.

#### K-08 | P1 | unit | GUARD | Parked (list held) after a not-found read still latches
- Status when built: GUARD (F-1).
- **Given** read 1 did not find our item (`release`, missing set).
- **When** read 2 lists it parked with a list held.
- **Then** `release`, latch set, missing cleared (PD-1 A holds).
- Note: `missing` and `held` cannot both be true in the app (a release clears the assertion); this guards case order in the pure gate only.
- **Catches:** `.parked` returning `skip` while `missing` (the user would get no release and no latch); also fails on a gate that never clears `missing` on parked.

#### K-09 | P2 | unit | GUARD | A missing own item while hiding is not wanted changes nothing
- Status when built: GUARD (F-1).
- **Given** missing set, hiding not wanted, our item on the bar.
- **When** a read runs; then hiding is wanted and a read runs again.
- **Then** first `skip`, missing still set; second `apply`, missing cleared.
- **Catches:** `missing` cleared on the `.skip` guard path (state lost while hiding is off). Passes on the unfixed code, so it only guards the new gate.

#### K-10 | P1 | unit | GUARD | Parked with no list held is a transient: hiding comes back on the next read that finds us on the bar
- Status when built: XFAIL-C (added round 1, fable check B; fixed in F-8).
- **Given** wanted, not latched, no allow-list held (a release just happened, e.g. after a screen change or wake).
- **When** read 1 lists our item parked; read 2 finds it on the bar.
- **Then** read 1 answers `release` with no latch; read 2 answers `apply`.
- **Was** read 1 latched, read 2 answered `skip`: hiding stayed off until a click or the next screen change. F-8: `.parked` latches only while a list is held (`held` input); otherwise it is released once via `missing` and retried.
- **Evidence** field log: all 5 "own item parked, released" episodes come within 1 s of a release, while no assertion was held; two stayed released 16 min and 2 h 25 min.

#### K-11 | P1 | unit | GUARD | Parked with no list held, read after read, releases once and stays quiet
- Status when built: GUARD (F-8 review).
- **Given** wanted, not latched, no list held.
- **When** 10 reads in a row list our item parked; then one read finds it on the bar.
- **Then** exactly 1 `release`, latch stays clear; the on-bar read answers `apply`.
- **Catches:** mutation `.parked` (not held) returning `(.release, latched, true)`: it releases and redraws every poll while macOS keeps us parked (K-06 problem); K-10 passes that mutant, this fails it.

#### K-12 | P2 | unit | GUARD | Past the burst cap, our own item parked right after a screen event does not latch hiding off
- Status when built: XFAIL-S (added round 2 B7, independent check pass B, missed item 1); GUARD since F-15.
- **Given** a display burst longer than the 15 s cap (PD-5 B), so a list stays held through later screen events.
- **When** a screen event arrives past the cap and the next read finds our own item parked (a transient re-layout).
- **Then** hiding releases once and retries on later reads (like K-10), not the "parked while a list is held" latch (K-04).
- **Was** past the cap the list is held, so `.parked where held` latched until a click or the next separate screen change. F-15: the app passes `held: assertion != nil && !burst.recent(at:)` (no screen event in the last 8 s); the test feeds the gate the same way (`!b.recent(at: 17)`).
- **Evidence** F-11 x F-8 interaction (check-r2-b): 5 field parks right after screen events, 2 stayed released 16 min and
  2 h 25 min before F-8; no field burst over 15 s yet, so P2. The lead decides the input (screen-event time or a release
  at the first past-cap event that finds our item parked) in the fix plan.

#### K-13 | P2 | unit | GUARD | Parked while a list is held, 8 s or more after the last screen event, still latches
- Status when built: GUARD (F-15; plan name K-NEW1).
- **Given** `ReapplyBurst` events every 2 s from 0 to 14, then 16 (past the cap, list held); a fresh `ReapplyBurst`.
- **When** the gate gets own = parked with `held: !b.recent(at: t)` at t = 23.9 and 24.0; and with the fresh burst at t = 0.
- **Then** 23.9: release, not latched, missing; 24.0: release, latched (K-04); fresh: latched.
- **Catches:** a `<= 8` boundary, a window that never closes (the K-06 loop on a steady park), `last` starting at 0.

#### K-14 | P3 | unit | GUARD | After a user action a parked own item with a list held latches as in steady state
- Status when built: GUARD (F-15; plan name K-NEW2). Pins a choice (D-13/D-18 rely on `userAction` setting `last = -inf`), not a bug.
- **Given** events at 0 and 1.0, then `userAction()`.
- **When** the gate gets own = parked with `held: !b.recent(at: 1.5)`.
- **Then** latched.
- **Catches:** a `recent` keyed on a time `userAction` does not reset.

### T — Settled read and threading (C2, S1)

Every T test calls `settledRead` the way the app does: from a background queue, while the test's main thread waits on
an `XCTestExpectation` (which keeps the main run loop and main queue served). A test that calls it on the main thread
would deadlock against a correct C2 fix. No test calls the real `ownFrame()`; `own` is always a fake.

#### T-01 | P0 | unit | GUARD | Our own status item's frame is read only on the main thread
- Status when built: XFAIL-C; GUARD since F-2.
- **Given** an `own` closure that records `Thread.isMainThread` on every call and returns a fixed frame; a walk of 60 ms;
  settle 0.1 s.
- **When** `settledRead(walk, own, settle: 0.1)` runs on a background queue.
- **Then** `own` was called at least 3 times (else `HARNESS:`), and every call was on the main thread.
- **Was:** the first and last call ran on the calling background queue and the samples on the sampler queue; F-2 makes `settledRead` hop every `own` call to main (`DispatchQueue.main.sync`).
- **Evidence** C2: 1 crash report (EXC_BREAKPOINT inside AppKit accessibility on a background queue, during a burst of
  screen changes; the app stayed down about 6 h). The code is unchanged since. Invariant I6.
- **Contract this test fixes:** the hop to the main thread belongs to `settledRead` (it owns the sampler), not to
  `ownFrame`. A fix placed only inside `ownFrame` leaves this test red.

#### T-02 | P1 | unit | GUARD | Called off the main thread, a still bar gives the walk and our frame; a move during the walk gives a re-read
- Status when built: GUARD.
- **Given** a fake bar at x 2929; settle 0.1 s.
- **When** (a) the walk sleeps 50 ms and the bar does not move; (b) the walk moves the bar to 3289.
- **Then** (a) returns the walk's value and the frame at 2929; (b) returns nil.
- **Evidence** same rule as `tests/main.swift:16-38`, which calls it on the main thread only. This is the calling
  pattern the app uses (`Hiding.swift:105-106`) and the one a C2 fix changes. Invariant I7.

#### T-03 | P1 | unit | GUARD | A whole-point move of our item during the read means "re-read"
- Status when built: DECISION (PD-2); GUARD since F-9 (PD-2 A).
- **Given** a fake bar at x 3000; settle 0.1 s.
- **When** (a) the walk moves the bar by 1 pt and it stays there; (b) the walk moves it by 0.5 pt.
- **Then** (a) returns nil; (b) returns the walk (sub-point rounding is not a move).
- **Was:** (a) returned the walk: `sameSpot` accepted `≤ 1`; F-9 makes it `< 1`.
- **Evidence** S1: 21 denied-then-allowed pairs within 120 s in the field log, 9 of them with our item 1–2 pt away from
  its previous x and no app appearing or leaving.

#### T-05 | P1 | unit | GUARD | Bar reads never overlap; a read asked for while one runs is folded into one follow-up
- Status when built: XFAIL-S (added round 1, fable check A); GUARD since F-7. Needs harness H11.
- **Given** a `ReadGate` (H11); read 1 started and not finished.
- **When** three more reads are asked for, then read 1 finishes.
- **Then** none of the three starts while read 1 runs; exactly one follow-up read starts after read 1 finishes.
- **Was:** every caller (5 s poll, each re-apply, each activation's re-read, app launches) started its own `settledRead`; F-7 makes `ReadGate` real and takes it in `refreshHide`, released on every exit of `readAndHide`.
- **Evidence** fable check A (missed bug 1): the crash report shows 4 threads inside `settledRead` at once.

#### T-06 | P1 | unit | GUARD | A finished read with nothing asked meanwhile starts no follow-up, and the next read starts at once
- Status when built: GUARD (F-7).
- **Given** a `ReadGate`; read 1 started.
- **When** read 1 finishes with nothing asked; then a read is asked for.
- **Then** `finished()` is false; the new `ask()` is true.
- **Catches:** a `finished` that does not clear `running` (the gate stays shut, hiding freezes). Passes on the old stub, so it only guards the new gate.

#### T-07 | P1 | unit | GUARD | Reads asked for during a follow-up fold into one more follow-up
- Status when built: GUARD (F-7).
- **Given** a `ReadGate`; read 1 started, one ask refused meanwhile.
- **When** read 1 finishes, the follow-up starts, two more asks are refused, the follow-up finishes, then one more read is asked and finishes.
- **Then** `finished()` is true, then true, then false; asks after each finish are true.
- **Catches:** a `pending` that is not reset in `finished` (an endless follow-up chain); fails on the old stub (`finished` always false).

#### T-04 | P0 | live | DEFERRED | Display changes never crash the app (manual soak)
- Status when built: stays DEFERRED (manual, never in `qa.sh`).
- **Given** a build with the T-01 fix, run from `/Applications`, hiding on, at least two displays.
- **When** for 10 minutes: plug / unplug a display, change resolution, sleep / wake the display, lock / unlock —
  at least 50 changes, several within 1 s of each other.
- **Then** no new crash report for the app; the log shows `hide: active` after the last change; at most one
  `re-applying` line per burst once D-03 is fixed (plus one per click or shortcut inside the burst: a user action
  starts a new burst, D-13).
- **Also check** the log has no `own item not found, released` line while the screen is unlocked and in use, and that
  `hide: active` / own-item-not-found pairs (activation, then not found, then activation again) occur at most once per 5 s.
- **Also check (F-10, Roy, real Mac):** with click-empty-bar and hover-reveal on, click and hover the bar right next to our icon on both displays (active and inactive bar) while unplugging a display: no crash report, and an empty-bar click 30 pt away still toggles. With Settings open and frontmost, click and hover the empty bar: nothing happens (by design, T-12) and no crash report; close Settings and both work again. With Settings open and in front, items hidden: click the clock, Notification Center opens.
- **Evidence** C2 (crash inside a 4-event burst) and C4.

Round 2 (T-08 to T-10): the rest of the C2 class. The crash proved that an Accessibility query for our own pid is answered
in-process by AppKit on the calling thread. Three bar hit tests still run off main next to our own icon
(`clockClicked` `main.swift:253-259`, `whenOverEmptyBar` `main.swift:291-303`, `revealedBarClick`
`SupportPrompt.swift:49-61`), and `extras()` reads `NSScreen.screens` on the read queue (`AX.swift:53`) while main may be
rebuilding the screen list. What a test can pin: the geometry of "this point is over our own icon" (pure) and the wiring
at the three call sites and the two `extras()` callers (source guards). What it cannot pin: whether macOS answers a
system-wide hit test over our own icon in-process (fable check B: unverified). The contract avoids that question by never
asking it: no hit test at a point over our own icon, and no attribute read of an element whose pid is ours off main.

#### T-08 | P1 | unit | GUARD | A bar hit-test point over our own icon is never sent to Accessibility
- Status when built: XFAIL-S; GUARD since F-10. Needs harness H12.
- Given: our status window's AppKit frame `(1100, 958, 22, 24)` (main reads it before the hit test leaves main).
- When: `clearOfOwnIcon` (H12) is asked for (a) `(1111, 970)` (centre of our icon), (b) `(1100, 970)` (its left edge),
  (c) `(1105, 970)` (the +20 pt `whenOverEmptyBar` probe of a pointer on bare bar at 1085), (d) `(1150, 970)` (28 pt
  right of our icon's right edge), (e) `(1111, 970)` with no status window (nil).
- Then: (a), (b), (c) false; (d), (e) true. (d), (e) keep a fix from
  dropping probes that are clear of us.
- Was: no such check; every probe was hit-tested off main, and the comment at `main.swift:293` ("over our own icon it is
  answered by our main thread") stated the belief the C2 crash proved wrong. F-10 gives `clearOfOwnIcon` its real body.
- Evidence: C2 crash stack (own-pid `AXUIElementCopyAttributeValue` → `NSAccessibilityMockStatusBarItem` on a background
  queue); `whenOverEmptyBar` probes ±20 pt around the pointer, so a click on bare bar next to our icon probes our icon,
  then reads `kAXRoleAttribute` of the hit element off main (`main.swift:299-300`). Invariant I9.

#### T-09 | P1 | unit | GUARD | Every bar hit test skips points over our own icon and never queries our own element off main
- Status when built: XFAIL-S; GUARD since F-10.
- Given: `main.swift` and `SupportPrompt.swift` read as text (they are not in the qa package).
- When: the test finds every function that calls `AXUIElementCopyElementAtPosition(` (`clockClicked`, `whenOverEmptyBar`,
  `revealedBarClick`; `HARNESS:` if it finds fewer than 3).
- Then: each reads `status.button?.window?.frame` on a line before its `DispatchQueue.global`, and calls `clearOfOwnIcon(`
  on a line before its `AXUIElementCopyElementAtPosition(`; `clockClicked` and `whenOverEmptyBar` (they read attributes
  of the hit element) also compare `pid(` with `getpid()` before their first `text(`. The pid check is wiring only: it needs a
  live AX element to run.
- Was: none of the three markers was present.
- Evidence: fable check B § F-2; reviews (F-2 should 1, 2c14883 should). A `revealedBarClick` hit reads only the pid
  (`AXUIElementGetPid`, from the element ref), so it needs no pid check.

#### T-10 | P1 | unit | GUARD | The screen list a bar read uses is captured on the main thread
- Status when built: XFAIL-S; GUARD since F-10.
- Given: `AX.swift`, `Hiding.swift` and `Icons.swift` read as text.
- When: the test looks at the `func extras(` body, the `func readAndHide` body and the `func captureIcons` body.
- Then: `extras` takes `screens:` as a parameter and its body has no `BarScreen.current` and no `NSScreen`; in
  `readAndHide`, `BarScreen.current` appears on a line before `DispatchQueue.global`; in `captureIcons`, it appears on a
  line before `SCShareableContent`. `HARNESS:` if a function is not found.
- Was: `extras()` read `BarScreen.current` (`NSScreen.screens`, `auxiliaryTopRightArea`) at `AX.swift:53`, called on the
  read queue (`Hiding.swift:115`) and in the ScreenCaptureKit callback (`Icons.swift:44`); now `extras(screens:)`, captured on main.
- Evidence: the C2 crash happened while main was in `_NSCGSDisplayConfigurationUpdate` (the screen list being rebuilt);
  F-5 added `.frame` reads on the same objects off main (review of 22f144d, should 3). Suspected from code, not proven
  for `NSScreen`. Invariant I9.

#### T-11 | P1 | unit | GUARD | A pointer on the top pixel row over our own icon is not hit-tested either
- Status when built: GUARD (F-10).
- Given: our status window's AppKit frame `(1100, 958, 22, 24)` (top of the primary screen at 982).
- When: `clearOfOwnIcon` is asked for (a) `(1111, 982)` (pointer at the screen's top edge: `mouseLocation.y == frame.maxY`),
  (b) `(1111, 990)` (9 pt above the window: another display stacked above).
- Then: (a) false, (b) true.
- **Catches:** a plain `contains` (no vertical slack: the most common pointer position over the bar is hit-tested; mutation: drop the `insetBy`) and a slack so wide that a display stacked above loses its clicks.

#### T-12 | P1 | unit | GUARD | Bar hit tests are skipped while our own window is front
- Status when built: GUARD (F-10).
- Given: `main.swift` and `SupportPrompt.swift` read as text.
- When: the test finds `whenOverEmptyBar`, `revealedBarClick` (each calls `AXUIElementCopyElementAtPosition(`) and `clockClicked`.
- Then: `whenOverEmptyBar` and `revealedBarClick` each have a line with `NSApp.isActive` and `return` before their first `DispatchQueue.global` line; `clockClicked` has no `NSApp.isActive` line at all.
- **Catches:** (a) deleting the `guard !NSApp.isActive else { return }` line of `whenOverEmptyBar` or `revealedBarClick` (mutation): while Settings or the update window is front the active menu bar is ours, so every hit test lands on our own process, which the C2 contract forbids off main; running them on main instead would let main wait on other processes. Cost: click-empty-bar and hover-reveal do nothing while our Settings window is front. (b) re-adding that guard to `clockClicked` (mutation): the clock click would no longer open Notification Center while Settings is in front and items are hidden.

### V — Which items count as visible (S2)

All V scenarios drive `barVisibility` (H6) with frames sorted by x, largest first, as `extras()` does.

#### V-01 | P1 | unit | GUARD | On one notch display: left of the notch, stacked under a neighbour, or parked = not visible
- Status when built: GUARD.
- **Given** `single`; items at x 1400, 1360, 1350, 700 (y 0) and one parked at `(0, 982)`.
- **When** visibility is computed.
- **Then** visible, visible, not visible (its midpoint 1365 is past its right-hand neighbour's left edge 1360), not
  visible (700 < 860), not visible (parked).
- **Evidence** `AX.swift:49-57`.

#### V-02 | P1 | unit | GUARD | Items on the bar of a display left of the primary are visible
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `leftExt`; items at `(−200, 0)` and `(−260, 0)` (the left display's bar), one at `(2400, 0)`.
- **When** visibility is computed.
- **Then** all three are visible.
- **Was** every x < 0 read "not visible" (primary-only notch limit), so the icon bar listed items that are on the bar; now each display's own notch / left edge is used.
- **Evidence** S2; the field log has 40 lines with negative x, so this layout is in real use.

#### V-03 | P1 | unit | GUARD | The notch rule uses the notch of the display the item is on
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `notchSecondary`; items on the built-in bar at `(3900, 458)` and `(3000, 458)`; one on the primary at `(300, 0)`.
- **When** visibility is computed.
- **Then** visible; not visible (3000 < 3420, left of that display's notch); visible (the primary has no notch).
- **Was** the limit came from the first screen only, so an item left of a secondary display's notch read visible; now the item's own display's notch is used.
- **Evidence** S2, suspected from code.

#### V-04 | P2 | unit | GUARD | An item is "stacked under a neighbour" only against items on its own display's bar
- Status when built: GUARD (fixed in F-5; was XFAIL-S).
- **Given** `stacked`; item A on the primary bar at `(1300, 0)`, item B on the upper display's bar at `(1310, −1440)`.
- **When** visibility is computed.
- **Then** both are visible.
- **Was** all displays' items were one row by raw x, so A read not visible; now the neighbour is tracked per display.
- **Evidence** S2, suspected from code.

#### V-05 | P2 | unit | GUARD | A notch display's items right of its notch stay visible when it is not the first screen
- Status when built: GUARD (added with F-5).
- **Given** `notchSecondary`; items on the built-in bar at `(3900, 458)` and `(3700, 458)` (right of the notch start 3420, not overlapping).
- **When** visibility is computed.
- **Then** both are visible.
- **Catches:** the notch start compared against the display-local x (`f.minX − frame.minX`); mutation run, fails. Passes on the unfixed code (first screen has no notch), so it only guards the per-display rule.

#### V-06 | P2 | unit | GUARD | An item on a bar by y but on no display by x is not visible
- Status when built: GUARD (added with F-5).
- **Given** `leftLow`; items at `(2700, 0)` (right of every display) and `(−715, 0)` (the left display by x, whose bar is at y 200).
- **When** visibility is computed.
- **Then** neither is visible.
- **Catches:** the `barDisplay == nil → false` branch replaced by an `onBar(y)` gate with a fallback to display 0; mutation run, fails. Fails on the unfixed code ((2700, 0) read visible: any display's y counted).

#### V-07 | P2 | unit | GUARD | The notch start is global whether macOS reports it global or screen-local
- Status when built: GUARD (added with F-5; `notchStart` in `AX.swift`).
- **Given** a display at frame (524, −982, 1512, 982): `auxiliaryTopRightArea` x 1374 (global, ends at the right edge) or 850 (local); a display at origin 0 with area x 850; no area.
- **When** `notchStart` is asked.
- **Then** 1374, 1374, 850, nil.
- **Catches:** a containment rule (850 lies inside 524..<2036, gives 850 for the local case) and a missing offset branch; both mutations run, fail. The real coordinate space is unverified (no notch display at hand): manual check on a notch display that is not at x = 0.

### D — Display changes, wake and ⌘-drag (C3, C4)

#### D-01 | P1 | unit | GUARD | After a ⌘-drag of our icon the cached left / right split is not used
- Status when built: GUARD.
- **Given** `single`; the last read had our item at midX 1111.
- **When** our status window (its AppKit frame, on that display's bar) now has midX (a) 1151, (b) 1112; and, on `sideBySide`, (c) the last read was on the
  built-in bar at 364 pt from its edge and the window is now on the external display at 404 pt from its edge.
- **Then** `ownItemMoved` (H7) is true for (a) and (c), false for (b).
- **Evidence** issue #7, fixed in 1.3.3 (`Hiding.swift:85-97`): hiding from a split taken at the old spot hid apps right
  of the icon. No check until now.

#### D-02 | P2 | unit | GUARD | A display switch alone is not a drag: the cached hide is used
- Status when built: GUARD (fixed in F-3; was XFAIL-C).
- **Given** `sideBySide`; the last read had our item on the built-in bar at midX 1148 (364 pt from its edge); our status
  window's frame is now on the external display's bar, midX 3708 (364 pt from its edge).
- **When** `ownItemMoved` is asked.
- **Then** false.
- **Was** raw x was compared, so a display switch counted as a drag and the instant hide was skipped; now each side's distance from its own display's right edge is compared.
- **Evidence** C3: 57 "own item moved" lines in the field log, 52 of them jumps of exactly one display width.

#### D-03 | P2 | unit | GUARD | A burst of screen-change / wake events releases the bar once and re-reads it once
- Status when built: GUARD (fixed in F-4; was XFAIL-C).
- **Given** a `ReapplyBurst` (H8); events at t = 0, 0.4, 0.9, 1.5, 2.2, 2.9 s; each event's delayed read is due 3 s
  after it. The test interleaves events and due reads in time order. `restricted` is true only at the first event:
  the first release drops the list and nothing in this replay activates one.
- **When** the app asks "release now?" at each event and "read now?" at each due time.
- **Then** exactly 1 release (the first event) and exactly 1 read (the last event's, due at 5.9 s).
- **Was** 6 releases and 6 reads (every event ran `stopHiding` and scheduled its own read); `ReapplyBurst` now counts events less than 3 s apart as one burst and only the last token is due.
- **Evidence** C4: 770 re-apply lines in 264 bursts in the field log, 116 bursts of 3 or more, at most 9.
  The gaps here are ≤ 0.7 s, so the test holds for any window of PD-3.

#### D-04 | P2 | unit | DECISION | A single screen change releases at once and re-reads once the burst window has passed
- Status when built: GUARD.
- **Given** a fresh `ReapplyBurst`.
- **When** one event, then its due read.
- **Then** release = yes, read = yes (due 3 s after the event under PD-3 B).
- **Evidence** `Hiding.swift:40-49`: a display change can leave MenuBarAgent with a stale layout. Round 1: was GUARD
  with a 1 s read; PD-3 B moves the read, so the test passes the event time and asks `due` at 3 s.

#### D-05 | P2 | unit | DECISION | Two screen changes more than the burst window apart are two full cycles
- Status when built: DECISION (PD-3; the default equals today's behaviour for this input, so no `knownBug`).
- **Given** a fresh `ReapplyBurst`.
- **When** event at t = 0, its due read, then an event at t = 4 s, its due read.
- **Then** 2 releases, 2 reads.
- **Evidence** PD-3 B: one burst = events less than 3 s apart. Round 1: the H8 stub took no time, so the old version
  (2 s apart) could not tell a burst from two cycles; `ReapplyBurst.event` now takes the event time.

#### D-06 | P2 | unit | GUARD | Screen-change events 1–3 s apart are one burst: one trailing read
- Status when built: GUARD (fixed in F-4; added round 1, fable check A; was XFAIL-C).
- **Given** a `ReapplyBurst`; events at t = 0, 1.6, 3.8 s (gaps 1.6 and 2.2 s).
- **When** the app asks "read now?" at every scheduled due time.
- **Then** exactly 1 read, at or after 3.8 + 3 s; none earlier.
- **Was** 3 reads, 1 s after each event; the read at 1 s activated ~0.6 s later and the next event released it again. Now only the last event's read is due, 3 s after it.
- **Evidence** C4; fable check A over the field log: 235 of 506 re-apply gaps under 3 s are 1–3 s; 91 releases threw
  away an activation ≤ 3 s old. PD-3 B.

#### D-07 | P2 | unit | GUARD | Every screen-change event while a restriction is held releases it
- Status when built: GUARD (added round 1, fable check A).
- **Given** a `ReapplyBurst`; an event at t = 0; an allow-list is activated at t = 0.8 (defensive: after F-4 only a user action can activate one mid-burst).
- **When** a second event arrives at t = 1.2 with a restriction held.
- **Then** that event answers release = yes: a list activated in mid-burst is never kept against a stale layout.
- **Evidence** fable check A: "release at the first event only" would leave a mid-burst list in place and the trailing
  read finds `allow == allowed` and returns (`Hiding.swift:197`). Before F-4 every event released; now kept as a defensive rule.

#### D-08 | P2 | unit | GUARD | An own frame from the last read that matches no display counts as moved
- Status when built: GUARD (added with F-3).
- **Given** `sideBySide`; the last read had our frame at midX −300 (on no display); our status window is on the primary, 300 pt from its edge.
- **When** `ownItemMoved` is asked.
- **Then** true (skip the cache, read fresh).
- **Catches:** the `barDisplay(lastMe) != nil` guard removed (the garbage distance 300 equals the window's 300, so it would read "not moved"); mutation run, fails. Passes on the unfixed code (raw x differs), so it guards the new fail-safe only.

#### D-09 | P2 | unit | GUARD | A ⌘-drag on the external display is still a move after a display switch
- Status when built: GUARD (added with F-3).
- **Given** `sideBySide`; the last read had our item on the built-in bar 364 pt from its edge; the window is now on the external display 300 pt from its edge.
- **When** `ownItemMoved` is asked.
- **Then** true.
- **Catches:** a fix that treats any display switch as "not moved" (the negative of D-02); mutation run, fails. Passes on the unfixed code (raw x differs).

#### D-10 | P2 | unit | GUARD | A mid-burst event with no list held does not release
- Status when built: GUARD (added with F-4).
- **Given** a `ReapplyBurst`; an event at t = 0 and one at t = 1.0, both with no restriction held.
- **When** the second event is asked.
- **Then** release = no (the first event already released).
- **Catches:** `release` always true (the unfixed stub); mutation run, fails.

#### D-14 | P2 | unit | GUARD | A status window on no display counts as moved
- Status when built: GUARD (added with F-3 review).
- **Given** `sideBySide`; our status window's centre above every display (AppKit y 5000); `lastMe` on the primary bar 364 pt from its edge, same x as the window.
- **When** `ownItemMoved` is asked.
- **Then** true (skip the cache, read fresh).
- **Catches:** the window-display lookup falling back (`?? screens[0]`) or matching by x only (364 vs 364, reads "not moved"); mutation run, fails. Fails on the unfixed code (raw x is equal, reads "not moved").

#### D-11 | P2 | unit | GUARD | Events exactly 3 s apart are two bursts
- Status when built: GUARD (added with F-4).
- **Given** a `ReapplyBurst`; events at t = 0 and t = 3.0, none with a restriction held.
- **When** both are asked.
- **Then** both release: the boundary of "less than 3 s apart".
- **Catches:** the window test written `t - last > 3`; mutation run, fails. Passes on the unfixed code (always releases), so it guards the boundary only.

#### D-12 | P2 | unit | GUARD | No allow-list is activated until 3 s after a burst's last event
- Status when built: GUARD (added with F-4).
- **Given** a fresh `ReapplyBurst`; then events at t = 0 and t = 1.5.
- **When** `settling(at:)` is asked: fresh at 0; after the events at 4.4 and 4.5.
- **Then** fresh: not settling (a Mac that never had a screen change hides at once); 4.4: settling; 4.5: not.
- **Catches:** a `last` that starts at 0 instead of -infinity (fresh would be settling); mutation run, fails. `settling` did not exist before F-4.

#### D-13 | P2 | unit | GUARD | A user action during a burst activates at once, and the next event releases again
- Status when built: GUARD (added with F-4).
- **Given** a `ReapplyBurst`; events at t = 0 and t = 1.0.
- **When** `userAction()` is called; then `settling(at: 1.1)`; then an event at 1.5 with a restriction held; then `settling(at: 1.6)`.
- **Then** not settling; the event releases; settling again.
- **Catches:** `userAction()` that does nothing; mutation run, fails. `userAction` did not exist before F-4.

#### D-15 | P2 | unit | GUARD | A display that keeps flapping holds hiding off for at most 15 s
- Status when built: DECISION (PD-5); GUARD since F-11 (PD-5 B).
- Given: a fresh `ReapplyBurst`; events every 2 s at t = 0, 2, 4, …, 14, none with a restriction held.
- When: `settling(at: 14.5)` is asked; then an event at t = 16; then `settling(at: 16.5)`.
- Then: 14.5 → settling (inside the cap); 16.5 → not settling (16.5 s after the burst's first event, past the 15 s cap),
  although the last event was 0.5 s ago.
- Was: `settling` looked only at the last event, so a display sending events less than 3 s apart holds every activation
  off for as long as it flaps.
- Evidence: fable check B § F-4 ("no cap"); field maximum burst 8 s: the cap binds on 0 of 287 field bursts (the 2 field chains of 3-8 s gaps, 16 s and 24 s, are D-20). PD-5.

#### D-16 | P2 | unit | GUARD | Past the burst cap, a screen-change event no longer releases a held list
- Status when built: DECISION (PD-5); GUARD since F-11 (PD-5 B).
- Given: a fresh `ReapplyBurst`; events at t = 0 and 2 (no restriction), t = 4 with a restriction held, then 6, 8, …, 16
  (no restriction).
- When: an event at t = 18 arrives with a restriction held (the poll activated a list after the cap).
- Then: the t = 4 event answers release = yes (D-07 holds inside the cap); the t = 18 event answers
  release = no.
- Was: every event that found a list held released it (D-07), so after any cap the poll would activate and the next
  event would release again: the bar flashes every few seconds while the display flaps.
- Evidence: PD-5 B. Cost named there: past the cap a list stays held through further events of the same burst.

#### D-19 | P2 | unit | GUARD | The burst cap ends exactly 15 s after the burst's first event
- Status when built: GUARD (F-11).
- Given: a fresh `ReapplyBurst`; events every 2 s from t = 0 to 14, then 14.9 (none with a restriction held).
- When: `settling(at: 14.95)`; an event at t = 15.0 with a restriction held; `settling(at: 15.0)`.
- Then: settling yes; release = no; not settling.
- Catches: a `<= 15` boundary (one more release / hold-off at 15.0) and a cap measured from the last event instead of
  the first (would still settle at 15.0). Mutation-checked in the F-11 run.

#### D-17 | P2 | unit | GUARD | A burst after 8 s or more of quiet starts its own 15 s cap
- Status when built: GUARD.
- Given: a fresh `ReapplyBurst`; events every 2 s from t = 0 to 20, then quiet.
- When: an event at t = 30 (10 s gap), then `settling(at: 31)`.
- Then: the t = 30 event answers release = yes, and 31 → settling (the new chain's hold-off runs).
- Catches: a burst start that is set once and never reset (31 − 0 ≥ 15 would read "not settling"). Passes on today's
  code (no cap), so it only guards the PD-5 change.

#### D-18 | P2 | unit | GUARD | After a user action, the next screen-change event starts a new burst and releases
- Status when built: GUARD.
- Given: a fresh `ReapplyBurst`; events at t = 0 and 1.0, no restriction held.
- When: `userAction()`; then an event at t = 1.5 with no restriction held.
- Then: release = yes.
- Catches: a `userAction` that only bypasses `settling` (a flag) without resetting the burst: 1.5 − 1.0 < 3 and nothing
  held would answer no. D-13 does not catch it (its event has a restriction held, which releases anyway).
- Evidence: review of 3d0d195, should 2.

#### D-20 | P3 | unit | GUARD | Display events 3 to 8 s apart in one long chain are capped too
- Status when built: XFAIL-C (added round 2 B7, independent check pass B, missed item 2); GUARD since F-16.
- **Given** screen-change events at t = 0, 4, 8, 12, 16, 20, 24 s (gaps of 4 s, each a new burst under PD-3 B).
- **When** the app asks "release now?" at each event with a list held.
- **Then** after 15 s of the chain (PD-5 B) a further event no longer releases the held list.
- **Was** every event was a new burst (gap >= 3 s), so each released: the bar flashed once per event for as long as it flapped. F-16: events less than 8 s apart share one chain and one 15 s cap.
- **Evidence** field log: 2 chains of re-apply events 3 to 8 s apart (16 s and 24 s long), 4 flashes each, longest shown
  stretch 5.6 s (check-r2-b section 1).

#### D-21 | P3 | unit | GUARD | Inside a chain's 15 s each burst of the chain still releases
- Status when built: GUARD (F-16; plan name D-NEW1).
- **Given** a fresh `ReapplyBurst`; events at 0, 4, 8, 12 with no list held.
- **Then** all four release (each is a burst's first event inside the chain's 15 s).
- **Catches:** a chain rule that suppresses the burst-first release inside the cap (mutation: the release keyed on `t - last >= 8`).
  Passes on the unfixed code too (it already released every burst), so it guards the fix against over-capping.

#### D-22 | P3 | unit | GUARD | Past a chain's 15 s no activation is held off
- Status when built: GUARD (F-16; plan name D-NEW2).
- **Given** a fresh `ReapplyBurst`; events at 0, 4, 8, 12, 13.5 (no list held).
- **When** `settling(at: 14.9)` and `settling(at: 15.5)`.
- **Then** 14.9 settles; 15.5 does not (past the chain's 15 s, 2 s after the last event).
- **Catches:** the cap applied to the release only, with `settling` still counted per burst.

#### D-23 | P3 | unit | GUARD | An event 8 s or more after the previous one starts a new chain
- Status when built: GUARD (F-16; plan name D-NEW3).
- **Given** two fresh `ReapplyBurst`s, each with events at 0, 4, 8, 12.
- **When** one gets an event at 20.0 (gap 8.0) and the other at 19.9 (gap 7.9), a list held at both.
- **Then** 20.0 releases and `settling(at: 21)` is yes; 19.9 does not release (19.9 s into its chain).
- **Catches:** a `> 8` boundary, or a chain gap that drifts from the documented 8 s.

### N — New, relaunched and re-created items (S3, S4)

#### N-01 | P1 | unit | GUARD | The first inventory only records the apps; later a never-seen app is reported as new once
- Status when built: GUARD.
- **Given** no known-apps list yet.
- **When** `freshApps` (H10) gets ids {`com.example.a`, `com.apple.x`}; then, with the stored list, {`com.example.a`,
  `com.example.b`, `com.apple.y`}; then the same set again.
- **Then** call 1: known = [`com.example.a`], nothing new. Call 2: new = {`com.example.b`}, known =
  [`com.example.a`, `com.example.b`]. Call 3: nothing new. `com.apple.*` never appears in either.
- **Evidence** 1.8.2 (`Hiding.swift:64-74`), no check until now.

#### N-02 | P2 | unit | DECISION | A process whose item has left the bar's list for one read stays seen
- Status when built: DECISION (PD-4 default A since round 1: equals today, no `knownBug`).
- **Given** seen pids {10}; pid 10 (`com.example.toggler`, in `/Applications`) is alive; a read that found our own item
  on the bar lists no item for pid 10.
- **When** `nextSeen` (H10) runs, then `unseenBundles` with its result.
- **Then** (PD-4 A) pid 10 is still seen and `com.example.toggler` is not in the unseen set: one itemless read is not
  proof the item is gone.
- **Today** a pid stays seen until it exits (`Hiding.swift:122-123`); an item it re-creates while its bundle is off the
  list is never placed and never listed (`AX.swift:100-104`).
- **Evidence** S3, suspected from code; no field data.

#### N-03 | P2 | unit | GUARD | A read that does not find our own item forgets no process
- Status when built: GUARD.
- **Given** seen pids {10, 11}, both alive.
- **When** `nextSeen` runs for a read with no items and our own item not found (lock screen).
- **Then** seen = {10, 11}.
- **Evidence** the field log shows items leaving AX as a group on lock / display sleep. Forgetting them there would
  allow every hidden app for one poll after each unlock. Guards any fix for N-02.

#### N-04 | P2 | unit | GUARD | An Apple menu extra that relaunches while hiding is allowed again
- Status when built: XFAIL-S (batch B6, round 2); GUARD since F-12. Needs harness H15.
- Given: running `com.apple.example.menu` from `/System/Applications/Example.app` with pid 21 (relaunched: pid 21 not
  seen), and `com.apple.example.agent` from `/System/Library/CoreServices/Agent.app` with pid 22 (never had an item);
  bundles that showed an item earlier this launch (`hadItem`) = {`com.apple.example.menu`}.
- When: `unseenBundles(running, seen: [], hadItem:)` (H15) runs.
- Then: `com.apple.example.menu` is in the result; `com.apple.example.agent` is
  not (an Apple process that never showed an item must not join the list, or the list would change
  with every Apple background app that starts or quits).
- Was: only `/Applications/` or nil paths were candidates (`AX.swift:133-137`), and `knownApps` skips `com.apple.*`
  (`freshApps`), so a relaunched Apple menu extra that was denied or always-hidden was never placed again, not even while
  shown, until our restart. F-12: a `com.apple.*` bundle in `hadItem` is a candidate too. No loss seen in the field log.
- Evidence: forensics S4 (P3), from code. Whether MenuBarAgent shows an Apple bundle outside `/Applications` by bundle id
  is unverified; if it cannot, the fix adds one id to the list and changes nothing on screen (never a regression).

#### N-05 | P2 | unit | GUARD | An Apple menu extra that showed an item stays off the extra allow-list while its process is seen or gone; non-Apple bundles are not re-added
- Status when built: GUARD (F-12).
- Given: `hadItem` = {`com.apple.example.menu`}; (a) it runs with pid 21 and `seen` = {21}; (b) nothing runs; (c) `hadItem` = {`com.example.tool`}, running from `/Users/u/Applications/Tool.app`, pid 30, `seen` = [].
- When: `unseenBundles(running, seen:, hadItem:)` runs for each.
- Then: all three give an empty set.
- **Catches:** `hadItem` added after the `seen` subtraction (a: the id would sit on the allow-list for good); `hadItem` unioned without checking it runs (b: every Apple extra ever seen joins every list); dropping the `com.apple.` guard (c: lead decision, only `com.apple.*`; non-Apple apps are covered by `knownApps`, PD-4 A).

#### N-06 | P2 | unit | GUARD | The bar read feeds the "had an item" record and the allow-list reads it
- Status when built: GUARD (added round 2 B7, independent check pass B, missed item 3).
- **Given** the app sources.
- **When** the bar read's main block and the unseen-bundle query are read as text.
- **Then** the read block adds the read's bundles to the record before `applyHide(`, and the unseen query passes it in.
- **Catches:** a revert of either wiring line, which today leaves every test green and the F-12 fix dead.

### HK — Shortcuts

#### HK-01 | P1 | unit | GUARD | A corrupt stored shortcut is "no shortcut", never a trap
- Status when built: GUARD.
- **Given** stored values nil, `""`, `"abc"`, `"11"`, `"11:6144:1"`, `"-1:0"`, `"65536:0"`, `"11:-5"`,
  `"11:4294967296"`, `"11:99999999999999999999"`.
- **When** `parseShortcut` (H9) parses each.
- **Then** nil for all. `"11:6144"` gives key 11, mods 6144; `"65535:4294967295"` gives key 65535, mods 4294967295.
- **Evidence** `Shortcuts.swift:16-20` ("corrupt defaults must not trap": the values go into `UInt32(…)` at `:90`).

#### HK-02 | P2 | unit | GUARD | Each old preset migrates to its key combination; an unknown one to "off"
- Status when built: GUARD.
- **Given** legacy `hotkey` values nil, `ctrl-opt-b`, `ctrl-opt-cmd-m`, `ctrl-opt-h`, `ctrl-opt-m`, `something-else`.
- **When** `legacyBarShortcut` (H9) maps each.
- **Then** nil and `ctrl-opt-b` → B with ⌃⌥; `ctrl-opt-cmd-m` → M with ⌃⌥⌘; `ctrl-opt-h` → H with ⌃⌥; `ctrl-opt-m` → M
  with ⌃⌥ (each compared with `"<key>:<mods>"` built from the Carbon constants, and parsed back by `parseShortcut`);
  `something-else` → `""`.
- **Evidence** `Shortcuts.swift:67-75`.

### U — Usage counts

#### U-01 | P1 | unit | GUARD | Every usage counter the app sends is one the relay accepts
- Status when built: GUARD.
- **Given** the app's Swift sources in the repo root (read as text).
- **When** the test collects every string literal passed to `count("…")` and every literal that starts with
  `supportCard_` or `feedbackCard_`.
- **Then** the set equals {`reveals`, `tidyUps`, `appMenuOpened`, `iconBarOpened`, `supportCard_tip`,
  `supportCard_snooze`, `supportCard_never`, `feedbackCard_report`, `feedbackCard_notNow`, `feedbackCard_never`}, and
  no `count(` call outside `FeedbackWiring.swift` / `UsageData.swift` passes anything but a literal or a variable
  named `name` (`HARNESS:` if the scan finds fewer than 4 calls).
- **Evidence** 1.9.0: the relay rejects a report with an unknown counter name. Its accepted list lives in the relay's
  own repo; this set is the copy to update together with it.

#### U-02 | P2 | unit | GUARD | A re-hide that leaves the allow-list unchanged still counts as a tidy-up
- Status when built: XFAIL-S (batch B6, round 2); GUARD since F-13. A source guard: the count logic (`tidyHidden`) is right; only one exit
  of `applyHide` does not reach it, which no pure test can see.
- Given: `Hiding.swift` read as text; the case it guards: always-hidden apps keep a restriction while shown and nothing
  else is left of our icon, so the user reveals, uses an item and re-hides, and the new allow-list equals the one held.
- When: the test finds the `guard allow != allowed || assertion == nil else` line in `applyHide` (`HARNESS:` if absent).
- Then: its else branch (that line, or the next 3 lines up to its `return`) calls `tidyHidden()` before returning.
  (`tidyHidden` counts only right after a re-hide of a used reveal, at most once,
  so calling it on every unchanged poll is safe.)
- Was: `applyHide` returned early (`Hiding.swift:197`) and `tidyHidden()` ran only in a new activation's completion
  (`Hiding.swift:220`): such a user's tidy-ups are never counted, so the feedback and Ko-fi cards never reach their
  tidy-up thresholds.
- Evidence: forensics S5 (P3), from code.

#### U-03 | P2 | unit | GUARD | A tidy-up is counted at most once per re-hide
- Status when built: GUARD (F-13). A source guard (the logic lives on `Lister`, outside the qa package), same class as U-02.
- Given: `SupportPrompt.swift` read as text; the `func tidyHidden` body (`HARNESS:` if absent).
- When: the test looks for the `guard case .hiding` line, the `tidy = .idle` line and the `count("tidyUps")` line.
- Then: the `guard case .hiding` line comes first, and `tidy = .idle` is on a line before `count("tidyUps")`.
- Catches: with F-13 the unchanged exit calls `tidyHidden` on every 5 s poll; a reset moved after the count or dropped
  would count a tidy-up every 5 s inside the 5 s window and bring the Ko-fi / feedback cards early; a missing
  `.hiding` guard would count on every poll. Passes on the unfixed code (guards the F-13 call), so mutation-checked.

### X — Menu, click and window guards

#### X-01 | P1 | unit | GUARD | The status item never gets a tooltip
- **Given** the app's Swift sources in the repo root (read as text, comment lines dropped).
- **When** the test collects every `.toolTip` use.
- **Then** the only one is the icon-bar cell's (`b.toolTip = e.name`); none is on a line or statement that names
  `status`. `HARNESS:` if the icon-bar line is not found (the scan is broken).
- **Evidence** fixed in 1.7.3: on macOS 27 a status-item tooltip can stick on screen (`main.swift:334`). No check until now.

#### X-02 | P2 | unit | GUARD | Quit in the right-click menu targets the application
- **Given** `main.swift` read as text.
- **When** the test looks at the statements that build the `Quit SmartHiddenBar` row in `menuNeedsUpdate`.
- **Then** the row's target is set to `NSApp` after it is created.
- **Evidence** fixed in 1.1.0: with the row's default target the item is disabled (`main.swift:441-442`).

#### X-03 | P1 | unit | GUARD | Cycle click: show → icon bar with what is still off the bar → hide
- Status when built: GUARD.
- **Given** click mode `cycle`.
- **When** `clickAction` (H10) is asked for: (a) hidden; (b) shown, icon bar down, something off the bar; (c) shown,
  icon bar down, nothing off the bar; (d) shown, icon bar up. Also mode `toggle` and mode `bar` (bar up / down).
- **Then** (a) toggle; (b) show icon bar; (c) and (d) close icon bar + toggle; `toggle` → toggle; `bar` → hide / show
  icon bar.
- **Evidence** `main.swift:357-372` (README click modes).

#### X-04 | P2 | unit | GUARD | A settings window takes focus back once, within 1.5 s, and never after user input
- Status when built: GUARD.
- **Given** the window was shown `elapsed` s ago; the last click or key press was `sinceInput` s ago.
- **When** `mayRetakeFront` (H10) is asked.
- **Then** yes for elapsed 0.5 / sinceInput 3; no for elapsed 0.5 / sinceInput 0.2 (the user clicked elsewhere); no for
  elapsed 1.6; no when already done once; no when the app is not regular or the window is not visible.
- **Evidence** fixed in 1.7.2 (`Settings.swift:225-241`).

#### X-05 | P2 | unit | GUARD | A copy that LaunchServices does not resolve to refuses to run; a stale duplicate is unregistered first
- Status when built: GUARD (batch B6, round 2). Needs harness H14 (the decision out of `checkLocation`; `lsregister`,
  the alert and `exit` stay in `main.swift`).
- Given: paths already symlink-resolved: we run from P = `/Applications/Example.app`; registered copies = [P,
  `/Volumes/Build/Example.app`, `/Applications/Old/Example.app`].
- When: `staleCopies(me:resolved:copies:)` (H14) is asked for (a) LaunchServices answer = P; (b) answer =
  `/Volumes/Build/Example.app`; (c) answer = nil; (d) we run from `/Volumes/Build/Example.app` and the answer is P.
- Then: (a) [] (run); (b) and (c) the two other copies, never P; (d) [] (a copy outside `/Applications` never unregisters
  the real install; `checkLocation` then shows the alert and exits because the answer is not us).
- Catches: P included in its own list (we would unregister ourselves), or (d) unregistering from a build-folder copy.
- Evidence: fixed in 1.1.3 (`main.swift:146-173`), no check until now.

#### X-06 | P2 | unit | GUARD | The icon bar lists exactly what is off the bar right now
- Status when built: GUARD.
- **When** `isOffBar` (H10) is asked for an item that is: (a) not visible; (b) visible, bundle denied, hidden on;
  (c) same, hidden off; (d) same as (b) but disabled; (e) visible, always-hidden, a restriction held; (f) same, no
  restriction held; (g) visible, neither.
- **Then** yes for (a), (b), (e); no for (c), (d), (f), (g).
- **Evidence** `main.swift:501-507`.

#### X-07 | P2 | unit | GUARD | The icon capture crops only items on the primary display's bar
- Status when built: GUARD (added with F-5).
- **Given** `Icons.swift` as text (comment lines dropped).
- **When** the test finds the `captureIcons` item filter line.
- **Then** it contains `(-1..<10).contains($0.y)`; `HARNESS:` if the line is not found.
- **Catches:** the old `$0.y < 10` filter (items on a display stacked above the primary would be cropped from the wrong strip); mutation run, fails. Fails on the unfixed code.

#### X-08 | P2 | unit | GUARD | Every user entry point ends a burst's hold-off
- Status when built: GUARD (added with F-4).
- **Given** `main.swift` and `Settings.swift` read as text (they are not in the qa package).
- **When** the test looks at `toggleHidden`, `toggleDisabled`, `alwaysHiddenChanged` and the `splitApps` change handler.
- **Then** each contains `burst.userAction()`. `HARNESS:` if one is not found.
- **Catches:** one call removed (a user hide waiting up to 3 s after a display change); mutation run, fails. Automatic callers (`rehideNow`, Notification Center close, poll, app launch) deliberately do not call it.

#### X-09 | P2 | unit | GUARD | applyHide holds off activation while a burst settles; reapply reads 3 s later
- Status when built: GUARD (added with F-4 review).
- **Given** `Hiding.swift` read as text.
- **When** the test looks at the `applyHide` and `reapply` bodies.
- **Then** `applyHide` has `burst.settling(` on a line after `case .apply`; `reapply` has `.now() + 3`. `HARNESS:` if a marker is missing.
- **Catches:** the guard line deleted, or the delay back at `.now() + 1` (trailing read held off, only the poll recovers); mutation run, fails.

#### X-10 | P1 | unit | GUARD | Every exit of readAndHide releases the read gate; it never asks the gate
- Status when built: GUARD (added with fable check B on F-7).
- **Given** `Hiding.swift` read as text.
- **When** the test looks at the `readAndHide` body.
- **Then** no `readGate.ask`; the "kept moving" guard (within its next 3 lines) calls `readDone()`; a `readDone()` follows the `inventoryChanged` post (end of the main block); no other early `return`. `HARNESS:` if a marker is missing.
- **Catches:** a `readDone()` deleted from an exit (the gate leaks, no read ever runs again, F-1 / F-4 recovery stops), or an `ask` added inside (refused retry, gate never released); mutation run, fails.

#### X-11 | P2 | unit | GUARD | The Ko-fi card anchors on our icon on whichever display shows it
- Status when built: XFAIL-S; GUARD since F-14. Needs harness H13.
- Given: our item's AX frame `me` (22 × 24) from the last read.
- When: `cardAnchored(me:screens:)` (H13) is asked for (a) `leftExt`, me at `(−200, 0)` (the left display's bar);
  (b) `notchSecondary`, me at `(3000, 458)` (behind the secondary display's notch, start 3420); (c) `single`, me at
  `(1100, 0)`; (d) `single`, me parked at `(0, 982)`; (e) me nil.
- Then: (a) true, (b) false; (c) true; (d), (e) false.
- Was: `iconWindow` (`SupportPrompt.swift:170-173`) compared x with the first screen's notch only: (a) −200 < 0 gave
  no anchor (the card just faded), (b) gave an anchor at a spot macOS does not show.
- Evidence: fable check B § F-5 (left open); review of F-5, should 1 (reuse the per-display `barVisibility`).

#### X-13 | P2 | unit | GUARD | The Ko-fi card judges our icon against the notch of the display it is on
- Status when built: GUARD (F-14).
- Given: `stacked` (a display above the primary, no notch) and `notchSecondary`; our item's AX frame `me` (22 × 24).
- When: `cardAnchored` is asked for (a) `stacked`, me `(100, −1440)` (the stacked display's bar, x left of the primary's
  notch start 860); (b) `stacked`, me `(100, 0)` (primary bar, behind its notch); (c) `notchSecondary`, me `(3500, 458)`
  (right of the secondary's notch start 3420).
- Then: (a) true, (b) false, (c) true.
- Catches: a fix that keeps the primary's notch for every display ((a) false; X-11 (a) cannot see it, its x is
  negative), drops the notch ((b) true), or never anchors on a secondary display ((c) false).

#### X-12 | P2 | unit | GUARD | The hide gate's "missing" and "list held" inputs are wired to the app's state
- Status when built: GUARD.
- Given: `Hiding.swift` read as text.
- When: the test looks at the `func applyHide` body.
- Then: the `hideStep(` call (comment stripped) passes `missing: ownMissing` and `held: assertion != nil && !burst.recent(at: ProcessInfo.processInfo.systemUptime)` (F-15), and a later line stores
  `ownMissing = gate.missing`. `HARNESS:` if `hideStep(` is not found.
- Catches: the store line deleted (a not-found own item would release and log on every 5 s poll again: about 17 000 lines
  a day while the screen is locked), or `held:` passed as a constant (K-10 / K-04 split lost in the app), or the `!burst.recent(at:` part dropped (K-12 and K-13 pass on the pure code alone).
- Evidence: fable check B § F-1 ("the wiring line has no test; a source guard is cheap").

#### X-14 | P3 | unit | GUARD | Show then hide inside one activation round trip never leaves the revealed list active
- Status when built: XFAIL-S (added round 2 B7, independent check pass B, missed item 6); GUARD since F-17.
- **Given** a hide whose allow-list equals the one held, while an activation for a reveal (show) is still in flight.
- **When** the in-flight activation completes.
- **Then** it is dropped (stale generation): the hidden list stays active.
- **Was** the unchanged-list exit of `applyHide` returned without bumping `generation`, so the late show activation landed
  and the revealed list stayed active for about 0.6 s (predates round 2). F-17: the exit runs `generation += 1`. The source check strips `//` comments and needs `generation += 1` before `return`.
- **Evidence** code read, check-r2-b missed item 6; no field data.

#### X-15 | P3 | unit | GUARD | A dropped activation with a list still held forces the next read to re-activate
- Status when built: GUARD (added round 2 B8 with F-18; independent check B7 pass B, missed item 1). Fails on be1483b.
- **Given** `Hiding.swift` as text, comments stripped (`//` tails too, as X-14).
- **When** the stale-activation branch of `applyHide`'s completion (the `guard g == generation` line up to its `return`) is read. `HARNESS:` if not found.
- **Then** after `else`, `allowed = []` comes before `return`.
- **Catches:** the belt deleted, commented out or placed after `return`: a dropped activation then leaves the bar out of step with the app until the list changes, a toggle or a screen event, if MenuBarAgent does not fall back to the older list. A pure test is not possible (needs `Lister` and the private API).
- **Evidence** check-b7-b § 1.3, § 3 item 1; fallback unverified (real-Mac M3).

## 3. Harness

Already there: `qa/` (SwiftPM package; `SHBCore` = links to the app's pure root files; tests in
`qa/Tests/SHBQATests`, `QACase.swift`), `Scripts/qa.sh` (scenario tests, then the `tests/main.swift` self-check; `full`
also compiles the whole app with `CI=1 ./build.sh`).

Rules for every extraction below (H2–H10):
- It moves a decision out of AppKit-bound code into a pure function **with no behaviour change**; the app calls the
  new function at the named place. A bug the plan marks XFAIL must still be there after the extraction: each task lists
  **today's answer** for the failing input, and the batch's first run must show that XFAIL as XFAIL, not as a pass.
- Screens and settings come in as parameters. No pure function reads `NSScreen`, `UserDefaults.standard`, the AX tree,
  LaunchServices or the clock.
- Placement: what `AX.swift` itself calls stays in `AX.swift` (the self-check command compiles it without any new
  file). Everything else goes into one new pure root file, `HideRules.swift`, linked into `qa/Sources/SHBCore`
  (`build.sh` compiles `*.swift`, so the app picks it up). `HideRules.swift` uses nothing from `main.swift`
  (`log`, `Lister`, `HotKeys`).
- Test ids are `com.example.*`; frames come from the fixture table in section 2.

| # | Piece | Replaces | Shape | Today's answer for the XFAIL input |
|---|---|---|---|---|
| H1 | Test support, `qa/Tests/SHBQATests/QASupport.swift` | — | `Bar` fake (as `tests/main.swift:7-14`); `offMain { … }`: runs the closure on a global queue and waits on an expectation (5 s, `HARNESS:` on timeout); the screen fixtures; `appSource(_ file:)` / `appSources()` reading the repo-root `*.swift` from `#filePath`, comment lines dropped | — |
| H2 | `struct BarScreen { frame: CGRect; notchMinX: CGFloat? }`, `BarScreen.current` (from `NSScreen.screens`, primary first); `onBar(_ y:, screens:)`, `fromRight(_ x:, _ y:, screens:)` in `AX.swift` | `AX.swift:69-72, 77-81`; the existing two functions forward with `BarScreen.current` | same maths, screens as a value | — (GUARD only) |
| H3 | `barSides(_ items: [(id: String, frame: CGRect)], me: CGRect, screens:) -> (right, left, parked: Set<String>)` | `Hiding.swift:144-150` | before F-5: parked if `!onBar(y)`, else right if the item's centre is nearer its display's right edge than our midX, else left (now: per display, frames on no display parked) | G-04: `com.example.stale` is in `left` |
| H4 | `allowList(own: String, visible: Set<String>, always: Set<String>, unseen: Set<String>) -> [String]` | `Hiding.swift:172, 175` | own + the three system owners + (visible − always) + unseen, sorted | — |
| H5 | `enum HideStep { skip, release, apply }`; `hideStep(disabled:, wanted:, latched:, missing:, held:, ncOpen:, own: OwnItem) -> (step: HideStep, latched: Bool, missing: Bool)` with `OwnItem { onBar, parked, notFound }`; `clickToggle(hidden:, latched:) -> (hidden: Bool, latched: Bool)` | `Hiding.swift:136-143`; `main.swift:175` | latch + missing bit, see F-1 | K-01: (not latched, notFound) → (`release`, latched); (latched, onBar) → (`skip`, latched) |
| H6 | `barVisibility(_ frames: [CGRect], screens: [BarScreen]) -> [Bool]` (frames sorted by x, largest first) | the loop at `AX.swift:53-57` | before F-5: on bar, and x ≥ the **first** screen's `notchMinX ?? 0`, and midpoint ≤ the previous frame's x (now: per display) | V-02: false, false, true. V-03: true, true, true. V-04: A false |
| H7 | `ownItemMoved(window: CGRect, lastMe: CGRect, screens:) -> Bool` (`window` = our status window's AppKit frame, `lastMe` = our AX frame of the last read) | the condition at `Hiding.swift:91` | before F-3: `abs(window.midX − lastMe.midX) > 1`, `screens` unused (now: distance from each one's own display edge; either on no display = moved) | D-02: true |
| H8 | `struct ReapplyBurst`: `mutating event() -> (release: Bool, token: Int)`, `mutating due(_ token: Int) -> Bool` (read now?) | `Hiding.swift:47-50`: `stopHiding()` when `release`; the delayed block calls `refreshHide()` when `due(token)` | was: `release` always true, `due` always true (F-4: see H8b) | D-03: 6 releases, 6 reads |
| H9 | `parseShortcut(_ s: String?) -> (key: Int, mods: Int)?`; `legacyBarShortcut(_ preset: String?) -> String` (`"key:mods"`, `""` = off) | the body of `Shortcut.init?` (`Shortcuts.swift:17-19`), which calls it; the preset table in `migrate` (`Shortcuts.swift:71-73`), which calls it | same checks, same table; `Shortcut`, `keyName` and `HotKeys` stay in `Shortcuts.swift` | — |
| H10 | `freshApps(_ ids: [String], known: [String]?) -> (known: [String], fresh: Set<String>)`; `nextSeen(_ seen:, listed:, onBar:, alive: Set<pid_t>, ownFound: Bool) -> Set<pid_t>`; `clickAction(mode:, hidden:, barUp:, anyOffBar:) -> ClickAction`; `isOffBar(visible:, bundle:, hidden:, disabled:, denied:, restricted:, always:) -> Bool`; `mayRetakeFront(done:, elapsed:, sinceInput:, regular:, windowVisible:) -> Bool` | `Hiding.swift:66-70`; `Hiding.swift:123`; `main.swift:364-371`; `main.swift:504-507`; `Settings.swift:234` | `nextSeen` today = `seen ∪ onBar`, cut to `alive`; `listed` and `ownFound` unused | N-02: {10} stays seen |

Notes for the fix phase (not harness work):
- `tests/main.swift:16-38` calls `settledRead` on the main thread. A C2 fix that hops to the main thread inside
  `settledRead` deadlocks those lines; they move behind a background call in the same change (T-02 already covers the
  rule off-main).
- A K-01 fix must keep K-02, K-03 and K-04 green, and should not write one log line per poll while the screen is locked.

| H11 | `struct ReadGate { mutating func ask() -> Bool; mutating func finished() -> Bool }` (`ask` = start a read now?; `finished` = start one follow-up now?) | `readAndHide` entry and its completion (`Hiding.swift`) | today: `ask` always true, `finished` always false | T-05: 4 reads start |
| H8b | `ReapplyBurst.event(at: TimeInterval, restricted: Bool) -> (release: Bool, token: Int)`, `due(_ token:, at:) -> Bool` | H8 | was: release always true, due always true; now (F-4) 3 s bursts, plus `settling(at:)` and `userAction()`; the call site delay is 3 s | D-06: 3 reads |

Round 2 (batch B6). Same rules as above. D-15 to D-18 need no harness (`ReapplyBurst` is already pure). T-09, T-10,
U-02, U-03 and X-12 are source guards on `appSource(…)` (H1).

| # | Piece | Replaces | Shape | Today's answer for the XFAIL input |
|---|---|---|---|---|
| H12 | `clearOfOwnIcon(_ p: CGPoint, own: CGRect?) -> Bool` in `HideRules.swift` (AppKit coordinates; `own` = our status window's frame, read on main) | nothing yet: a new decision (wired by F-10) | was a stub (`true` for every point); now not inside our window frame inset by 1 pt vertically | T-08 (a)–(c): was true |
| H13 | `cardAnchored(me: CGRect?, screens: [BarScreen]) -> Bool` in `HideRules.swift` | the condition in `iconWindow` (`SupportPrompt.swift:171-172`), which calls it with `lastMe` and `BarScreen.current` | was: `me` on a bar by `onBar(me.minY, screens:)` and `me.minX ≥ screens.first?.notchMinX ?? 0`; now `barVisibility([me], …)[0]` (F-14) | X-11 (a): false; (b): true |
| H14 | `staleCopies(me: String, resolved: String?, copies: [String]) -> [String]` in `HideRules.swift` (paths already resolved) | the `if ls != me, me.hasPrefix("/Applications/")` test and the `where` filter in `checkLocation` (`main.swift:153-154`), which loops over its result | `resolved != me && me` in `/Applications/` → `copies` minus `me`; else [] | — (GUARD) |
| H15 | `unseenBundles(_:seen:hadItem: Set<String> = [])` in `AX.swift` | its signature; the caller (`unseenNow`) passes `Lister.hadItem` since F-12 | was: `hadItem` unused; now only `com.apple.*` ids in `hadItem` join the candidates | N-04: `com.apple.example.menu` not in the result |

Notes for the round-2 fix phase (not harness work):
- PD-2 decided A: `sameSpot` takes `< 1` pt as still (`AX.swift:181`); T-03 drops its `knownBug`. `tests/main.swift` moves
  are all ≥ 180 pt, so the self-check is unaffected.
- T-08 / T-09: read `status.button?.window?.frame` on main before each hit test leaves main; skip a probe that is not
  `clearOfOwnIcon` (for `whenOverEmptyBar` that probe counts as "not bare", which is today's answer over our icon: its
  role is not `AXMenuBar`); after a hit, an element whose `pid(…) == getpid()` gets no attribute read. Drop the false
  comment at `main.swift:293`. Outcomes stay the same: over our own icon none of the three acts today either.
- T-10: `extras(screens:)`; `readAndHide` and `captureIcons` capture `BarScreen.current` on main and pass it in.
- N-04: `Lister` keeps the bundle ids of on-bar items of every read (never cleared) and passes them as `hadItem`;
  `unseenBundles` also takes a candidate whose id is `com.apple.*` and in `hadItem`, whatever its path (non-Apple apps outside /Applications are covered by `knownApps`, PD-4 A).

## 4. Product decisions

| PD | Question | Options | Recommended default (tests assert this) | Scenarios |
|----|----------|---------|------------------------------------------|-----------|
| PD-1 | Our own item is listed but parked off the bar. Retry hiding by itself? | A: no, release and wait for a click / screen change (today). B: retry on the next poll, like "not found". | A, while a list is held. Parked then means our allow-list (or macOS) is hiding us; B would release and re-hide every 5 s. With no list held nothing of ours can park us: that is a transient and retries like "not found" (if macOS itself keeps us parked, hiding stays released quietly until we are back on the bar; no warning icon) (K-01, K-10; F-8). | K-04 |
| PD-2 | How far may our item move during a read before the read is thrown away? | A: any whole point (`< 1` pt is still). B: 1 pt is still (today). | A. A 1-pt shift is a real re-layout (an item right of us changed width) and the field log shows left / right flip-flops with exactly that shift. Cost: more re-reads on a bar that keeps shifting by 1 pt; watch the "kept moving" log line after the change. **Decided: A (2026-12-13).** | T-03 |
| PD-3 | Screen-change / wake bursts: how long is one burst? | A: the existing 1 s settle, counted from the last event; release at the first event only. B: a longer window (2–3 s; field bursts are events ≤ 3 s apart). C: also delay the release. | B (amended round 1): events less than 3 s apart are one burst; one trailing read 1 s after the burst ends is not enough, so the read is due 3 s after the last event. Any event while a restriction is held still releases it (D-07). Field log: 235 of 506 short gaps are 1–3 s, which A leaves as separate cycles. Cost: after a single screen change the bar stays fully shown ~3 s instead of ~1 s. | D-04, D-05, D-06 (D-03 holds for A and B) |
| PD-4 | A process that showed an item no longer has one in the list (it removed it and may re-create it). Allow its bundle again? | A: no, a process stays "seen" until it exits (today; a re-created item of an always-hidden or left-side app is lost until restart). B: yes, but only on a read that found our own item on the bar. | A (amended round 1): one itemless read is too weak a signal (AX timeouts, items leaving for a moment: ~1 600 leave/return events in the field log, ~590 back within 15 s), so B would flash hidden apps about 17 times a day; the loss B cures has no field data. Revisit with a live probe and a several-reads rule. | N-02 |
| PD-5 | A display keeps sending screen-change events less than 3 s apart (a flaky cable or dock). How long may hiding stay held off? | A: until the events stop (today; items stay shown for as long as it flaps). B: the hold-off ends 15 s after the burst's first event, and past that point events of the same burst no longer release a held list (inside the 15 s every event still releases one, D-07). C: cap the hold-off only and keep releasing at every event (the poll activates, the next event releases: the bar flashes every few seconds while it flaps). | B (recommended default taken, 2026-12-13). The app's promise is hiding; A can leave every item shown indefinitely, C trades that for a flash every few seconds. Events less than 8 s apart form one chain; the 15 s counts from the chain's first event, so a display that flaps every few seconds is capped too; a burst after 8 s or more of quiet is timed as before (D-20). Events 8 s or more apart each start a new chain and are not capped (field: 22 such gaps, longest run 3: about 13 s shown of 32 s). The cap binds on 0 of 287 field bursts and on 2 field chains of 3-8 s gaps (16 s and 24 s; 2 in 5 weeks). Cost: a dock that takes more than 15 s to bring its displays up gets no fresh re-apply for its last change (the next poll still corrects the sides); past the cap a list activated mid-flap is kept through further events (a park of our own item within 8 s of an event releases and retries instead of latching, K-12), so a layout that changed during the flap can leave an item on the wrong side until the next click, poll correction or separate screen change. A user action mid-flap (click, shortcut, hover, Settings) starts a new burst: the next event releases and up to 15 s more hold-off follows. | D-15, D-16, D-20, K-12 (D-17 guards it; D-21 to D-23 guard the chain rule) |

## 5. Batches

Each batch = one implementer run and one local commit; `Scripts/qa.sh fast` is green after each. The implementer of
B2–B6 changes each built ID's header from `DEFERRED` to its "Status when built".

| Batch | Scenarios | Harness | Files |
|---|---|---|---|
| B1 (4) | G-01, G-02, X-01, X-02 | H1, H2 | `AX.swift`; `qa/Tests/SHBQATests/QASupport.swift`, `BarGeometryQATests.swift`, `SourceGuardQATests.swift` |
| B2 (12) | G-03, L-01, L-02, L-03, K-01, K-02, K-03, K-04, K-05, T-01, T-02, T-03 | H3, H4, H5 | new `HideRules.swift` + its link in `qa/Sources/SHBCore`; `Hiding.swift`, `main.swift` (call sites); `BarGeometryQATests.swift`, `AllowListQATests.swift`, `HideGateQATests.swift`, `SettledReadQATests.swift` |
| B3 (10) | G-04, V-01, V-02, V-03, V-04, D-01, D-02, D-03, D-04, D-05 | H6, H7, H8 | `AX.swift`, `HideRules.swift`, `Hiding.swift`; `BarGeometryQATests.swift`, `VisibilityQATests.swift`, `DisplayChangeQATests.swift` |
| B4 (9) | N-01, N-02, N-03, HK-01, HK-02, U-01, X-03, X-04, X-06 | H9, H10 | `HideRules.swift`, `Shortcuts.swift`, `Hiding.swift`, `main.swift`, `Settings.swift`; `NewAppsQATests.swift`, `ShortcutQATests.swift`, `SourceGuardQATests.swift`, `ClickQATests.swift` |
| B7 (4, round 2) | K-12, D-20, N-06, X-14 | as needed, no behaviour change | `HideGateQATests.swift`, `DisplayChangeQATests.swift`, `SourceGuardQATests.swift` |
| B6 (12, round 2) | T-08, T-09, T-10, D-15, D-16, D-17, D-18, N-04, U-02, X-05, X-11, X-12 | H12, H13, H14, H15 | `HideRules.swift`, `AX.swift`, `SupportPrompt.swift` (`iconWindow` calls `cardAnchored`), `main.swift` (`checkLocation` calls `staleCopies`); `SettledReadQATests.swift` (T-08), `SourceGuardQATests.swift` (T-09, T-10, U-02, X-12), `DisplayChangeQATests.swift` (D-15 to D-18), `NewAppsQATests.swift` (N-04), `ClickQATests.swift` (X-05, X-11) |
| Not scheduled (1) | T-04 (manual) | — | — |

Round 1 amendment (fable check A): + D-06, D-07, G-05, G-06, K-06, T-05 (batch B5); PD-3 → B, PD-4 → A; D-04 GUARD → DECISION.
Totals: 45 scenarios. Scheduled: 41 (GUARD 24, XFAIL-C 5, XFAIL-S 7, DECISION 5). Not scheduled: 4 (T-04 manual; N-04, U-02 XFAIL-S; X-05 GUARD).
Round 2 amendment (fable check B, reviews): PD-2 decided A (T-03 flips with its fix); PD-5 added (B); + T-08, T-09, T-10, D-15, D-16, D-17, D-18, X-11, X-12; N-04, U-02, X-05 built (all batch B6); T-04 check text allows one extra re-apply line per user action.
Totals (round 2): 76 scenarios. Built: 75 (all but T-04; B6 included). B6: 12 (XFAIL-S 6: T-08, T-09, T-10, N-04, U-02, X-11; DECISION 2: D-15, D-16; GUARD 4: D-17, D-18, X-05, X-12). Not scheduled: 1 (T-04 manual).
Round 2 fixes (run H): F-10 adds T-11, T-12 (GUARD); F-12 adds N-05 (GUARD). T-08, T-09, T-10 are GUARD since F-10; N-04 since F-12.
Round 2 fixes (run I): F-11 adds D-19 (GUARD); D-15, D-16 are GUARD since F-11. Totals: 81 scenarios once F-13 (U-03) and F-14 (X-13) land.
Round 2 fixes (run I, F-13): U-02 is GUARD since F-13; adds U-03 (GUARD).
Round 2 fixes (run I, F-14): X-11 is GUARD since F-14; adds X-13 (GUARD). Totals: 81 scenarios (D-19, U-03, X-13 added in run I).
Round 2 B7 (independent check pass B): + K-12 (XFAIL-S), D-20 (XFAIL-C), N-06 (GUARD), X-14 (XFAIL-S). Not built, residual risks in the round report: own-icon clearance uses the status window frame only; tidy-ups lost while Settings is front or after a "kept moving" read.
Totals (B7 built): K-12, D-20, N-06, X-14 built; 4 more scenarios built (N-06 GUARD; K-12, X-14 XFAIL-S; D-20 XFAIL-C). Not built: T-04 (manual).
B7 fixes (F-15 K-12, F-16 D-20, F-17 X-14): all three GUARD now; + D-21, D-22, D-23, K-13, K-14 (GUARD).
B8 fix (F-18): + X-15 (GUARD). Totals: 92 scenarios, 91 built (all but T-04, manual).

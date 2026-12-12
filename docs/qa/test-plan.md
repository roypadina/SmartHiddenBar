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

#### T-03 | P1 | unit | DECISION | A whole-point move of our item during the read means "re-read"
- Status when built: DECISION (PD-2; differs from today → `knownBug("T-03", "PD-2 open")`).
- **Given** a fake bar at x 3000; settle 0.1 s.
- **When** (a) the walk moves the bar by 1 pt and it stays there; (b) the walk moves it by 0.5 pt.
- **Then** (a) returns nil; (b) returns the walk (sub-point rounding is not a move). (b) sits outside `knownBug`.
- **Today** (a) returns the walk: `sameSpot` accepts `≤ 1` (`AX.swift:150`).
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
  `re-applying` line per burst once D-03 is fixed.
- **Also check** the log has no `own item not found, released` line while the screen is unlocked and in use, and that
  `hide: active` / own-item-not-found pairs (activation, then not found, then activation again) occur at most once per 5 s.
- **Evidence** C2 (crash inside a 4-event burst) and C4.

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

#### N-04 | P2 | unit | DEFERRED | An Apple menu extra that relaunches while hiding is allowed again
- Status when built: XFAIL-S. Not scheduled (forensics P3; documented limitation at `AX.swift:94`).
- **Given** running `com.apple.example.menu` from `/System/Applications/…`, pid not seen.
- **When** `unseenBundles` runs.
- **Then** its id is in the result.
- **Today** only `/Applications/` or nil paths are candidates (`AX.swift:106`), and `knownApps` skips `com.apple.*`
  (`Hiding.swift:66`). No loss seen in the field log.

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

#### U-02 | P2 | unit | DEFERRED | A re-hide that leaves the allow-list unchanged still counts as a tidy-up
- Status when built: XFAIL-S. Not scheduled (forensics P3; needs the `Tidy` steps pulled out of `Lister`).
- **Given** always-hidden apps keep a restriction while shown; the user reveals, uses an item and re-hides; the new
  allow-list equals the one already held.
- **Then** one tidy-up is counted.
- **Today** `applyHide` returns early (`Hiding.swift:186`) and `tidyHidden()` runs only in a new activation's
  completion (`Hiding.swift:209`).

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

#### X-05 | P2 | unit | DEFERRED | A copy that LaunchServices does not resolve to refuses to run; a stale duplicate is unregistered first
- Status when built: GUARD. Not scheduled (needs `lsregister` and the alert behind a seam; `main.swift:143-171`).
- **Given** running path P, LaunchServices answer L.
- **Then** L = P → run; L ≠ P and P inside `/Applications/` → unregister the other copies, look again; still ≠ → alert + exit.
- **Evidence** fixed in 1.1.3.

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

## 4. Product decisions

| PD | Question | Options | Recommended default (tests assert this) | Scenarios |
|----|----------|---------|------------------------------------------|-----------|
| PD-1 | Our own item is listed but parked off the bar. Retry hiding by itself? | A: no, release and wait for a click / screen change (today). B: retry on the next poll, like "not found". | A, while a list is held. Parked then means our allow-list (or macOS) is hiding us; B would release and re-hide every 5 s. With no list held nothing of ours can park us: that is a transient and retries like "not found" (if macOS itself keeps us parked, hiding stays released quietly until we are back on the bar; no warning icon) (K-01, K-10; F-8). | K-04 |
| PD-2 | How far may our item move during a read before the read is thrown away? | A: any whole point (`< 1` pt is still). B: 1 pt is still (today). | A. A 1-pt shift is a real re-layout (an item right of us changed width) and the field log shows left / right flip-flops with exactly that shift. Cost: more re-reads on a bar that keeps shifting by 1 pt; watch the "kept moving" log line after the change. | T-03 |
| PD-3 | Screen-change / wake bursts: how long is one burst? | A: the existing 1 s settle, counted from the last event; release at the first event only. B: a longer window (2–3 s; field bursts are events ≤ 3 s apart). C: also delay the release. | B (amended round 1): events less than 3 s apart are one burst; one trailing read 1 s after the burst ends is not enough, so the read is due 3 s after the last event. Any event while a restriction is held still releases it (D-07). Field log: 235 of 506 short gaps are 1–3 s, which A leaves as separate cycles. Cost: after a single screen change the bar stays fully shown ~3 s instead of ~1 s. | D-04, D-05, D-06 (D-03 holds for A and B) |
| PD-4 | A process that showed an item no longer has one in the list (it removed it and may re-create it). Allow its bundle again? | A: no, a process stays "seen" until it exits (today; a re-created item of an always-hidden or left-side app is lost until restart). B: yes, but only on a read that found our own item on the bar. | A (amended round 1): one itemless read is too weak a signal (AX timeouts, items leaving for a moment: ~1 600 leave/return events in the field log, ~590 back within 15 s), so B would flash hidden apps about 17 times a day; the loss B cures has no field data. Revisit with a live probe and a several-reads rule. | N-02 |

## 5. Batches

Each batch = one implementer run and one local commit; `Scripts/qa.sh fast` is green after each. The implementer of
B2–B4 changes each built ID's header from `DEFERRED` to its "Status when built".

| Batch | Scenarios | Harness | Files |
|---|---|---|---|
| B1 (4) | G-01, G-02, X-01, X-02 | H1, H2 | `AX.swift`; `qa/Tests/SHBQATests/QASupport.swift`, `BarGeometryQATests.swift`, `SourceGuardQATests.swift` |
| B2 (12) | G-03, L-01, L-02, L-03, K-01, K-02, K-03, K-04, K-05, T-01, T-02, T-03 | H3, H4, H5 | new `HideRules.swift` + its link in `qa/Sources/SHBCore`; `Hiding.swift`, `main.swift` (call sites); `BarGeometryQATests.swift`, `AllowListQATests.swift`, `HideGateQATests.swift`, `SettledReadQATests.swift` |
| B3 (10) | G-04, V-01, V-02, V-03, V-04, D-01, D-02, D-03, D-04, D-05 | H6, H7, H8 | `AX.swift`, `HideRules.swift`, `Hiding.swift`; `BarGeometryQATests.swift`, `VisibilityQATests.swift`, `DisplayChangeQATests.swift` |
| B4 (9) | N-01, N-02, N-03, HK-01, HK-02, U-01, X-03, X-04, X-06 | H9, H10 | `HideRules.swift`, `Shortcuts.swift`, `Hiding.swift`, `main.swift`, `Settings.swift`; `NewAppsQATests.swift`, `ShortcutQATests.swift`, `SourceGuardQATests.swift`, `ClickQATests.swift` |
| Not scheduled (4) | T-04 (manual), N-04, U-02, X-05 | — | — |

Round 1 amendment (fable check A): + D-06, D-07, G-05, G-06, K-06, T-05 (batch B5); PD-3 → B, PD-4 → A; D-04 GUARD → DECISION.
Totals: 45 scenarios. Scheduled: 41 (GUARD 24, XFAIL-C 5, XFAIL-S 7, DECISION 5). Not scheduled: 4 (T-04 manual; N-04, U-02 XFAIL-S; X-05 GUARD).

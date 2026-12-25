# Handoff — Agent Huddle

> Task log. EVERY commit must add an entry to this file (team rule #1; the pre-commit hook enforces it). Add entries — never rewrite old ones.
> New agents: read this top-to-bottom, plus MEMORY.md, before touching code. Current state = the newest entry.
> Order: newest entry first, directly under "## Log".

## Project overview
- **Goal:** A native macOS corner widget named Agent Huddle that shows Johnny's Hermes dev team (PMs and all team members, running on the VPS), what each is doing and how far, and lets him answer questions and allow/deny in place. Looks and behaves like his reference video.
- **Stack:** Swift 5 / SwiftUI + AppKit (macOS 14+), generated Xcode project, Core as a Swift package tested on Linux; a read-only Hermes dashboard plugin (Python/FastAPI) on the VPS as the team feed.
- **How to run / test:** MEMORY.md → "Environment & how-to" (agents); RUN_LOCAL.md (Johnny's Mac)

## Log

## 2026-12-25 18:09 — wire lane — DONE: r3-wire.md complete, Mac CI green
- What changed: nothing further; this entry closes out `briefs/r3-wire.md`. Mac CI run
  51826755675 on `8a1073d` is green: build (`TEST BUILD SUCCEEDED`), test (`Executed 226 tests,
  with 0 failures`), server plugin (42 passed), headless app launch (8s), snapshots (13 PNGs).
  Arithmetic: 217 (prior wire total, itself 205 base + 12 r2 additions) + 9 r3 additions = 226 —
  2 `AgentCopy` field-survival tests, 3 sign-in-tracking/signed-out-halts `HuddleStoreTests`, 1
  onChange-before-first-feed test, 3 `NotifierTests` (queue/refuse/withdraw). All 7
  `r3-wire.md` items done (see the five entries below for the item-by-item detail and exact SHAs):
  item 1 (THE BLOCKER — sign-in-in-progress tracking replaces the wrong `linkState != .connecting`
  guard; a signed-out poll now halts timer+prompt watcher+clears `promptProblem`; `setPanelOpen`
  respects the halt; `signInAction` only rebuilds services on actual success), item 2 (`onChange`
  merges over the last RAW feed, never `self.feed`), items 3/4 (shared `AgentCopy` — `sessionId`
  and the feed's own `updatedAt` both survive), item 5 (`Notifier` queues while permission is
  pending), item 6 (class comment restored), item 7 (confirmed `AgentHuddleApp.swift:141`).
  Self-caught along the way (not brief items, but real): an out-of-footprint pbxproj regen (fixed
  by folding `AgentCopy` into an already-registered file, posted a `gotcha`) and a Task-scheduling
  test flake in `NotifierTests` (same class of issue as r2's flake, same fix: `async` + a short
  `Task.sleep`).
- Current state: pushed, CI green, posted `done` to the swarm board (`done.wire.180909`). Ready
  for the PM to merge. Noted, out of scope: `look`'s 17:59:42 contract for
  `RequestRules.allowBlockedByUnseenCommand`/`allowBlockedHintText` + a `HuddleStore.
  expandedCommandIds`/`setCommandExpanded` seam is explicitly "at the merge" — left for the PM's
  integration pass, not this brief.
- Next steps: none for this lane; PM merges `harness/20261225-152257-7eb7/wire` at `8a1073d`.
- Blockers: none.

## 2026-12-25 18:08 — wire lane — r3 step 6: fixed a Task-scheduling flake in NotifierTests
- What changed: first Mac CI dispatch of the footprint fix (run 51826483757 on `9a919c5`) failed
  one assertion: `testSecondNotificationQueuesWhileTheFirstGrantIsStillPendingThenBothPostOnGrant`
  saw `[]` instead of `["r1", "r2"]`. Same root cause as the earlier `HuddleStoreTests` flake
  (step 4 of r2's gates pass) — `Notifier.post`'s flush runs inside `Task { @MainActor in ... }`,
  which is NEVER synchronous even when called from the MainActor already; the fake center's
  `authorizationCompletion` closure is called directly from the (synchronous) test body, so the
  flush `Task` hadn't been scheduled yet by the time the assertion ran. Made all three
  `NotifierTests` methods `async` and added a 50ms `Task.sleep` after triggering
  `authorizationCompletion`, so the already-started flush `Task` gets a turn first.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 191/191 (unaffected, Linux doesn't
  compile this file's Mac-only body). Re-dispatching Mac CI on this fix next.
- Next steps: push, dispatch CI, confirm green + test-count arithmetic, post `done`.
- Blockers: none.

## 2026-12-25 18:06 — wire lane — r3 step 5: footprint fix — moved AgentCopy, reverted pbxproj
- What changed: `harness verify wire` flagged the earlier `AgentCopy.swift`-as-its-own-file
  approach as OUT OF FOOTPRINT — regenerating `Agent Huddle.xcodeproj/project.pbxproj` to register
  the new file touched a path outside this lane's claimed footprint (`harness brief wire` lists
  exactly which files/dirs are claimed; the generated Xcode project isn't one of them for any
  lane — it's reconciled centrally, not per-lane). Fix: moved `AgentCopy`'s definition into
  `Core/Store/AnswerOutcome.swift` (already registered, already in-footprint, already the file
  that calls it most) instead of its own file; deleted `Core/Store/AgentCopy.swift`; reverted the
  pbxproj to its state at `7774197` (the commit before this round started touched it) via `git
  checkout 7774197 -- "Agent Huddle.xcodeproj/project.pbxproj"`. Posted a `gotcha` to the board so
  the other lanes don't hit the same trap.
- Current state: `python3 Tools/gen_xcodeproj.py` against the reverted file tree now produces
  BYTE-IDENTICAL output to the reverted pbxproj (`git diff --exit-code`: no drift, 62 app files —
  matches the pre-this-round count). `swiftc -parse` clean. `bash Tools/test.sh` 191/191
  (unchanged — same tests, just relocated). All 7 `r3-wire.md` items done, footprint-clean.
- Next steps: `harness verify wire` again, push, dispatch Mac CI, confirm green + test-count
  arithmetic, post `done`.
- Blockers: none (self-resolved before it became one).

## 2026-12-25 18:03 — wire lane — r3 step 4: item 5 (Notifier queues) + item 7 (confirmed)
- What changed (`briefs/r3-wire.md` item 5): `App/Shell/Notifier.swift`'s `askedPermission: Bool`
  replaced with `PermissionState { unknown, asking, granted, denied }` + `pendingNotifications:
  [UNNotificationRequest]`. The bug: `askedPermission` flipped true the instant the FIRST `post`
  called `requestAuthorization` — a SECOND request arriving while that OS dialog was still open
  saw "already asked" and posted immediately via `center.add`, racing (and normally losing to) the
  still-pending real grant, so it was silently dropped. Now `.unknown`/`.asking` both queue;
  `.granted` posts straight away; `.denied` never posts again this session; the first call's
  `requestAuthorization` completion flips the state and flushes the WHOLE queue (posts all if
  granted, none if refused). `removeAnswered` also prunes `pendingNotifications` for any id it
  withdraws — a request answered while its notification was still queued must never post once the
  grant finally arrives. New Mac-only `NotifierTests` (appended to `AttentionRulesTests.swift`,
  same `#if canImport(HuddleCore)` split as `HuddleStoreTests`): a `FakeNotificationCenter` holds
  the authorization completion instead of calling it, so a test controls exactly when the "grant"
  arrives — no real `UNUserNotificationCenter`, no sound, no system prompt, every `HuddleStore` on
  `AppSettings.throwawaySuite()` (never `.standard`). 3 tests: second notification queues then
  both post on grant; nothing ever posts once refused (including a third notification after the
  refusal); `removeAnswered` drops a queued one before its grant arrives.
  Item 7: confirmed — `App/AgentHuddleApp.swift:141`, `store.start()`, called unconditionally in
  `applicationDidFinishLaunching` (after the `HUDDLE_SNAPSHOT_DIR`/`HUDDLE_CI_HEADLESS` early
  returns) right after `updateButton()`; `HuddleStore.start()` itself no-ops unless `feedSource !=
  nil`, so with a saved URL (a real `feedSource` from `buildServices()`) this line genuinely
  begins polling at launch. No code change needed for item 7.
- Current state: `swiftc -parse` clean on `Notifier.swift`/`AttentionRulesTests.swift`. `bash
  Tools/test.sh` 191/191 (unchanged — the 3 new tests are Mac-only). `python3
  Tools/gen_xcodeproj.py` + `git diff --exit-code` on the pbxproj: no drift (no new files this
  step). All 7 `r3-wire.md` items now done.
- Next steps: `harness verify wire`, push, dispatch Mac CI, confirm green with the test-count
  arithmetic, post `done` on the board.
- Blockers: none.

## 2026-12-25 18:01 — wire lane — r3 step 3: item 2 — merge over the last RAW feed, not self.feed
- What changed (`briefs/r3-wire.md` item 2): new `lastRawFeed: HuddleFeed?` — the server's raw
  feed from the most recent successful poll, never anything already merged with prompts.
  `applyNewFeed` now stores it before merging; `attachPromptWatcher`'s `onChange` merges
  `lastPrompts` over `lastRawFeed` instead of `self.feed` (the bug: `self.feed` already carries
  whatever a PREVIOUS merge placed on it, and `PromptRules.merging` leaves an agent absent from
  the `prompts` dictionary untouched rather than explicitly clearing it — a request answered in
  Slack would keep its stale Allow/Deny card forever, since merging over the already-merged
  `self.feed` can never remove something `self.feed` itself still carries). Corrected the wrong
  doc comment (claimed `onChange` merges "over the currently displayed feed"). Before the first
  feed ever arrives (`lastRawFeed` nil), `onChange` only remembers the prompts, same as the brief
  asks. Reset `lastRawFeed = nil` in `configure` alongside `lastPrompts`/`promptProblem`.
  `PromptRules.merging` is still this worktree's stub (prompts' real merge lives on their own
  branch, not yet integrated here per the brief), so the actual "a stale prompt clears" behaviour
  isn't demonstrable yet — added `testOnChangeBeforeAnyPollOnlyStoresThePromptsAndNeverTouchesThe
  Feed` (what IS testable here) plus a code comment spelling out the exact 3-step test to add once
  the real merge lands (poll with empty raw requests -> onChange attaches a prompt -> poll AGAIN
  with the same empty raw shape, no new onChange -> assert the prompt is gone), for the PM's
  integration pass.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 191/191 (unchanged — new coverage is
  one Mac-only `HuddleStoreTests` case). Items 5, 7 of `r3-wire.md` still open.
- Next steps: item 5 (`Notifier` queues notifications while permission is being asked), item 7
  (confirm + cite), then harness verify + Mac CI. Noted but out of scope for this brief: `look`
  posted a new contract (17:59:42) for `RequestRules.allowBlockedByUnseenCommand`/
  `allowBlockedHintText` + a `HuddleStore.expandedCommandIds`/`setCommandExpanded` seam, explicitly
  "at the merge" (the PM's integration pass) — not an item in `r3-wire.md`, left for then.
- Blockers: none.

## 2026-12-25 18:00 — wire lane — r3 step 2: item 1 (THE BLOCKER) — sign-in tracking
- What changed (`briefs/r3-wire.md` item 1): `HuddleStore` gains `signInAttempts` (a COUNT, not a
  bool — a cancelled attempt's cleanup running after a newer one began must not clear the newer
  one's state) + `isSigningIn`/`beginSignIn()`/`endSignIn()`. `poll()`'s catch now guards on
  `isSigningIn` instead of the r2 fix's `linkState != .connecting` (board contract, queen 17:51:
  `.connecting` does NOT mean a sign-in is running — it also covers first load, a URL save, or a
  demo switch; the old guard therefore never fired on launch-without-a-session, sign-out, or a
  cancelled/failed sign-in, since `resetFeedForCurrentConnection`/`configure` already set
  `.connecting` before that first poll ever ran). A real signed-out result now also halts: `stop()`
  (timer + in-flight poll task), `promptWatcher?.stop()`, `promptProblem = nil` — nothing to poll
  without a session, and a later poll would just overwrite the sign-in error with more noise.
  `setPanelOpen` no longer resumes the timer while `linkState == .signedOut` (opening/focusing the
  panel must not silently restart dead polling); `configure` (sign-in success) and `refreshNow`
  (Retry) still work since neither goes through that guard. `AgentHuddleApp.swift`'s
  `signInAction` wraps `sessionController.signIn()` with `beginSignIn`/`endSignIn`, and only calls
  `connectionChanged()` when `store.linkState == .live` afterward (was unconditional — wiped a
  failed/cancelled sign-in's error sentence the instant `signIn()` returned, since
  `onStateChange(.live)` is the one state `signIn()` reports synchronously on success, before
  returning, so reading `linkState` right after `await` is a reliable success signal).
- Current state: `swiftc -parse` clean on `HuddleStore.swift`/`AgentHuddleApp.swift`/
  `StoreRulesTests.swift`. `bash Tools/test.sh` 191/191 (unchanged — the new coverage is 3
  Mac-only `HuddleStoreTests`: halts polling + stops the prompt watcher + Retry resumes;
  signed-out never overrides an actually-running sign-in; `endSignIn` is a count). Items 2, 5, 7
  still open.
- Next steps: item 2 (keep the last raw feed from the server; merge `onChange` and polls over
  that, not over `self.feed`), item 5 (`Notifier` queues while permission is being asked), item 7
  (confirm + cite `store.start()`'s exact call site), then harness verify + Mac CI.
- Blockers: none.

## 2026-12-25 17:58 — wire lane — r3 step 1: items 3, 4, 6 (shared AgentCopy, class-comment placement)
- What changed (PM review of `02b451b`, `briefs/r3-wire.md`): item 6 — the `PromptWatching`
  protocol's doc comment had merged into `HuddleStore`'s own class comment (no blank line between
  them in `02b451b`, so both attached to `PromptWatching`, leaving `HuddleStore` undocumented);
  reordered so `PromptWatching`+its comment come first, then `HuddleStore`'s original comment
  sits directly above the class again. Items 3/4 — new `Core/Store/AgentCopy.swift`:
  `AgentCopy.withRemainingRequests(_:removing:)`, one shared copy both
  `AnsweredRequestFilter.removingAnswered` and `HuddleStore.removeRequestFromFeed` now call
  instead of each hand-rebuilding a `HuddleAgent` with its own field list — both had silently
  dropped `sessionId` (item 3: detaches the agent from the prompt watcher's attachment point) and
  `removeRequestFromFeed` additionally stamped `updatedAt` with the Mac's own clock instead of the
  feed's own (item 4 — dismissals compare against the feed's clock, defect 13). Regenerated
  `Agent Huddle.xcodeproj/project.pbxproj` (`python3 Tools/gen_xcodeproj.py`, 63 app files, was 62)
  since this added a new file.
- Current state: `swiftc -parse` clean on all three touched Swift files. `bash Tools/test.sh`
  191/191 (+2 new: `testWithRemainingRequestsCarriesEveryOtherFieldForward` — full-field agent,
  asserts every field but `requests`/`state` survives; `testWithRemainingRequestsReturnsTheSame
  AgentWhenNothingMatches`). Items 1, 2, 5, 7 of `r3-wire.md` still open.
- Next steps: item 1 (the blocker — sign-in-in-progress tracking + poll's signed-out halt), then
  item 2 (keep the last raw feed, merge `onChange`/polls over that), item 5 (`Notifier` queues
  while permission is being asked), item 7 (confirm + cite `store.start()`'s call site), then
  harness verify + Mac CI.
- Blockers: none.

## 2026-12-25 17:48 — wire lane — DONE: Mac CI green, brief complete
- What changed: nothing further; this entry closes out the brief
  (`/opt/data/projects/agent-huddle-work/briefs/r2-wire-full.md`), all 10 items landed across
  SHAs `1af1d5b`, `a8cca53`, `2d160c4`, `dcd8f88` (see the three entries below for the
  item-by-item detail). Mac CI run 51824181147 on `dcd8f88` is green: build (`TEST BUILD
  SUCCEEDED`), test (`Executed 217 tests, with 0 failures`), server plugin (42 passed), headless
  app launch (8s, no crash), snapshots (13 PNGs rendered). Arithmetic: base 205 (the merged tree
  before this lane's test additions) + 12 wire additions = 217 — 1 in `AttentionRulesTests`
  (a short-question notification-body case), 5 in `StoreRulesTests` (`canDeny` vs. a question +
  4 `LinkStateErrorRules` cases), 6 new `HuddleStoreTests` (Mac-only, item 10). Confirmed the
  store tests use fakes only: `FakeFeedSource`/`FakeResponder`/`FakePromptWatcher` are in-memory,
  no `URLSession`/`NSSound`/`UNUserNotificationCenter` anywhere in the file; every `HuddleStore`
  in the new tests is constructed on `AppSettings(suite: AppSettings.throwawaySuite())` (grepped —
  the only `AppSettings(` construction in the file), never `.standard`, so none of them touch the
  owner's real `UserDefaults`, play a sound, or pop a system notification prompt.
- Current state: pushed, CI green, posted `done` to the swarm board
  (`done.wire.174856`). Ready for the PM to merge.
- Next steps: none for this lane; PM merges `harness/20261225-152257-7eb7/wire` at `dcd8f88`.
- Blockers: none.

## 2026-12-25 17:47 — wire lane — step 4: fixed a flaky test found by the first real Mac CI compile
- What changed: dispatched Mac CI (run 51823939321) on `2d160c4` — the first real compile of all
  of wire's App/UI changes plus `HuddleStoreTests`. Build green (`TEST BUILD SUCCEEDED`); Test
  failed exactly one assertion: `testHandleKeyIgnoredForEveryKeyWhileAnAnswerIsSending` saw
  `responder.calls.count == 0`, not `1`. Not a real bug — `respond()` sets `.sending`
  synchronously (what the key-guards correctly rely on, and did pass), but it only actually calls
  `responder.respond(to:with:)` once the `Task` it starts gets scheduled by the cooperative
  thread pool; the test asserted the call count immediately after the four `handleKey` calls with
  no `await` in between, racing that scheduling. Added a 30ms `Task.sleep` before that one
  assertion so the already-started `Task` gets a turn first.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 189/189 (Linux, unaffected — this
  bug only showed up on the real Mac XCTest run, never on Linux, since `HuddleStoreTests` doesn't
  compile there). Re-dispatching Mac CI on this fix next.
- Next steps: push, dispatch CI again, confirm green with the matching test count arithmetic
  (base 205 + wire's additions), post `done` on the board.
- Blockers: none.

## 2026-12-25 17:44 — wire lane — step 3: item 10 polish (realSettings helper), verified on Linux
- What changed: polish pass on the `HuddleStoreTests` section PM committed as `e2461e9` (wip,
  unverified) — added a `realSettings()` helper (throwaway `UserDefaults` suite +
  `dashboardURL` set) and switched every test that hands `HuddleStore` a real fake `FeedSource`
  to use it, instead of a bare throwaway-suite settings with no URL. Without a saved URL,
  `resetFeedForCurrentConnection` puts the store in `.demo` regardless of which `feedSource` it
  was given (the empty-URL branch in that function doesn't look at `feedSource` at all) — every
  assertion still happened to hold either way (a successful fetch overwrites `.demo` -> `.live`
  before any assertion ran), but `realSettings()` matches what `AppDelegate.buildServices()`
  actually requires before it builds a real `FeedSource`, so the tests exercise the same
  precondition production code does. All six `HuddleStoreTests` still use only the throwaway
  `UserDefaults` suite (`AppSettings.throwawaySuite()`, a fresh random suite name, never
  `.standard`) — none of them, nor `FakeFeedSource`/`FakeResponder`/`FakePromptWatcher`, touch a
  real network, `NSSound`, `UNUserNotificationCenter`, or the owner's real `UserDefaults`.
- Current state: `swiftc -parse` clean on `StoreRulesTests.swift`. `bash Tools/test.sh` 189/189
  (Linux `HuddleCore` package; the new `HuddleStoreTests` class is inside the `#else` branch and
  only compiles under Xcode on the Mac — this is still its first real compile). `harness verify
  wire` next, then pushing to dispatch Mac CI for the actual build+test of these files.
- Next steps: `harness verify wire`, push, confirm Mac CI green, post `done` on the board.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane wire after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: HuddleStoreTests added to StoreRulesTests.swift, never compiled on the Mac.
- Current state: not mergeable.
- Next steps: the lane finishes its brief and runs the gates.
- Blockers: none, the budget is raised.

## 2026-12-25 15:40 — wire lane — step 2: real services, prompts wiring, remaining defects (1,2,4,5,6,7,9)
- What changed (`briefs/r2-wire-full.md`): `App/AgentHuddleApp.swift`'s `buildServices()` now
  returns `(FeedSource?, RequestResponder?, PromptWatching?)` and builds the REAL
  `AnswerSocket(baseURL:tokenProvider:)` (item 1 — was the never-sending no-arg stub),
  `FeedClient(refreshedTokenProvider: sessionController.refreshedAccessToken, tokenProvider:
  sessionController.validAccessToken)`, and one `PromptWatcher(baseURL:tokenProvider:)` per
  connection (item 2). `App/HuddleStore.swift`: new `PromptWatching` protocol +
  `extension PromptWatcher: PromptWatching {}` (a structural seam onto the prompts lane's frozen
  concrete class, same trick as `SessionControllerError: SignedOutError`, so a fake can stand in
  for tests without touching that lane's file); `configure`/`init` take a `promptWatcher` param;
  `attachPromptWatcher` stops the old one and wires `onChange` (re-merges `PromptRules.merging`
  over the CURRENTLY DISPLAYED feed through the same `applyMergedFeed` pipeline a poll uses, so a
  prompt shows at once and — because the next poll's merge diffs against that same already-merged
  `feed` — never fires `onNewRequest` twice) and `onProblem` (new `@Published promptProblem`,
  item 2's one visible line that never hides the list). `applyNewFeed`/`applyMergedFeed` split:
  the poll path merges prompts BEFORE `FeedDiff` and calls `promptWatcher.watch(sessionIds:
  PromptRules.sessionIds(in:))` after every feed (item 2); the shared tail (defect-4 filtering,
  diff, per-item callbacks) now also fires a new `onPollEvents(newRequestCount:finishedAgentCount:)`
  exactly once per call (item 6 — a sound decision must happen once per poll, not once per event).
  `poll()`'s catch now calls `LinkStateErrorRules.isSignedOut` (step 1's new pure function,
  item 3) and skips the `.signedOut` overwrite while `linkState == .connecting` (item 4: a poll
  racing a sign-in attempt must not stomp `.connecting`). `respond`'s `.alreadyResolved` branch
  now calls a new `applyAlreadyAnsweredOutcome` — shown 2s then removed like a sent answer, its id
  remembered the same way (item 5: it used to sit on the card forever, uncleared).
  `App/Shell/Notifier.swift`: first notification waited for the real `requestAuthorization`
  grant before posting (step 1 shipped the 80-char/ellipsis half of item 7; this is the race
  half). `UI/HuddleRoot.swift`: removed the per-event `Sound.playAttention()` calls from
  `AppDelegate.showAttention`/`handleFinished`, replaced with one `store.onPollEvents` closure
  using `AttentionRules.soundToPlay` + `Sound.playAttention()`/`playFinished()` (item 6 — a
  finished agent used to incorrectly replay the "needs you" sound via `handleFinished`, never
  `playFinished()`); added `promptProblemLine` (item 2's visible line) and scroll-position-aware
  fade (`ScrollBottomKey` preference, item 9 — the fade used to show even once Johnny had
  scrolled all the way to the bottom, since it only ever checked total content height).
- Current state: `bash Tools/test.sh` 189/189 (unchanged this commit — these are App/UI files,
  Mac-only, not part of the Linux `HuddleCore` package; `swiftc -parse` clean on all four touched
  files: `HuddleStore.swift`, `AgentHuddleApp.swift`, `HuddleRoot.swift`, `Notifier.swift`).
  `bash Tools/test-server.sh` unaffected (3/3, not re-run this commit — no server file touched).
  Item 10 (Mac-only `HuddleStore` tests with fakes) is next, then CI.
- Next steps: add Mac-only `HuddleStoreTests` (fakes for `FeedSource`/`RequestResponder`/
  `PromptWatching`) to `StoreRulesTests.swift`, re-run Linux gates, push, dispatch Mac CI.
- Blockers: none.

## 2026-12-25 15:33 — wire lane — step 1: AllowDenyRules/LinkStateErrorRules/notification truncation
- What changed (items 3, 7, 8 of `briefs/r2-wire-full.md`): `Core/Store/AnswerOutcome.swift`'s
  `AllowDenyRules.canAllow`/`canDeny` now delegate to `RequestRules.showsAllowButton`/
  `showsDenyButton` (requests lane's frozen signatures) instead of keeping their own copy —
  `canDeny`'s copy was missing the `kind == .permission` check, so the `D` key could deny a
  QUESTION whose `choices` happened to include the literal string `"deny"` (item 8).
  `Core/Store/PollingRules.swift`: new `LinkStateErrorRules.isSignedOut(_:)` — `is
  SignedOutError` alone never matched a feed error (`FeedClientError` deliberately doesn't
  conform, per that file's own doc comment), so this matches `FeedClientError.signedOut`
  directly too (board contract: until lane `auth` lands `FeedClientError.isSignedOut`). Not yet
  wired into `HuddleStore.poll()` — next commit. `Core/Rules/AttentionRules.swift`:
  `notificationBody` now caps a QUESTION's text at 80 characters too (it used to show in full,
  unbounded) and cut text always ends with "…" (item 7) — renamed `truncatedCommand` to
  `truncated` since it now applies to both branches (no other file called the old name).
  `App/Shell/Notifier.swift`'s "ask after grant" half of item 7 is still open — next commit.
  Tests: `AttentionRulesTests.swift` rewritten for the new truncation (ellipsis, question also
  capped); `StoreRulesTests.swift` +5 (`canDeny` vs. a question, 4 `LinkStateErrorRules` cases).
- Current state: `bash Tools/test.sh` 189/189 (was 184 pre-this-commit — the repo's Linux-visible
  baseline in this freshly-cut worktree; Mac-only sections add more on CI). `bash
  Tools/test-server.sh` not yet re-run this commit (untouched by these files). Remaining brief
  items (1 real services, 2 prompts wiring, 4 connecting-not-signed-out guard, 5 already-answered
  2s hold, 6 one-sound-per-poll, 7's Notifier half, 9 fade-at-scroll-bottom, 10 Mac HuddleStore
  tests) are next, in `HuddleStore.swift`/`AgentHuddleApp.swift`/`Notifier.swift`/`HuddleRoot.swift`.
- Next steps: wire real services + prompts into `HuddleStore`/`AgentHuddleApp`, fix `Notifier`'s
  grant race, fix the scroll-aware fade, add Mac-only `HuddleStore` tests, then CI.
- Blockers: none.

## 2026-12-25 15:35 — PM (Johnny5), after merging the nine lanes
- What changed: run 20261225-144714-21a1 merged and pushed (`e8ca56f`). Its harness test gate stayed red only because `build` cannot run on Linux; the Mac build of the same commit is green (run 51805901085). Now pinned for the next run: `HuddleAgent.session_id`, stubs `PromptRules`/`PromptWatcher`, `SessionController.refreshedAccessToken()`, `FeedClient(refreshedTokenProvider:)`.
- Current state: the demo team works. Live mode does not yet: answers use the unwired `AnswerSocket()`, the demo switch in Settings writes a key nobody reads, prompts never reach the app, and the feed's redaction misses JSON-style secrets. The feed plugin is NOT installed on the VPS and must not be until that is fixed.
- Next steps: second harness run, lanes `server`, `prompts`, `auth`, `wire`, `look`.
- Blockers: none.

## 2026-12-25 15:05 — server lane, real feed reader
- What changed: `Server/huddle/dashboard/feed_core.py` (NEW, pure/injectable-root functions) +
  `plugin_api.py` now calls it instead of the stub. Reads, read-only: `state.db`'s
  `async_delegations`/`sessions`/`messages` (same file `founder-os` already reads), delegation
  `manifest.json` + `task-N.log` tails under `cache/delegation/live/`, and `registry.md`'s
  channel index (the arrow-line block, which — unlike my first assumption — sits under its own
  `## ` header like every project section; fixed before the first real-data run). Builds groups
  (by registry project, else the channel name from `sessions.json`, else "Other"), one PM row
  per group (from the dispatching session's own `PROGRESS:` line) and one row per delegation
  task (role from goal text, title from a `` `lane `id`` `` backtick or a path-stripped headline,
  state from manifest status + a 30-min staleness check, last-12 tool-call steps and a redacted
  terminal snapshot tailed from the log, never the whole file). `requests` is always `[]` —
  `Server/huddle/README.md` documents, with file:line citations, why no supported cross-process
  read of the gateway's open prompts exists (dashboard and gateway are separate OS processes;
  the one durable copy, `state_meta`'s prompt ledger, is explicitly documented as not a plugin
  query surface, so it is not read either). Redaction (`feed_core.redact`) runs before any
  truncation, covering tokens/AWS keys/JWT/Bearer/key=/password=/credential URLs/private-key
  blocks/env vars named *KEY*|*TOKEN*|*SECRET*|*PASSWORD*.
- Current state: `bash Tools/test-server.sh` 42/42 (was 3/3): fixture tests for every pure
  function plus one real, read-only call of `feed_core.build_feed()` against this box's actual
  `/opt/data` (found 4 real groups in ~50ms) and a 200-synthetic-delegation timing test (well
  under the 200ms budget). `test_plugin_api.py` now monkeypatches `feed_core.build_feed` for its
  two deterministic-shape tests and keeps one smoke test hitting the real route directly.
- Next steps: none planned by this lane; the PM wires the route's auth/mount after merge.
- Blockers: none.
## 2026-12-25 — lane `detail` — header/checklist/terminal to the brief
- What changed (files owned by `detail` only): `Core/Presentation/DetailText.swift` gained
  `visibleSteps(_:limit:)` — a pure, tested window function that keeps the running step (and its
  surroundings) on screen instead of silently truncating a long checklist, falling back to the
  last `limit` steps when nothing is running; `hiddenEarlierLabel(_:)` for the "N earlier" row;
  `commandLine(_:)`/`outputLines(_:limit:)` replacing the old single-string `terminalLines` so the
  Terminal panel can show up to 5 lines of real output, always the LAST lines (split on `\n`).
  `UI/Detail/Checklist.swift`: now takes `compact`, applies the window (limit 8, or 4 in compact —
  matches the MIT source's shortening) and renders the "N earlier" row above the list when steps
  are hidden. `UI/Detail/TerminalPanel.swift`: added the `Terminal` label with its icon as its own
  header row (was an overlay on top of the text, which could run text under the icon on long
  output — now icon and text never share a line) and switched to `commandLine`/`outputLines`.
  `UI/Detail/TerminalPanel.swift`'s `DetailScreen`: checklist is now unconditional (it already
  renders "No steps yet" itself) — compact mode only shortens it per the brief, it no longer
  vanishes entirely; the terminal panel still fully hides in compact, per the brief. `Agent
  HuddleTests/DetailTextTests.swift`: rewritten/extended for all of the above (window at/under/
  over limit, running step near start/middle/end, no running step, output truncation, label
  format) — net +11 tests.
- Current state: `bash Tools/test.sh` 79/79 (was 68 base-contract-pin), `bash Tools/test-server.sh`
  3/3, `swiftc -parse` clean on all three touched UI files. Nothing else in the footprint touched;
  `git status` shows only the 4 owned files. Dispatching Mac CI next.
- Next steps: CI dispatch + wait, download snapshots, compare `detail`/`permission-detail`/
  `team-request` screens to `docs/reference/sheet.jpg`, post `done` on the board.
- Blockers: none. No cross-lane contract needed — detail only consumes frozen `Core/Contract`
  types and `HuddleStore`/`Components`/`RequestCard` already pinned by other lanes' contracts.
## 2026-12-25 — lane `list` — CI round 1 review: fix the failed-row red bar
- What changed: `UI/List/GroupRow.swift` (`RowProgressBar`). CI run 51803281843 was green (80
  tests = base 70 + 10) and the `list`/`permission`/`team` snapshots otherwise matched
  `sheet.jpg` (icons always visible with no title overlap, the lime asking row + `<member
  title>` line, "failed" in red / "idle" in gray on the status line, no duplicate state word).
  But `.colorMultiply(Color.red.opacity(0.85))` on the frozen `ProgressBar`'s own low-alpha grey
  fill rendered indistinguishable from `.idle`'s plain grey bar in the snapshot — too faint a
  tint to read. Replaced with a visible `Capsule().fill(Color.red.opacity(0.45))` overlay on top
  of the grey bar instead, so `.failed` reads as muted red at a glance, not just via its status
  text.
- Current state: `bash Tools/test.sh` 78/78 unaffected (this is a View-only fix; `RowText`
  untouched). `swiftc -parse` clean on the edited file.
- Next steps: push, dispatch CI round 2, confirm the failed-row bar is now visibly red in the
  snapshot, then post `done` on the swarm board.
- Blockers: none.

## 2026-12-25 — lane `list` — group rows, team screen, done-earlier row (brief: briefs/list-full.md)
- What changed: `Core/Presentation/RowText.swift` gained the status-line precedence the brief
  calls for (asking member's own state in lime > a just-sent answer outcome in lime for 2s >
  the PM's own step, muted red when the PM itself `.failed`) as `groupStatus`/`memberStatus`,
  plus `barRepeatsStateWord`/`groupBarRepeatsStateWord`/`memberBarRepeatsStateWord` (never show
  the state word twice, left on the subtitle and right on the bar), `groupTapOpensAgentDirectly`
  (single-member group opens its agent, others open the team screen) and `anyBusy` (header dot
  lights lime on any `.working` agent — the MIT `anyBusy`, not `AttentionRules.needsAttention`
  which is shell lane's "something needs Johnny"). All ten new cases are tests in
  `RowTextTests.swift` (13 tests total in that file now). `UI/List/GroupRow.swift`: fixed the bug
  the brief names ("today an asking row keeps the PM's step") via `RowText.groupStatus`; added
  the `<member title>` line above the card when the asking agent isn't the PM; the arrow/X icons
  are always visible (not hover-only) via a new `CrossOffButton` (red "Close" pill on X hover,
  frame 12) replacing the old `opacity(hovering ? 1 : 0)` pair; lime outline keeps its soft glow
  (`.shadow`) on the asking row; tapping opens the single member directly for 1-agent groups;
  title reserves 44pt trailing so it never runs under the now-always-visible icons; the PM's
  progress bar routes through a new local `RowProgressBar` (muted red for `.failed`, no
  duplicate state word for `.failed`/`.idle`/`.done`/`.needsPermission`/`.asksQuestion` — the
  shared `ProgressRow`/`ProgressBar`/`IndeterminateBar` in the frozen `Components.swift` are
  reused, tinted/stripped of their built-in word from the outside, never edited). Tracks the
  last focused request in local `@State` so the 2s answer-outcome label survives the request's
  removal from the feed (`HuddleStore.removeRequestFromFeed`). `UI/List/TeamScreen.swift`
  (`AgentRow`): the same status/outcome/bar/icon/glow treatment, member-row scoped. `UI/List/
  ListHeader.swift`: header dot now `RowText.anyBusy(store.feed)` instead of
  `store.needsAttention`, per the brief and MIT `anyBusy`.
- Current state: `bash Tools/test.sh` 78/78 (was 68, +10 new `RowText` tests), `bash
  Tools/test-server.sh` 3/3 unaffected. `swiftc -parse` clean on every edited `UI/List/*.swift`
  file (syntax only — no SwiftUI type-checker on Linux). Not yet proven: Mac build/CI, and the
  frame-12 hover pill / always-visible-icon layout against `docs/reference/sheet.jpg` snapshots
  (UI lanes are asked to look at the `snapshots` CI artifact — pending this lane's first CI run).
- Next steps: push, dispatch CI on this branch, read the build/test result and the snapshot
  artifact next to `sheet.jpg`, fix anything found (within this lane's footprint only), then
  post `done` on the swarm board with branch/sha/test count.
- Blockers: none. Footprint respected: only `Core/Presentation/RowText.swift`, `UI/List/*.swift`,
  `Agent HuddleTests/RowTextTests.swift` touched.
## 2026-12-25 — requests lane — permission card, question card, queue bar
- What changed: `Core/Rules/RequestRules.swift` — fixed `canSend`/`buildAnswer` single-select to
  drop a pick that is no longer in the prompt's own `choices` (multi-select already filtered this
  way; single select used to trust `picks.first` blindly). Added `showsAllowButton`/
  `showsDenyButton` (board contract 14:48:16: Allow needs `kind == .permission && !hasJobs &&
  choices.contains("once")`, Deny needs `choices.contains("deny")`, independent of `hasJobs`),
  `jobsHintText` ("Pick the jobs in Slack"), `permissionKeyHints`/`questionKeyHints` (omit a key
  hint when its button/option isn't actually there), `commandIsLong` (3-line/110-char heuristic
  ported from the MIT `CommandBlock`, now testable). `UI/Requests/PermissionCard.swift`: added the
  `CommandBlock` sub-view (monospace, 3 lines collapsed, `Show all`/`Show less` scrolling inside
  180pt, `Copy` via `NSPasteboard`, description from `request.detail` above when present); Allow/
  Deny/hint/key-hints now read `RequestRules` instead of ad hoc `!hasJobs` checks; buttons disable
  while `answerOutcome == .sending`. `UI/Requests/QuestionCard.swift`: lime `HOOK`-style header
  tag from `request.detail` (uppercased); typing non-empty free text on a single-choice question
  clears its pick, picking a single-choice option clears the free text (orchestrated here over
  `HuddleStore`'s existing `picks`/`otherAnswers`/`toggleChoice`/`setOtherAnswer` API — that state
  lives in `HuddleStore`, not this lane's files, so there's no new pure Core function for it);
  `Send` stays at 0.55 opacity (not near-invisible) and disables while sending; key hints via
  `RequestRules.questionKeyHints`. `UI/Requests/RequestCard.swift`: `AnswerOutcomeLine` — `.sending`
  now shows a small `ProgressView` spinner next to "Sending…"; `.alreadyAnswered` recolored dim ->
  lime to match `.sent` (brief: both are "one lime line"). `QueueBar.swift` unchanged — already
  matched the brief (`index of count`, arrows via `store.moveInQueue`, only shown when
  `count > 1`). `Core/Rules/RequestRules.swift`'s `togglePick`/`choiceIndex`/`buildAnswer`'s
  multi-select path were already correct, untouched.
- Current state: `bash Tools/test.sh` 78/78 (was 68 + this lane's 10 new tests: stale-pick
  canSend/buildAnswer x2, whitespace-with-choices, the five new pure functions, `commandIsLong`).
  `bash Tools/test-server.sh` 3/3 (untouched by this lane, re-run to confirm nothing regressed).
  `swiftc -parse` clean on all four touched UI files. CI dispatch next.
- Next steps: dispatch Mac CI on this branch head, confirm `Executed N tests` = 78 and green,
  download snapshots and eyeball `permission`/`question`/`queue`/`long` next to
  `docs/reference/sheet.jpg`.
- Blockers: none. Footprint respected: only `Core/Rules/RequestRules.swift`,
  `UI/Requests/*.swift`, `Agent HuddleTests/RequestRulesTests.swift`, this file.
## 2026-12-25 — shell lane — HotKey, Notifier, Sound, KeyMonitor, AttentionRules
- What changed: `Core/Rules/AttentionRules.swift` (pure, tested): kept `needsAttention`/
  `shouldPlaySound`/`shouldNotify` (unused call sites still only `HuddleStore.needsAttention`,
  exact signature preserved); added `soundToPlay(newRequestCount:finishedAgentCount:soundOn:)` ->
  `AttentionSound?` (one decision per poll regardless of how many events, `.needsYou` wins over
  `.finished` when both happen in the same poll, nil when sound is off) — the mechanism for "one
  sound when several arrive in one poll"; `notificationBody(for:)` (80-char
  `maxNotificationBodyCharacters` truncation of a permission/unknown command, full text for a
  question); `idsToWithdraw(delivered:stillOpenRequestIds:)` (empty in -> empty out, the
  mechanism behind `removeAnswered`'s required no-op). `Agent HuddleTests/AttentionRulesTests.swift`:
  20 new tests covering all of the above (rising-edge sound, off-means-silent, menu-bar-hidden
  notify, one-sound-per-poll with priority, 80-char truncation incl. unknown kind, full question
  text, empty-in/empty-out withdraw). `App/Shell/HotKey.swift`: real Carbon
  `InstallEventHandler`/`RegisterEventHotKey`; new `isRegistered` (false, no crash, if another app
  owns ⌃⌥A or any Carbon call fails — `handlerRef` is torn down again so a failed registration
  leaves zero side effects). `App/Shell/KeyMonitor.swift`: `start` now idempotent (guards
  `monitor == nil`, a second call while running is a no-op — was always installing a second
  monitor before). `App/Shell/Sound.swift`: real `NSSound(named:)` playback, `playAttention()`
  ("Funk") unchanged signature, new `playFinished()` ("Glass") per the board's cross-lane
  contract; both silent via `isSilenced` (CI headless, snapshot dir, or an XCTest process — same
  three-way check `Notifier` uses). `App/Shell/Notifier.swift`: real
  `UNUserNotificationCenter` behind a new `NotificationCentering` protocol so
  `UNUserNotificationCenter.current()` (traps unbundled) is only ever reached lazily through an
  injectable `centerProvider` closure — the real app's convenience init gates it on the same
  `isHeadless` check, a test constructs `Notifier` with the designated init and its own fake and
  bypasses that gate entirely. `notify`/`notifyFinished` ask permission once (`askedPermission`
  flag, never at launch), post title + `AttentionRules.notificationBody`, never a Allow/Deny
  action (no category registered — v1 has none). Clicking any notification calls `openAgent` with
  the posted `agentId` (its only non-default action). `removeAnswered` checks `!deliveredIds.isEmpty`
  before doing anything else, so it is a true no-op (never reaches the center) when nothing was
  ever posted. `App/Shell/PanelFocus.swift` unchanged — already a real, correct implementation
  (`makeFirstResponder(nil)` keeps a text field from grabbing the cursor on open).
- Current state: `bash Tools/test.sh` 88/88 (was 68, +20 `AttentionRulesTests`), `bash
  Tools/test-server.sh` 3/3, both on this Linux box. `swiftc -parse` clean on every file in
  `App/Shell/` (syntax only — AppKit/Carbon/UserNotifications symbols don't resolve on Linux,
  real typechecking happens on Mac CI). No file outside this lane's footprint touched;
  `AgentHuddleApp.swift`/`HuddleStore.swift` (core/PM-owned, frozen) left exactly as they were —
  they still call `Sound.playAttention()` from `handleFinished` rather than the new
  `playFinished()`, and nothing yet calls `AttentionRules.soundToPlay`/`notificationBody`/
  `idsToWithdraw`; per the board's pinned contract ("core must NOT call either yet... the PM
  wires both after the merge") that wiring is the PM's job post-merge, not this lane's.
- Next steps: push, dispatch Mac CI, confirm Build+Test green with `Executed 88 tests`, report.
- Blockers: none.

## 2026-12-25 — shell lane — CI GREEN (run 51802974715, head e310584)
- CI result: all steps succeeded — Project-file-is-generated check, Build, Test (`Executed 90
  tests, with 0 failures` = base 70 (68 Linux-side `swift test` + 2 Mac-only
  `SnapshotRunnerTests`) + this lane's 20 new `AttentionRulesTests`), Server plugin tests (3
  passed), App opens, Snapshots, snapshot artifact uploaded, build log uploaded. No Linux
  regression (`bash Tools/test.sh` 88/88, `bash Tools/test-server.sh` 3/3 on this box before
  dispatch). Posted `done` to the run board.
- Current state: shell lane's gates (test/server/build) all green on this exact SHA. Nothing
  left to do for this lane.
- Next steps: none for shell; the PM wires `Sound.playFinished()`/`AttentionRules.soundToPlay`/
  `notificationBody`/`idsToWithdraw` into the frozen `AgentHuddleApp.swift` after merge (per the
  board's pinned contract), and merges this branch.
## 2026-12-25 15:02 — lane `answer` — real AnswerSocket over `/api/ws`
- What changed: settled the handshake (`docs/design/answer-path.md`, brief item 1): a native
  client authenticates with its OWN bearer token as `?token=` on the WS upgrade (no ws-ticket
  round trip — that endpoint exists for browsers, which can't set `Authorization` on an upgrade);
  `session.resume` is the attach `approval.respond`/`clarify.respond` require
  (`SUBSCRIPTION_REQUIRED`, `gateway/session_authority.py:1549-1557`); any identity with a
  `user_id` gets `session:approve`/`session:respond` by default, so a second client (Agent Huddle
  alongside Hermes Desktop) is not blocked on capability; nothing in the gateway special-cases a
  Slack-started session's attach/answer, though this is read-only reasoning, not exercised against
  a live gateway. `Core/Answer/AnswerFrames.swift`: added `sessionResume`, `isGatewayReady`,
  `matchedReply(rpcId:in:)`, `receipt(from:)` — pure handshake frame + reply parsing, by JSON-RPC
  `id`, skipping unrelated events. `App/Answer/AnswerSocket.swift`: real `AnswerSocket` behind an
  injected `AnswerTransport`/`AnswerConnection` seam (`URLSessionWebSocketTask` in production) —
  connects on demand, `session.resume`, sends ONE answer, waits 10s for its reply, closes; retries
  once for any failure before the answer frame was sent, never after (`AnswerSocketError
  .afterSend`: "The answer may not have arrived. Check Slack."); a definite refusal reply (stale
  generation, choice not offered, no permission, storage unavailable) maps to its own plain
  sentence. Kept the no-arg `init()` compiling (swarm contract: lane `core` wires
  `init(baseURL:tokenProvider:)` into `AgentHuddleApp.swift` after merge). Tests: 5 new
  `AnswerFrames` cases (both platforms) + 8 new `AnswerSocketTests` (Mac-only, scripted fake
  transport: resolved, already resolved, refused, timeout, dropped before/after sending, events
  first, two concurrent answers).
- Current state: `bash Tools/test.sh` 73/73 (was 68 — the 5 universal `AnswerFrames` cases; the 8
  `AnswerSocketTests` are Mac-only and do not run on Linux). `bash Tools/test-server.sh` 3/3
  unaffected. `harness verify answer`'s `build` gate prints NOT RUN here (expected, darwin-only) —
  dispatching Mac CI next.
- Found, outside this lane's footprint: `HuddleStore.respond`'s catch uses `String(describing:
  error)` instead of `error.localizedDescription` (`App/HuddleStore.swift:287`), so none of this
  commit's careful plain-sentence `AnswerSocketError` messages actually reach Johnny through that
  call site yet — flagged in `answer-path.md` and on the swarm board; one-line fix for whoever owns
  that file.
- Next steps: dispatch CI on this branch, confirm green + `Executed N tests` = 70 (Mac baseline per
  the board) + 13 (5 Core + 8 socket), report.
- Blockers: none.

## 2026-12-25 15:05 — lane `answer` — CI GREEN (run 51803849753, head ee740d8)
- CI result: `xcodebuild build + test (macOS)` job SUCCEEDED on the shared runner. Build, Test,
  Server plugin tests, App opens, Snapshots, Upload steps all succeeded. `Executed 83 tests, with
  0 failures` (base 70 + 13: 5 `AnswerFrames` handshake cases + 8 `AnswerSocketTests`, matching the
  board's `base70+N` convention). Server plugin tests `3 passed, 0 failed` (unaffected).
- Current state: done per the shared rules (CI green on final SHA, test count = base + added).
  Posted `done` to the swarm board.
- Next steps: none for this lane; the PM merges and wires `AnswerSocket.init(baseURL:
  tokenProvider:)` into `AgentHuddleApp.swift`, and fixes `HuddleStore.respond`'s
  `String(describing: error)` (flagged above) so this lane's plain-sentence errors actually reach
  Johnny.
- Blockers: none.
## 2026-12-25 15:15 — auth lane — comment-only: note core's resolved demoMode/connectionChanged contract
- What changed: core posted (round-2 board, 15:09) `HuddleStore.demoMode` (get/set, passthrough to
  `AppSettings.showDemoOverride`, calls `connectionChanged()` on set) and that `connectionChanged`
  is now wired in `AppDelegate` — exactly the two gaps this lane flagged as `need`/`gotcha`. Both
  only exist in core's own worktree until the harness merges (same as shell's `Sound.playFinished`/
  answer's `AnswerSocket.init`, which core itself isn't calling yet either) — referencing
  `store.demoMode` now would fail THIS branch's build against the current `HuddleStore.swift`.
  Left `UI/Settings/SettingsScreen.swift`'s `liveSettings`/`connectionChanged()` workaround in
  place (CI-proven, run 51804495630) and updated its doc comment to point the PM at the exact
  swap to make post-merge: drop `liveSettings`, bind `demoTeamBinding` straight to `store.demoMode`.
  No functional change — `git diff` is comment-only.
- Current state: `bash Tools/test.sh` 81/81 unchanged. Last CI (run 51804495630, head 5335276)
  is green: Build/Test/Server/App-opens/Snapshots all succeeded, `Executed 95 tests, with 0
  failures` (81 Linux-visible + 12 Mac-only `AuthTests` + 2 Mac-only `SnapshotRunnerTests`).
  Snapshots (`settings`/`settings-connected`) reviewed with vision against the design: clean
  layout, correct labels/colors (Sign in = lime, Sign out = neutral, demo toggle present), no
  clipping/overlap. `settings-connected`'s empty URL field is `SnapshotRunner`'s own fixture never
  setting `store.dashboardURL` for that variant (core-owned file), not a Settings screen bug.
- Pushing this comment-only commit WITHOUT a third CI round (no code changed, prior SHA already
  proved green; `AGENTS.md` asks lanes to budget ~3 CI rounds).
- Next steps: none — lane complete pending the harness merge, at which point the PM applies the
  one-line `demoMode` swap this comment documents.
- Blockers: none.

## 2026-12-25 15:12 — auth lane — CI round 1 fix: missing `timeout` default through the protocol
- What changed: CI run 51804339035 (head 61021b7) failed Build: `SessionController.swift:149:72:
  error: missing argument for parameter 'timeout' in call`. `LoopbackListener.waitForCallback`'s
  default `timeout: TimeInterval = 300` only applies when called on the concrete type — Swift
  doesn't carry default argument values through a protocol requirement's dynamic dispatch, and
  `SessionController` calls it on the protocol-typed `listener: LoopbackListening?`. Fixed: pass
  `timeout: 300` explicitly at that one call site.
- Current state: `bash Tools/test.sh` 81/81 unchanged, `swiftc -parse` clean on every `App/Auth`/
  `UI/Settings` file. Pushing this as CI round 2.
- Next steps: dispatch, wait, confirm green + matching test count, download `settings`/
  `settings-connected` snapshots, report.
- Blockers: none.

## 2026-12-25 15:05 — auth lane — PKCE, LoopbackListener, SessionController, Keychain, Settings
- What changed: `Core/Auth/PKCE.swift`: real `S256` challenge (CryptoKit on Mac, a pure-Swift
  SHA-256 fallback for Linux, both proven against the RFC 7636 Appendix B vector + two more known
  SHA-256 vectors in `AuthTests`), `makeVerifier` explicit `SystemRandomNumberGenerator`, new
  `validatedBaseURL(_:)` (https-only except loopback for tests, strips a trailing slash/path/
  query/fragment Johnny pasted) used by both `SessionController` and Settings' validation message.
  `App/Auth/LoopbackListener.swift`: real `Network.framework` implementation behind a new
  `LoopbackListening` protocol (binds 127.0.0.1 only, one callback, verifies `state`, answers
  "You can close this tab.", 5-minute timeout, `stop()`/a second `bind()` closes any previous
  listener and fails its pending wait with `.cancelled`). `App/Auth/SessionController.swift`:
  full `signIn`/`signOut`/`validAccessToken` (init/method signatures unchanged per the queen's
  round-2 "frozen" decision — new `transport`/`opener`/`makeListener` params are all defaulted),
  a `SessionTransport` protocol + `URLSessionAuthTransport` matching
  `hermes_cli/dashboard_auth/routes.py`'s `auth_native_token`/`refresh`/`logout` shapes verbatim
  (read-only grep, never called against the live dashboard outside Johnny's own real sign-in),
  parallel-caller-shared refresh via one coalesced `Task`, 401→clear+`.notSignedIn` vs
  503/network→keep-session-and-throw, Cancel via `withTaskCancellationHandler` (no new HuddleStore
  API needed for that). `App/Auth/KeychainTokenStore.swift`: real `SecItemAdd`/
  `SecItemCopyMatching`/`SecItemUpdate`/`SecItemDelete`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
  (this device only), `service` injectable so tests never touch Johnny's real item.
  `UI/Settings/SettingsScreen.swift`: local URL draft (`NoteField`, saves on Return or "Sign in",
  never per keystroke), one red sentence on an invalid URL, `Sign in`/`Cancel`/`Sign out` button
  (`Sign out` never the lime primary), `Show demo team` switch. `AuthTests.swift`: 16 tests run on
  Linux (`Core/Auth` only — `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI, which
  only compile for real in Xcode; guarded `#if canImport(HuddleCore)` same pattern as
  `SnapshotRunnerTests`), +12 Mac-only tests (`SessionControllerTests`/`KeychainTokenStoreTests`,
  fakes for `SessionTransport`/`LoopbackListening`, never touch the real Keychain/network).
- Current state: `bash Tools/test.sh` 81/81 (was 68 at branch cut, +13 net in `AuthTests` since
  the old 3-test stub suite is replaced), `bash Tools/test-server.sh` 3/3 (untouched),
  `swiftc -parse` clean on every `App/Auth`/`UI/Settings` file (syntax-only — Linux has no
  AppKit/Network/Security to type-check against; the Mac-only tests + CI's `xcodebuild build test`
  are what actually compile/run that code). Not pushed/dispatched to CI yet.
- Two gaps outside this lane's footprint, posted to the swarm board (`need`/`gotcha`, both for
  core, not blocking): (1) `HuddleStore` exposes no `demoMode` get/set (only `dashboardURL`), so
  the brief's "Show demo team" switch uses a second `AppSettings()` instance on the same
  `.standard` suite as a workaround (safe — `AppSettings` holds no state besides that suite, so
  the two stay in sync); a `HuddleStore.demoMode` property mirroring `dashboardURL` would let
  Settings drop that workaround. (2) `AppDelegate` never sets `store.connectionChanged` — Settings
  calls it after saving the URL or toggling demo team per the brief, but nothing rebuilds the
  feed/session services from `AppSettings` yet, so neither visibly takes effect until the app
  restarts. Did not touch `AgentHuddleApp.swift`/`HuddleStore.swift` (core-owned, frozen).
- Next steps: push, dispatch Mac CI, confirm build+test green and the Mac-only
  `SessionControllerTests`/`KeychainTokenStoreTests` pass for real, download `settings`/
  `settings-connected` snapshots and check against `docs/reference/sheet.jpg`, report SHA/run id/
  test count.
- Blockers: none (the two gaps above are workarounds + flagged, not blockers).
## 2026-12-25 — feed lane — client, transport, staleness, grouping rules
- What changed: `Core/Feed/FeedClient.swift` rewritten — `HTTPTransport.get` now returns a
  `TransportResponse` (statusCode/data/contentType) instead of bare `Data`, so `FeedClient` can
  map status codes without ever trying to JSON-decode an HTTP error body. `FeedClient.fetch()`:
  401 asks the token provider once more and retries exactly once, then throws `.signedOut`; 404 ->
  `.notInstalled` ("The team feed is not installed on the server", verbatim); 5xx -> `.serverError`;
  a transport throw (network error) -> `.networkError`; an HTML body (by `Content-Type` or by
  sniffing the first bytes when mislabeled — `FeedResponseRules.looksLikeHTML`, a redirect to a
  login page lands here too) -> `.signedOut`, checked BEFORE decoding so it's never mistaken for a
  decode failure; any decode failure, or a successfully-decoded `version > 1`, -> `.needsUpdate`
  ("This app needs an update to read the team feed", verbatim) — both read the same to the user:
  the app doesn't understand what the server sent. All five are `FeedClientError: LocalizedError`
  with plain-sentence `errorDescription`s, no raw case names. `RedirectPolicy.mayFollow(from:to:)`
  (pure, Core/Feed): the Bearer token may only follow a same-host redirect; added because the
  Bearer token must never leak to a different host on a redirect.
  `App/Feed/URLSessionTransport.swift` (Mac-only, not part of the Linux `HuddleCore` package —
  checked with `swiftc -parse`, clean): ephemeral `URLSessionConfiguration` (no cookies, no
  cache), 15s timeout, 5 MB body cap (`URLSessionTransportError.bodyTooLarge`), and a
  `URLSessionTaskDelegate` redirect callback that calls `RedirectPolicy.mayFollow` — cross-host
  redirects are never followed (`completionHandler(nil)`); same-host redirects are followed with
  the same token explicitly re-attached (not relying on OS-version-dependent default header
  forwarding).
  `Core/Rules/GroupingRules.swift` rewritten per the contract board + brief: `isDismissed` now
  keys the "crossed-off row returns" check on `workingSince > crossedOffAt` (or an open request),
  NOT `updatedAt` — `updatedAt` moves on every step of ongoing work, so the old rule brought a
  working agent straight back on the very next poll after Johnny crossed it off; `workingSince`
  only moves when a genuinely new stretch of work starts. `workingSince == nil` stays hidden
  (brief: "it stays hidden"). `visibleGroups`'s group-level cross-off applies the same rule to
  "any member". `orderedGroups` now buckets by state across the WHOLE group (0 asking — oldest
  open request's `createdAt` first, 1 working, 2 failed, 3 idle, 4 done/other) instead of only
  "has an open request or not"; ties keep the feed's own order (an enumerated+offset stable sort)
  so nothing reshuffles between polls when nothing material changed. `doneEarlierGroups` now
  accepts `.idle` alongside `.done` (not just `.done`), uses the LATEST `updatedAt` across the
  whole group as "last change" (one stale agent doesn't collapse a group another member just
  touched), and a `.failed` member always disqualifies a group, however old. `recentGroups` and
  `doneEarlierGroups` both guard `!agents.isEmpty` explicitly so a group with an empty `agents`
  array can never surface as a blank row or feed an `allSatisfy` vacuous-true bug. All five public
  `GroupingRules` signatures and `FeedStaleness.linkState`'s signature are unchanged (board
  decision, queen 14:48:21).
  `Agent HuddleTests/FeedTests.swift`: rewrote the dismissal tests that pinned the old
  `updatedAt`-based behaviour (now pinned to `workingSince` instead, plus a test proving
  `updatedAt` alone no longer brings a row back); added coverage for the group-level "any member"
  rule, the new 5-bucket order (including the asking-bucket oldest-first tie-break and a
  same-bucket-stays-stable-across-polls check), done-earlier's idle/failed/last-change rules, the
  empty-`agents` defensive case, `RedirectPolicy`, `FeedResponseRules`, and every `FeedClient`
  branch (success, 401-retry-then-success, 401-twice-signed-out, 404, 5xx, network error, HTML
  body, version>1, undecodable body, token-provider-throws). 68 (round-2 baseline) -> 98 (30 new).
- Current state: `bash Tools/test.sh` 98/98 (was 68), `bash Tools/test-server.sh` 3/3 unaffected,
  `swiftc -parse` on `App/Feed/URLSessionTransport.swift` clean. No new `.swift` files added
  (helpers/types live inside the four owned files per the shared rules); only the claimed
  footprint touched. Not yet pushed/CI'd — next step.
- Next steps: push, dispatch Mac CI, confirm `Executed N tests` = 70 (shared baseline mentioned in
  the brief) + this lane's additions, confirm build gate green, report SHA/run id/count.
- Blockers: none. Nothing posted on the board (14:47:52-14:56:10) touches this lane's footprint;
  `detail` and `shell` are already CI-green and didn't change anything I own.

## 2026-12-25 15:10 — lane core — all 17 PM-found defects fixed
- What changed (`App/HuddleStore.swift`, `App/AgentHuddleApp.swift`, `App/AppSettings.swift`,
  `UI/HuddleRoot.swift`, `Core/Demo/DemoTeam.swift`, `Core/Store/*`): (1) `handleKey` scopes to
  what's on screen — `.team(groupId)` searches only that team's own agents
  (`ActiveRequestRules.firstRequesting`), never the first request of any group. (2) `allow`/`deny`
  do nothing unless `AllowDenyRules.canAllow`/`canDeny` says so (binding board contract), and
  every key/button is ignored while that request's outcome is `.sending`. (3) the key monitor
  ignores keys when the first responder is an `NSTextView` or ⌘/⌃/⌥ is held (MIT
  `handleKeyDown`); Escape keeps a non-empty text field, else closes the panel. (4) answered
  request ids are remembered (`AnsweredRequestFilter`) and filtered out of every poll until the
  feed itself stops listing them, so an answered card can't reappear and re-fire `onNewRequest`.
  (5) polling skips a tick while one is in flight instead of cancelling it, and surfaces
  `.stale(since:)` (`FeedStaleness`) after 30s with no success even while a fetch is still
  outstanding. (6) errors show `error.localizedDescription`; a `SignedOutError` protocol
  (`Core/Store/PollingRules.swift`) maps either lane's "not signed in" case to
  `LinkState.signedOut` — `SessionControllerError` conforms via an extension in
  `AgentHuddleApp.swift`. (7) the link line's one button calls `refreshNow()` for Retry,
  `signInAction` for Sign in (opens Settings instead with no URL saved). (8)
  `HuddleStore.configure(feedSource:responder:)` + `connectionChanged` rebuild services and swap
  them into the SAME store (no restart); `dashboardURL`'s setter and a new `demoMode` get/set
  (passthrough to `AppSettings.showDemoOverride`, auth lane's need) both trigger it.
  `AppSettings.demoMode` is now legacy/inert so `SessionController.signOut()`'s write can never
  silently flip a saved-URL app back into the demo team. (9) `AppDelegate` conforms
  `NSPopoverDelegate`; `popoverDidClose` calls `setPanelOpen(false)` (an outside-click close
  previously never did). (10) the attention/finished sounds only play when `store.soundOn`; the
  finished notification only posts when the menu bar is hidden. (11) ⌃⌥A (`hotKeyPressed`,
  distinct from a manual click's `togglePopover`) focuses an open-but-unfocused panel instead of
  closing it; only closes when open AND focused. (12) `FeedDiff` no longer traps on a duplicate
  agent id (`Dictionary(_:uniquingKeysWith:)`). (13) `dismiss(_:)` timestamps cross-offs with
  `feed.generatedAt` (the feed's own clock), not the Mac's wall clock. (14) `DemoTeam`: the video
  render request now attaches to `Polish · Watch Videos` (was `Idea Scout`); every PM has its own
  steps/terminal matching its own row instead of one shared "render the hook" template; members
  have real names (`Dev · Render`/`Captions`/`Scoring`/`Drafting`, not `Dev 1`); `workingSince` is
  set for every `.working` agent. (15) `assignColors` lists every PM id (list order) before any
  member id, so the four video rows land on blue/pink/orange/purple as in the reference video.
  (16) `Tools/run-app.sh <variant>` launches with `HUDDLE_DEMO=<variant>` via `open --env`;
  `RUN_LOCAL.md` documents each one. (17) a short bottom fade (`OverflowRules.showsFade`) hints
  there's more to scroll once content is taller than the panel.
- Current state: `bash Tools/test.sh` 84/84 (was 68; +16 new tests across `StoreRulesTests`/
  `DemoTeamTests`, one per fixable pure-function defect), `bash Tools/test-server.sh` 3/3
  unaffected. `swiftc -parse` clean on every touched App/UI file (syntax only — no Mac compiler
  here). Board: posted `contract`s for the new `HuddleStore.demoMode` seam and
  `connectionChanged` wiring (auth lane's two open asks), and a `gotcha` confirming the answer
  lane's `error.localizedDescription` fix landed in this same commit.
- Next steps: push, dispatch Mac CI on this branch, confirm green + `Executed 84 tests`, report
  SHA/run id.
- Blockers: none.

## 2026-12-25 14:50 — PM (Johnny5), review of round 2
- What changed: contract pins before the lanes start. `HuddleAgent.working_since` (crossed-off rows need it), `RequestResponder` returns an `AnswerReceipt`, `HuddleStore.staleAge` (age of the feed, not of the row) and `connectionChanged`. The `AnswerSocket` stub now throws instead of reporting an unsent answer as allowed.
- Current state: PM re-ran the test and server gates; ready to merge to `main` once CI is green on this commit.
- Next steps: merge, then nine lanes through the harness. Lane `core` owns the shared store and app-delegate fixes found in this review.
- Blockers: none.

## 2026-12-25 — scaffold round 2 fix — SnapshotRunnerTests `@MainActor` isolation
- What changed: CI run 51800696520 (head e83d487) failed Build: 3 errors, `call to main
  actor-isolated static method 'isBlank' in a synchronous nonisolated context`
  (`SnapshotRunnerTests.swift:15,16,20`). `SnapshotRunner` is `@MainActor` but its XCTest callers
  are plain (non-actor) test methods. Fix: marked `isBlank`/`colorsApproximatelyEqual`
  `nonisolated` — they're pure pixel math on an already-in-hand `NSBitmapImageRep`/`NSColor`, no
  `HuddleStore`/AppKit-main-thread state, so isolation was never needed.
- Current state: Linux gate unaffected (68/68, this file's body never compiles on Linux). This
  is round-2 CI round 2 (round-1's own first CI round, `scaffold-round2.md`'s PM review, needed
  one fix too — same actor-isolation class of bug, now a documented gotcha in MEMORY.md).
- Next steps: push, dispatch, wait, confirm green + matching test count, download snapshots,
  write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold round 2 — items A, B, C, E, F, G (App/UI layer + docs + claims)
- What changed: `App/AppSettings.swift` (NEW, item A): `UserDefaults`-backed, injectable suite;
  `demoMode` defaults TRUE until a dashboard URL is saved, so `Tools/run-app.sh`'s normal launch
  now shows the demo team (previously an empty signed-out panel — the bug this review opened
  with). `App/HuddleStore.swift` rewritten (item B): a real feed loop (`start`/`stop`/
  `setPanelOpen`/`refreshNow`, `PollingRules` 3s/10s), `FeedDiff`-based new-request/finished
  events, visible `AnswerOutcome` (`sending`/`sent(label)`/`alreadyAnswered`/`failed`) replacing
  the old `try?`-swallowed `respond`, `dismiss(group:)`/`dismiss(agent:)` as one `[String:
  Double]` (id -> time crossed off, `GroupingRules` rewritten to match), `back()` using
  `NavigationRules` (single-member group -> list, else -> team), `QueueRules`-backed
  `focusedRequest`/`moveInQueue`, `otherAnswers` free text, list/team-level `handleKey`,
  `ColorAssignment`-backed `robotColor(for:)` stable across list/team/detail, and an injected
  `jumpOpener` (`store.jump(to:)` never opens anything in tests/CI). `App/AgentHuddleApp.swift`
  rewritten (item C): `showAttention` never calls `PanelFocus.focus` and never changes the route
  if already showing an open request; opens the LIST (not detail); real ⌃⌥A constants
  (`kVK_ANSI_A`, `controlKey | optionKey`); the MIT `robotGlyph` template image (lime tint on
  attention) replaces the emoji; constructs `KeychainTokenStore`/`FeedClient`/`AnswerSocket` from
  `AppSettings` once demo mode is off and a URL is saved, via the new `App/Auth/SessionController.swift`
  seam (`signIn`/`signOut`/`validAccessToken() async throws`, owned by the auth lane).
  `App/Feed/URLSessionTransport.swift` (NEW, feed lane claim extended in claims.json): a real
  `HTTPTransport` over `URLSession`. `UI/Components.swift` (item E): restored the MIT
  `phaseAnimator` bounce/sweep, frozen via a new `huddleFreezeAnimations` environment key only
  `SnapshotRunner` sets; `ProgressRow` numbers lime / word faint, never repeats the state word
  once real progress exists; added `NoteField`/`KeyHints` (ported from the MIT
  `RequestPanels.swift`). `UI/HuddleRoot.swift` (item G): one link line under the header for
  `signedOut`/`stale`/`failed` with one button, from the new `Core/Store/LinkLineText.swift`.
  `UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings` updated for the new contract (`choices`/
  `question`/`multiSelect`/`hasJobs`, no more `HuddleQuestion`), `store.robotColor(for:)`, the
  lime outline now on team/detail too, hidden crossed-off members, `AnswerOutcomeLine`, a
  `.unknown`-kind card with only "In Slack". `App/SnapshotRunner.swift` rewritten (item F): four
  new screens (`permission-detail`, `team-request`, `settings-connected`, `link-failed`), sizes
  each PNG to its actual content (`NSHostingController.fittingSize`, two-pass layout) instead of
  a fixed 340x560, and a real pixel-sampling blank check (`isBlank`, proven in
  `SnapshotRunnerTests.swift`, guarded `#if canImport(HuddleCore)` so it only compiles/runs on
  Mac). `docs/design/feed-contract.md`/`answer-path.md` updated to match item D's contract
  rewrite (committed in the prior round-2 commit); `docs/design/link-probe.md` gained the
  sign-in facts section. `claims.json` updated: feed lane's claim extended to `App/Feed/`.
- Current state: `bash Tools/test.sh` 68/68, `bash Tools/test-server.sh` 3/3,
  `gen_xcodeproj.py` 60 app + 11 test files (was 49+9), `pbxcheck.py` clean, `harness doctor
  --save` unchanged (still 68). Nothing built on a Mac since this batch — next step is push +
  dispatch CI on the new head.
- Next steps: push, dispatch CI, read jobs/logs/test-count, fix any round found, download the
  13 snapshots to `agent-huddle-work/snapshots/scaffold2/` and look at them next to
  `docs/reference/sheet.jpg`, then write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold dev round 2 — item D (contract) + B's pure Store helpers + E's StatusText
- What changed (PM review `scaffold-round2.md` @ 9e5c423): read `/opt/hermes/tui_gateway/contracts/canonical.py`
  (`ClarifyRespondParams`), `canonical_sessions.py` (`CanonicalApprovalParams`,
  `CanonicalPendingPrompt`), `gateway/session_pending_controls.py`, `approval/clarify_gateway.py`
  (read-only, never touched the running gateway). Rewrote the contract to match:
  `HuddleRequest` gains `choices: [String]`, `question: String?`, `multiSelect: Bool`,
  `hasJobs: Bool`; dropped the invented `questions: [HuddleQuestion]` (the real wire is one
  request = one question, or none). Deleted `QuestionOption`/`HuddleQuestion` (no longer map to
  anything real). `RequestKind` gains `.unknown` (unrecognised kind strings now decode there,
  never `.question` — a `.question` fallback would let the user "answer" something invented).
  `RequestAnswer` collapsed to `.choice(String)` / `.multiChoice([String])` (Allow/Deny are both
  just picking one of the prompt's own `choices`; no more separate deny-note state).
  `AnswerFrames` rewritten to the real `approval.respond`/`clarify.respond` shapes (`session_id`,
  `execution_generation`, `prompt_id`, `choice`/`answer`, a JSON-RPC `id`); missing
  `session_id`/`execution_generation` now `throw` (`AnswerFrameError`) instead of silently
  sending `""`/`0`. Multi-select answer is the gateway's own JSON-array-string encoding
  (`AnswerFrames.encodeMultiSelect`, matches `approval/clarify_gateway.py:217-234`). New
  `Core/Contract/StoredSession.swift` (access/refresh token, expiry, provider, user_id, login_id)
  replaces the three-value tuple `TokenStore` used. `PKCE.authorizeURL` gains `state`;
  `PKCE.challenge(for:)` now `throws` (`PKCEError.challengeNotImplemented`) instead of returning
  the verifier unchanged (that looked finished and was cryptographically wrong).
  `FeedClient.tokenProvider` is now `async throws -> String`. `RequestRules` (requests lane) and
  `GroupingRules` (feed lane) rewritten onto the new shapes; `GroupingRules`'s dismissal is now
  one `[String: Double]` (id -> time crossed off) covering both groups and agents, with the
  return-when-working-or-has-a-request rule (item B.4, tested). New PM-owned `Core/Store/`:
  `PollingRules`, `FeedDiff`, `QueueRules`, `ColorAssignment` (ported from the MIT
  `HuddleStore.assignColors`), `NavigationRules`, `AnswerOutcome`/`AnswerResultText`,
  `LinkLineText` — the pure helpers `App/HuddleStore.swift` needs for items B/G (not written yet
  this commit). New `Core/Presentation/StatusText.swift` (item E): the one lower-case,
  video-verbatim source (`needs permission`, `asks a question`) `RowText` and `DetailText` both
  now delegate to. `DemoTeam` rewritten: attention variants (`permission`/`question`/`queue`/
  `long`) now return the full 8-group list with the request attached to the matching row (item
  F.1), and every member gets its own distinct steps/terminal/progress instead of a copy of its
  PM's.
- Current state: `bash Tools/test.sh` 68/68 (was 17), `harness doctor --save` updated
  `baseline.tests` 17 -> 68, `build` still the one committed `known_failure` (darwin-only). Every
  new/changed Core file has real tests (`ContractTests`, `DemoTeamTests`, `AnswerTests`,
  `AuthTests`, `RequestRulesTests`, `FeedTests`, `RowTextTests`, `DetailTextTests`, new
  `StoreRulesTests`). Nothing in App/UI updated yet — this commit is Core-only, so the app does
  not compile against it yet on a Mac (next commits: `App/HuddleStore.swift` rewrite, then
  App/UI call sites).
- Next steps: B (HuddleStore rewiring), A (AppSettings + demo-by-default), C (AppDelegate), E
  (Components look fixes), G (link line in HuddleRoot), F (snapshot variants + sizing + blank
  check), then docs/claims/CI.
- Blockers: none.

## 2026-12-25 16:25 — scaffold dev — CI GREEN (run 51796147442, head 41cd78e)
- CI result: `build-test` job SUCCEEDED on `MacBook-Pro-agenthuddle`. Build: `** TEST BUILD
  SUCCEEDED **`. Test: `Executed 17 tests, with 0 failures` (matches `baseline.tests: 17` — the
  three distinct `Executed N tests` lines, 7/10/17, are per-suite/per-bundle totals from the same
  17 methods). Server plugin tests: `3 passed, 0 failed`. App opens: still running after 8 s,
  headless (no window/status item), then killed by its own PID only. Snapshots: all 9 PNGs
  written (`list`, `team`, `detail`, `permission`, `question`, `queue`, `long`, `empty`,
  `settings`), none missing/blank. Downloaded to
  `/opt/data/projects/agent-huddle-work/snapshots/scaffold/` and reviewed with vision: every
  screen renders fully (no clipping/overlap/missing elements); real defects found: (1)
  `ProgressRow`'s label said "Idle" for `.needsPermission`/`.asksQuestion`/`.failed` agents
  (contradicted the status line above it) — fixed below; (2) all demo agents share the same
  canned steps/terminal (`DemoTeam.demoSteps`/`demoTerminal` helpers), so a step/terminal mismatch
  across different demo variants is expected scaffold behaviour, not a bug — a lane building the
  real feed won't inherit this since real data isn't templated; (3) PNGs have white bands above
  and below the panel (render frame is a fixed 340x560, taller than the actual popover content —
  cosmetic, not a functional defect).
- What changed after the green run: `UI/Components.swift`'s `ProgressRow` now shows "Needs
  permission"/"Asks a question"/"Failed" instead of a misleading "Idle" for those states (defect
  1 above). This is a one-line-risk, PM-owned shared-file fix; pushing it as CI round 4 to get a
  final head SHA that is both green AND free of this known defect.
- Current state: everything in `Done means` is satisfied except re-confirming green on this
  exact fix's SHA (in progress).
- Next steps: wait on the round-4 run, confirm `Executed 17 tests` + green, note the final SHA,
  write the final report.
- Blockers: none.

## 2026-12-25 16:15 — scaffold dev
- What changed: fix CI round 2's only failure. `.github/workflows/ci.yml`: Build and Test steps
  now pass `-derivedDataPath .build/xcode` (same path `Tools/run-app.sh`/"App opens"/"Snapshots"
  already expect) — without it xcodebuild used the default `~/Library/Developer/Xcode/DerivedData/...`
  location, so "App opens" couldn't find the built binary ("binary not found at
  .build/xcode/Build/Products/Debug/Agent Huddle.app/...").
- Current state: CI run 51795950038 (head `dd5928e`) — Build SUCCEEDED, Test green (`Executed 17
  tests, with 0 failures` — matches `baseline.tests`), Server plugin tests green (3 passed), then
  "App opens" FAILED on the missing-binary path above; "Snapshots" never ran (job stopped). This
  is CI round 3 after the derived-data-path fix; Linux gate unaffected (no Swift source changed).
- Next steps: push, dispatch, wait, confirm App opens + Snapshots actually run and stay green,
  download the snapshots artifact and look at every PNG.
- Blockers: none.

## 2026-12-25 16:05 — scaffold dev
- What changed: fix CI round 1's only build error. `App/SnapshotRunner.swift`: marked the whole
  `enum SnapshotRunner` `@MainActor` and switched its delay from `DispatchQueue.main.asyncAfter`
  to `Task { @MainActor in try? await Task.sleep(...) }` — a `DispatchQueue`/bare `Task` closure
  is NOT automatically main-actor-isolated even when it runs on the main queue, so the previous
  code's calls into `HuddleStore()` / `store.feed` / `store.route` (all main-actor-isolated) were
  18 compile errors ("main actor-isolated property 'X' can not be mutated from a nonisolated
  context"), all confined to this one file (checked the full run's uploaded logs — no other
  errors anywhere).
- Current state: CI run 51795749658 (head `bcb940c`) — `build-test` job FAILED at the `Build`
  step on exactly those 18 errors; every other step never ran. Fixed locally, Linux gate still
  17/17, `gen_xcodeproj.py` unchanged (same file set). This is CI round 2.
- Next steps: push, dispatch, wait on the new head SHA's run, read jobs + `Executed N tests`,
  look at the snapshots artifact once green.
- Blockers: none.

## 2026-12-25 15:40 — scaffold dev
- What changed: `.harness.json` (`test`=`bash Tools/test.sh`, `server`=`bash Tools/test-server.sh`,
  `build`=xcodebuild, `platform.build: darwin`, `known_failures: ["build"]`, branch base/integration
  `main`, `append_only` handoff.md+MEMORY.md, `baseline.tests: 17`) — `harness doctor --save` run,
  red gate matches committed known_failures, nothing changed (already correct). `.github/workflows/ci.yml`
  (push to main+scaffold, workflow_dispatch, cancel-in-progress: true, runs on
  `[self-hosted, macOS, johnny-mac]`): generated-project check, Build, Test, Server plugin tests,
  then "App opens" (`HUDDLE_CI_HEADLESS=1 HUDDLE_DEMO=1`, launches the binary directly — not
  `open`/`run-app.sh` — so the PID is known and ONLY that PID is killed afterward, never a
  name-based `pkill` that could hit a copy Johnny is running himself), then "Snapshots"
  (`HUDDLE_CI_HEADLESS=1 HUDDLE_SNAPSHOT_DIR=...`, uploaded as artifact `snapshots`). Every step
  posts a commit comment and survives the runner sleeping mid-job (build-log always uploaded).
  `AgentHuddleApp.swift`: `HUDDLE_CI_HEADLESS` now short-circuits `applicationDidFinishLaunching`
  before any status item/popover is created — CI's two runtime checks are provably invisible on
  Johnny's own screen. `docs/design/feed-contract.md` (full JSON example matching the Swift test
  fixture verbatim) and `docs/design/answer-path.md` (the /api/ws frames, who builds what, what's
  unproven). RUN_LOCAL.md / MEMORY.md updated with verified commands and the real repo layout.
  `/opt/data/projects/agent-huddle-work/briefs/claims.json` written (8 disjoint lane slices).
- Current state: `bash Tools/test.sh` 17/17, `bash Tools/test-server.sh` 3/3, `pbxcheck.py` clean,
  `harness doctor --save` clean (test/server PASS, build FAIL matches known_failures) — all on
  this Linux box. Nothing built on a Mac yet; this is the last scaffold commit before the first
  CI dispatch.
- Next steps: push, dispatch `ci.yml` on `scaffold`, wait on the run by head SHA, read the result,
  fix and re-push if red, download+look at the `snapshots` artifact once green.
- Blockers: none; first real risk is whatever the Mac compiler finds that `-parse` on Linux
  cannot (AppKit/SwiftUI/Carbon API usage was written from idioms proven in
  `PlaylistDJTools`/the MIT `oss-ref`, but none of it has compiled on a real Xcode yet).

## 2026-12-25 15:20 — scaffold dev
- What changed: `Tools/test.sh` (green on Linux: `SUMMARY: 17 passed, 0 failed`), `Tools/run-app.sh`,
  `Tools/ci_comment.py`, `.vscode/{launch,tasks,settings}.json`, `THIRD_PARTY_NOTICES.md` (full
  MIT text + copyright line from `oss-ref/LICENSE`, upstream repo + commit `00d7efb`).
  `Server/huddle/dashboard/{manifest.json,plugin_api.py}` (stub `GET /feed` returns an empty,
  contract-valid `HuddleFeed` JSON — snake_case, `version` 1, real `generated_at`).
  `Server/huddle/tests/test_plugin_api.py` (mounts the router in a bare FastAPI app, per the
  xcode-project-from-linux skill's rule that a 401 from the real gateway proves nothing about a
  route). `Tools/test-server.sh` (auto-creates `Tools/.server-venv` with fastapi/httpx/pytest if
  the system python lacks them, prints `SUMMARY: N passed, M failed`) — green: 3/3.
- Current state: `bash Tools/test.sh` 17/17 green, `bash Tools/test-server.sh` 3/3 green, both on
  this Linux box. Xcode project generated and `pbxcheck.py`-clean (previous entry); nothing built
  on a Mac yet.
- Next steps: `.harness.json`, `.github/workflows/ci.yml`, `docs/design/feed-contract.md` +
  `docs/design/answer-path.md`, `claims.json`, RUN_LOCAL.md/MEMORY.md updates, `harness doctor
  --save`, then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 15:05 — scaffold dev
- What changed: `Tools/gen_xcodeproj.py` (copied + constants changed: app `Agent Huddle`, tests
  `Agent HuddleTests`, module `Agent_Huddle`, bundle id `com.collabcoders.AgentHuddle`, team
  `599267FNH5`, macOS 14.0, Swift 5 mode, version 0.1.0, `INFOPLIST_KEY_LSUIElement = YES`,
  sandbox off). Ran it: generated `Agent Huddle.xcodeproj/project.pbxproj` (49 app sources, 9
  test sources, 0 resource folders) + shared scheme `Agent Huddle.xcscheme` (build+test both
  targets). `pbxcheck.py` against the generated project and PlaylistDJTools' as a reference:
  0 dangling refs, 0 missing file refs, build-setting diff is empty except our intentional
  `INFOPLIST_KEY_LSUIElement`.
- Current state: project file generated and self-checked; still unbuilt by real Xcode (no Mac
  run yet). Linux Core gate unchanged, 17/17.
- Next steps: `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`,
  then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 14:45 — scaffold dev
- What changed: App + UI layer. `App/HuddleStore.swift` (@MainActor ObservableObject: feed,
  linkState, `HuddleRoute` navigation list→team→agent→settings, dismissedIds, picks/denyNotes,
  sound/compact; all decisions delegate to `GroupingRules`/`AttentionRules`/`RequestRules`).
  `App/AgentHuddleApp.swift` (`@main` entry + `AppDelegate`: status item, transient popover
  holding `HuddleRoot`, no Dock icon, demo team on launch). `App/SnapshotRunner.swift`
  (`HUDDLE_SNAPSHOT_DIR`: renders list/team/detail/permission/question/queue/long/empty/settings
  offscreen to 2x PNGs, exits non-zero on any missing/blank one). Shell/Auth/Answer app stubs
  (`App/Shell/{HotKey,KeyMonitor,PanelFocus,Notifier,Sound}.swift`,
  `App/Auth/{LoopbackListener,BrowserOpener,KeychainTokenStore}.swift`, `App/Answer/AnswerSocket.swift`)
  — real call sites, no-op bodies where the real OS wiring is each lane's job.
  `UI/HuddleRoot.swift` + `UI/Components.swift` ported from the MIT source onto our contract
  types (shared, PM-owned). Per-lane screen stubs: `UI/List/*` (ListHeader, GroupListScreen,
  GroupRow, TeamScreen, DoneEarlierRow), `UI/Detail/*` (DetailHeader, Checklist, TerminalPanel,
  DetailScreen), `UI/Requests/*` (RequestCard, PermissionCard, QuestionCard, QueueBar),
  `UI/Settings/SettingsScreen.swift`.
- Current state: not yet buildable by Xcode (no generated project yet — next step). Brace/paren
  balance checked in Python for every new file; Core gate (`swift test`) still 17/17 on Linux
  (App/UI files aren't part of the Linux package, by design — AppKit/SwiftUI only compile on
  the Mac). Nothing here has been built or run on a Mac yet.
- Next steps: `Tools/gen_xcodeproj.py` + generated `.xcodeproj` + shared scheme, `pbxcheck.py`
  clean, `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`.
- Blockers: none; the first real risk check is the Mac CI build, which needs the generated
  project first.

## 2026-12-25 14:22 — scaffold dev
- What changed: lane-owned Core rule/presentation stub files with final signatures and plain
  bodies: `Core/Presentation/RowText.swift` (list), `Core/Presentation/DetailText.swift` (detail),
  `Core/Rules/RequestRules.swift` (requests), `Core/Rules/AttentionRules.swift` (shell),
  `Core/Rules/GroupingRules.swift` (feed), `Core/Auth/PKCE.swift` + `NativeToken` (auth),
  `Core/Feed/FeedClient.swift` + `HTTPTransport`/`FeedStaleness` (feed), `Core/Answer/AnswerFrames.swift`
  (answer). One EMPTY `XCTestCase` per lane (`RowTextTests`, `DetailTextTests`, `RequestRulesTests`,
  `AttentionRulesTests`, `AuthTests`, `FeedTests`, `AnswerTests`) — placeholders for each lane to
  fill in, contribute 0 tests today.
- Current state: `swift test --package-path Tools/CorePackage` still green, 17/17 (unchanged —
  the new test classes are intentionally empty). No file here belongs to two lanes.
- Next steps: App/UI layer (AgentHuddleApp, HuddleStore, Shell/Auth/Answer app stubs, UI
  List/Detail/Requests/Settings stubs, HuddleRoot/Components ported from the MIT source),
  generated pbxproj, Server/huddle plugin stub, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:12 — scaffold dev
- What changed: `Core/Demo/DemoTeam.swift` — deterministic `HuddleFeed` builder from an injected
  `now`, matching the MIT reference's `Demo.swift` variants via `HUDDLE_DEMO`
  (unset/`1`/`permission`/`question`/`queue`/`long`/`empty`). Default variant: the four video-spec
  rows verbatim, plus one failed group, one idle group, two groups done >1h ago (8 groups total,
  PM first in every group). `DemoTeamTests.swift`: 10 tests, one per variant plus determinism.
- Current state: `swift test --package-path Tools/CorePackage` green, 17/17.
- Next steps: Presentation/Rules/Auth/Feed/Answer lane stub files + empty XCTestCase per lane,
  then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:05 — scaffold dev
- What changed: Core contract types (`Agent Huddle/Core/Contract/*.swift`): AgentRole, AgentState,
  StepKind/StepState, HuddleStep, HuddleProgress, TerminalSnapshot, QuestionOption/HuddleQuestion,
  HuddleRequest (+RequestKind), HuddleAgent, HuddleGroup/HuddleFeed, RequestAnswer, LinkState,
  FeedSource/RequestResponder/TokenStore protocols. All Codable/Equatable/Sendable with explicit
  public init, snake_case CodingKeys, unknown-enum-string fallback. `Tools/CorePackage` wired up
  (symlinks to `Agent Huddle/Core` and `Agent HuddleTests`), module `HuddleCore`.
  `Agent HuddleTests/ContractTests.swift`: 7 tests incl. a decode of the full feed-contract example
  (embedded as a fixture string, to be mirrored in `docs/design/feed-contract.md`).
- Current state: `bash`-equivalent `swift test --package-path Tools/CorePackage` green, 7/7, on
  the Linux toolchain. No app/UI code, no generated Xcode project, no CI yet.
- Next steps: Demo/DemoTeam.swift, then the Presentation/Rules/Auth/Feed/Answer lane stub files
  + their empty test classes, then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 13:29 — PM (Johnny5)
- What changed: Johnny installed the Mac runner (`MacBook-Pro-agenthuddle`, GitHub API: online, label johnny-mac). RUN_LOCAL.md + MEMORY.md updated. The no-argument install worked with the Keychain token, so the previous entry's token-page route is not needed.
- Current state: no app code, no CI run yet.
- Next steps: scaffold by one standard dev, then the harness run.
- Blockers: none.

## 2026-12-25 13:28 — PM (Johnny5)
- What changed: RUN_LOCAL.md step 2 now installs the runner with a one-hour registration token from the repo's settings page; the Keychain token path was refused (401) on 2026-12-03.
- Current state: runner not installed yet (0 runners on the repo).
- Next steps: Johnny runs RUN_LOCAL.md steps 1-2; then PM confirms it is online and continues with the scaffold.
- Blockers: Mac builds wait for the runner.

## 2026-12-25 13:50 — PM (Johnny5)
- What changed: docs only. MEMORY.md and the link probe now name the dashboard plugins already enabled on the VPS that overlap the feed (`founder-os`, `org-console`, `harness`); the feed lane must reuse or extend one before adding `huddle`.
- Current state: unchanged, nothing to run yet.
- Next steps: as in the entry below.
- Blockers: none.

## 2026-12-25 13:40 — PM (Johnny5), #brainstorming thread 1798203876.507289
- What changed: Project created. Docs only, no app code yet: design with decisions D1–D12 (`docs/design/2026-12-25-agent-huddle.md`), link probe findings (`docs/design/link-probe.md`), the reference video read frame by frame (`docs/reference/`), MEMORY.md with every decision from the thread, RUN_LOCAL.md, AGENTS.md, `Tools/install-ci-runner.sh`. Moved to home channel C0D017UCTS9 (#agent-huddle) on Johnny's word; building continues there through the harness.
- Current state: nothing to run yet. Link probe: the route is the Hermes dashboard URL with Johnny's sign-in (native PKCE is advertised) plus a read-only plugin; three items unproven (real sign-in from his Mac, answering a Slack-started session's prompt from a second client, plugin mount without a restart).
- Next steps (in the home channel):
  1. Johnny runs the Mac runner install for this repo (RUN_LOCAL.md). Until it is online no Mac build can run.
  2. Scaffold by one `standard` dev: repo shape per MEMORY.md conventions, Core contract types + stubs + demo team, generated project, `Tools/test.sh`, `Tools/run-app.sh`, `ci.yml`, `.vscode/launch.json`, `.harness.json` (`harness doctor --save`), `THIRD_PARTY_NOTICES.md`. One stub file + one empty test class per lane.
  3. Harness run, lanes in parallel: list + team screen, detail screen, request cards, menu-bar shell (panel, hotkey, sound, notification), sign-in + settings, feed client + grouping rules, VPS feed plugin, and a spike lane for the answer path.
  4. Milestones for Johnny: M1 app opens on his Mac with the demo team and looks like the video; M2 live team list after sign-in; M3 answering from the app.
- Blockers: none for the scaffold on Linux; Mac builds wait for the runner.

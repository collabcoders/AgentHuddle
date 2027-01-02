import Foundation
import SwiftUI
import Combine

/// Navigation within the panel (D4: list -> group team -> agent detail), plus Settings.
enum HuddleRoute: Equatable {
    case list
    case team(groupId: String)
    case agent(agentId: String)
    case settings
}

/// Structural seam onto the prompts lane's concrete `PromptWatcher` (final class, `App/Answer/
/// PromptWatcher.swift`, frozen contract — board 15:23:18) so `HuddleStore` can be tested with a
/// fake instead of a real socket (wire item 10), the same way `SessionControllerError:
/// SignedOutError` lets `AgentHuddleApp.swift` bridge another lane's type without editing that
/// lane's own file.
protocol PromptWatching: AnyObject {
    var onChange: ([String: [HuddleRequest]]) -> Void { get set }
    var onProblem: (String?) -> Void { get set }
    func watch(sessionIds: Set<String>)
    func stop()
}

extension PromptWatcher: PromptWatching {}

/// The app's single source of truth (PM-owned — lanes read/call it, never edit it; if a lane
/// needs something new here, that's a scaffold defect to report, not a lane edit). Round 2
/// (item B) rewires the feed loop, new-request/finished diffing, visible answer state, cross-off
/// persistence, back navigation, request queueing, free text, list/team-level keys, stable
/// per-agent colours, and an injected jump opener — all delegating to the pure `Core/Store/*`
/// helpers so the decisions are unit-tested without AppKit/SwiftUI.
@MainActor
final class HuddleStore: ObservableObject {
    @Published var feed: HuddleFeed
    @Published var linkState: LinkState
    @Published var route: HuddleRoute = .list
    @Published var soundOn: Bool { didSet { settings.soundOn = soundOn } }
    @Published var compact: Bool { didSet { settings.compact = compact } }
    /// id (group or agent) -> epoch seconds crossed off (B.4).
    @Published var dismissedAt: [String: Double] { didSet { settings.dismissed = dismissedAt } }
    /// requestId -> picked choices (a subset of that request's own `choices`).
    @Published var picks: [String: Set<String>] = [:]
    /// requestId -> free text typed into "Other answer…" (B.7).
    @Published var otherAnswers: [String: String] = [:]
    /// requestId -> visible answer-in-flight state (B.3): `sending`/`sent`/`alreadyAnswered`/`failed`.
    @Published var answerOutcomes: [String: AnswerOutcome] = [:]
    /// Which permission cards' commands are currently expanded (r4 integration item 2): lifted
    /// out of `PermissionCard`'s own `@State` (round-2 PM review) so Return and the Allow BUTTON
    /// can never disagree about whether a command has actually been seen in full — both now read
    /// this one set via `RequestRules.allowBlockedByUnseenCommand`.
    @Published var expandedCommandIds: Set<String> = []
    /// One plain sentence while prompts can't be read right now (item 2/D12); nil once they can
    /// again. Shown alongside the feed, never in place of it — a prompt problem never hides the
    /// list the way a `.signedOut`/`.failed` link state does.
    @Published var promptProblem: String?
    @Published private var focusedRequestIds: [String: String] = [:]
    private var colorIndex: [String: Int] = [:]

    /// Set by the app delegate; calling it closes the popover (shell lane owns the real panel).
    var closePopover: () -> Void = {}
    /// Breaks the tray popover off into the floating window, and minimizes that window to its
    /// agent icon. Set by the app delegate next to `closePopover`, which keeps its name and
    /// keeps closing WHICHEVER surface (popover, window or icon) is currently open — only the
    /// delegate knows which.
    var openAsWindow: () -> Void = {}
    var minimizeWindow: () -> Void = {}
    /// The window header's own drag area calls this at mouse-up (never on every drag event) so
    /// the app delegate can save the new position through `FloatingPanelController`.
    var windowDragEnded: () -> Void = {}
    /// The window surface's own total content height changed (never fires in popover mode).
    var windowContentHeightChanged: (CGFloat) -> Void = { _ in }
    /// Window mode only: `FloatingPanelController`'s `NSWindowDelegate` hooks flip this to `true`
    /// the MOMENT a live drag-resize starts (`windowWillStartLiveResize`) — from then on his size
    /// wins forever, never back to fit-to-content. `HuddleRoot` reads this (gated on
    /// `surface == .window`, so it never leaks into the popover, which stays exactly as it was)
    /// to fill the window instead of capping itself at 340x520; the controller reads it too, to
    /// stop applying `contentHeightChanged`. Restored from `AppSettings.windowSize != nil`
    /// whenever the window is (re)built — not persisted itself (the saved SIZE is what matters).
    @Published var windowUserSized: Bool = false
    /// Called once per request this store has never seen before (B.2).
    var onNewRequest: (HuddleRequest) -> Void = { _ in }
    /// Called once per agent that went `.working` -> `.done`/`.failed` (B.2).
    var onFinished: (HuddleAgent) -> Void = { _ in }
    /// Called once per poll (never once per event, item 6) with that poll's own new-request and
    /// finished-agent counts — even when both are 0. The app delegate is the only thing that
    /// should ever decide a sound from these counts (`AttentionRules.soundToPlay`); `onNewRequest`/
    /// `onFinished` above are for per-item UI effects (opening the panel, a notification), never
    /// sound, so several items in one poll never play more than one sound.
    var onPollEvents: (_ newRequestCount: Int, _ finishedAgentCount: Int) -> Void = { _, _ in }
    /// Set by the app delegate from its `SessionController` (item C's seam); `UI/Settings`
    /// calls these, never `Core/Auth`/`App/Auth` directly.
    var signInAction: () async -> Void = {}
    var signOutAction: () -> Void = {}
    /// r4 integration item 5: signs out WITHOUT the `connectionChanged()` rebuild `signOutAction`
    /// always does. `SettingsScreen.saveURL()`'s origin-change branch needs to sign out for the
    /// OLD origin before changing `dashboardURL`, but `dashboardURL`'s own setter (below) already
    /// triggers exactly one rebuild for the NEW origin right after — calling `signOutAction()`
    /// there too rebuilt services TWICE (once, wastefully, for the origin about to be abandoned).
    var signOutWithoutRebuild: () -> Void = {}
    /// Settings calls this after it saved a new dashboard URL or switched demo data on or off; the
    /// app delegate rebuilds the feed, answer and session services from `AppSettings`. Also
    /// invoked by `dashboardURL`'s own setter below (round-2 defect 8) so saving a URL no longer
    /// needs an app restart to start using it.
    var connectionChanged: () -> Void = {}

    private let settings: AppSettings
    private var feedSource: FeedSource?
    private var responder: RequestResponder?
    /// One watcher per connection (item 2): reads open prompts straight from the gateway for the
    /// feed's own Slack sessions. Nil in demo mode / signed out, same as `feedSource`/`responder`.
    private var promptWatcher: PromptWatching?
    /// The complete "session id -> its open prompts" picture `promptWatcher.onChange` last gave,
    /// laid over every feed (`PromptRules.merging`) so a prompt keeps showing across polls
    /// without waiting for the watcher to fire again.
    private var lastPrompts: [String: [HuddleRequest]] = [:]
    /// The RAW feed straight from the server, from the most recent successful poll — never
    /// anything already merged with prompts. Round-3 item 2: `onChange` merges `lastPrompts`
    /// over THIS, not over `self.feed` (which already carries prompts a previous merge placed
    /// on it). `PromptRules.merging` leaves an agent that isn't in the `prompts` dictionary
    /// untouched, so merging over `self.feed` could never clear a prompt that resolved in Slack
    /// (settled elsewhere) — the stale Allow/Deny card would sit there until the next poll
    /// happened to still have it. The raw feed's own `requests` are always empty (the feed
    /// plugin cannot see prompts at all — only the gateway can), so merging over it can only ever
    /// show exactly what `lastPrompts` currently says, never anything left over from before.
    private var lastRawFeed: HuddleFeed?
    private let jumpOpener: (URL) -> Void
    private let now: () -> Double
    private var panelOpen = false
    private var timer: Timer?
    private var pollTask: Task<Void, Never>?
    /// Epoch seconds of the last fetch that actually succeeded; nil until the first one does
    /// (B.5: staleness is measured from this, not from the timer).
    private var lastSuccessAt: Double?
    /// Request ids already answered this session (B.2/B.4): a slow gateway can still list one of
    /// these on the very next poll — this set hides it and keeps it out of `onNewRequest` until
    /// the feed itself stops reporting it.
    private var answeredRequestIds: Set<String> = []
    /// Round-3 item 1 / board contract (queen 17:51): `.connecting` by itself does NOT mean a
    /// sign-in is in flight — it also covers the first load after launch, a URL save, or a demo
    /// switch. This is the explicit signal `poll()` uses instead, incremented/decremented by the
    /// app delegate around its own `sessionController.signIn()` call (`beginSignIn`/`endSignIn`
    /// below). A COUNT, not a flag: a cancelled attempt finishing its cleanup after a newer one
    /// already began must not clear the newer one's "signing in" state.
    private var signInAttempts = 0
    /// A poll found no session, so polling is halted until `configure` or Retry. Separate from
    /// `linkState`: after a failed sign-in that is `.failed`, and the browser has closed the panel
    /// by then. Without this, reopening the panel would poll again and replace the error sentence.
    private var haltedWithoutSession = false
    var isSigningIn: Bool { signInAttempts > 0 }
    func beginSignIn() { signInAttempts += 1 }
    func endSignIn() { signInAttempts = max(0, signInAttempts - 1) }

    init(
        settings: AppSettings = AppSettings(),
        feedSource: FeedSource? = nil,
        responder: RequestResponder? = nil,
        promptWatcher: PromptWatching? = nil,
        jumpOpener: @escaping (URL) -> Void = { _ in },
        now: @escaping () -> Double = { Date().timeIntervalSince1970 }
    ) {
        self.settings = settings
        self.feedSource = feedSource
        self.responder = responder
        self.jumpOpener = jumpOpener
        self.now = now
        self.soundOn = settings.soundOn
        self.compact = settings.compact
        self.dismissedAt = settings.dismissed
        feed = HuddleFeed(version: 1, generatedAt: now(), groups: [])
        linkState = .connecting
        resetFeedForCurrentConnection()
        attachPromptWatcher(promptWatcher)
    }

    /// Item A/item 8's demo-vs-real decision, shared by `init` and `configure` so saving a URL
    /// and a fresh launch agree on what to show. `HUDDLE_DEMO` always wins (even over a saved
    /// URL); otherwise demo shows only with no dashboard URL saved yet, or the explicit
    /// `showDemoOverride` switch (defect 8 / auth's need: a saved URL must never silently flip
    /// to demo as a side effect of something else, like signing out — only a deliberate choice).
    private func resetFeedForCurrentConnection() {
        if let variant = DemoTeam.envVariant {
            feed = DemoTeam.feed(now: now(), variant: variant == "1" ? nil : variant)
            linkState = .demo
        } else if settings.dashboardURL.isEmpty || settings.showDemoOverride {
            feed = DemoTeam.feed(now: now(), variant: nil)
            linkState = .demo
        } else {
            feed = HuddleFeed(version: 1, generatedAt: now(), groups: [])
            linkState = feedSource != nil ? .connecting : .signedOut
        }
        assignColors()
    }

    // MARK: - Feed loop (B.1, B.2)

    func start() {
        guard timer == nil, feedSource != nil else { return }
        scheduleNextPoll()
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pollTask?.cancel()
        pollTask = nil
    }

    func setPanelOpen(_ open: Bool) {
        panelOpen = open
        // Item 1: once a signed-out poll result halted polling, opening/focusing the panel must
        // not silently resume it — there is still nothing to poll without a session. Sign-in
        // success (`configure`) and Retry (`refreshNow`) are the only ways out of `.signedOut`.
        guard feedSource != nil, linkState != .signedOut, !haltedWithoutSession else { return }
        scheduleNextPoll()
    }

    func refreshNow() {
        haltedWithoutSession = false
        // Retry after a halt must bring the timer back too, not just fetch once.
        if timer == nil, feedSource != nil { scheduleNextPoll() }
        poll()
    }

    /// Round-2 defect 8: services were built once at launch, so saving a dashboard URL or
    /// signing in/out needed an app restart to take effect. The app delegate calls this (via
    /// `connectionChanged`) with freshly-built services; swaps them into THIS store (never a new
    /// one — `HuddleRoot`'s `@EnvironmentObject` would go stale) and resets per-connection state.
    /// Item 2: also stops the previous prompt watcher and attaches the new one (nil in demo mode
    /// or signed out, same as `feedSource`/`responder`) here, the one place every connection
    /// change passes through.
    func configure(feedSource: FeedSource?, responder: RequestResponder?, promptWatcher: PromptWatching?) {
        stop()
        haltedWithoutSession = false
        self.feedSource = feedSource
        self.responder = responder
        lastSuccessAt = nil
        answeredRequestIds = []
        picks = [:]
        otherAnswers = [:]
        answerOutcomes = [:]
        focusedRequestIds = [:]
        expandedCommandIds = []
        lastPrompts = [:]
        lastRawFeed = nil
        promptProblem = nil
        resetFeedForCurrentConnection()
        attachPromptWatcher(promptWatcher)
        if feedSource != nil { start() }
    }

    /// Stops whatever watcher was running before (a no-op the first time, `init`, or when there
    /// was none) and wires the new one's callbacks. Item 2 (corrected — the comment here used to
    /// claim `onChange` merges over "the currently displayed feed"; it must merge over the last
    /// RAW server feed instead, see `lastRawFeed`'s own doc comment): before the first feed ever
    /// arrives there is nothing to merge onto, so `onChange` only remembers the prompts. Once a
    /// raw feed exists, merging through the same `applyMergedFeed` pipeline a poll uses means a
    /// prompt shows the instant it arrives — and, because that pipeline diffs against `feed`
    /// (which already reflects the last merge, from either this callback or the last poll), the
    /// very next poll merging the same `lastPrompts` again can never re-fire `onNewRequest` for it.
    private func attachPromptWatcher(_ watcher: PromptWatching?) {
        promptWatcher?.stop()
        promptWatcher = watcher
        guard let watcher else { return }
        watcher.onChange = { [weak self] prompts in
            guard let self else { return }
            self.lastPrompts = prompts
            guard let rawFeed = self.lastRawFeed else { return }
            self.applyMergedFeed(PromptRules.merging(rawFeed, prompts: prompts))
        }
        watcher.onProblem = { [weak self] message in
            self?.promptProblem = message
        }
    }

    private func scheduleNextPoll() {
        timer?.invalidate()
        let interval = PollingRules.intervalSeconds(panelOpen: panelOpen)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.checkStaleness()
                self.poll()
            }
        }
    }

    /// B.5: once no fetch has succeeded for 30s, surface `.stale(since:)` (`FeedStaleness`, feed
    /// lane's file) even while a slow fetch is still outstanding — never silently frozen. Only
    /// moves `.live` -> `.stale`; never overrides `.signedOut`/`.failed`/`.demo`/`.connecting`.
    private func checkStaleness() {
        switch linkState {
        case .live, .stale:
            let state = FeedStaleness.linkState(lastSuccessAt: lastSuccessAt, now: now())
            if case .stale = state { linkState = state }
        case .demo, .signedOut, .connecting, .failed:
            break
        }
    }

    private func poll() {
        guard let feedSource else { return }
        // B.5: skip this tick rather than cancel the previous fetch — cancelling on every tick
        // meant any fetch slower than the poll interval never got the chance to finish.
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            guard let self else { return }
            do {
                let newFeed = try await feedSource.fetch()
                if Task.isCancelled { return }
                await MainActor.run {
                    self.pollTask = nil
                    self.lastSuccessAt = self.now()
                    self.applyNewFeed(newFeed)
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    self.pollTask = nil
                    // Defect 6/item 3: "not signed in" (either lane's own error type, via
                    // `LinkStateErrorRules.isSignedOut`) means `.signedOut`, never `.failed`;
                    // every other error shows `error.localizedDescription`, never
                    // `String(describing:)` (a raw enum name).
                    if LinkStateErrorRules.isSignedOut(error) {
                        self.haltedWithoutSession = true
                        // Item 1/board contract: `isSigningIn` (not `linkState != .connecting`,
                        // which doesn't mean a sign-in is running at all — the r2 fix guarded
                        // the wrong thing and left every signed-out path stuck on "Connecting…"
                        // forever) is the sole guard here. While a sign-in is actually in
                        // flight, `SessionController.onStateChange` owns `linkState`.
                        guard !self.isSigningIn else {
                            // r4 integration item 1: the TIMER was still running underneath an
                            // ignored poll — once that sign-in attempt finishes (success or
                            // failure), `isSigningIn` flips back to false and the very NEXT
                            // scheduled tick would immediately throw signedOut too, replacing
                            // whatever sentence the sign-in itself just reported (e.g. a real
                            // failure message) with the generic "Not signed in" within seconds.
                            // Halt it here too and leave `linkState` exactly as it is; a
                            // successful sign-in restarts everything through `configure`.
                            self.stop()
                            return
                        }
                        self.linkState = .signedOut
                        // There is nothing to poll without a session: halt entirely so later
                        // polls can't overwrite this with more noise, until `configure` (sign-in
                        // success) or `refreshNow` (Retry) explicitly resumes it.
                        self.stop()
                        self.promptWatcher?.stop()
                        self.promptProblem = nil
                    } else {
                        self.linkState = .failed(message: error.localizedDescription)
                    }
                }
            }
        }
    }

    /// A server poll's own feed: keeps it as `lastRawFeed` (item 2 — `onChange` needs the RAW
    /// feed, never anything already merged with prompts), merges in the last prompts picture
    /// before ever diffing, so a prompt the watcher already found keeps showing without waiting
    /// on the gateway's (non-existent) copy of it, then tells the watcher which sessions to keep
    /// watching — the feed is the only place that knows the current PM roster.
    private func applyNewFeed(_ rawFeed: HuddleFeed) {
        linkState = .live
        lastRawFeed = rawFeed
        let merged = PromptRules.merging(rawFeed, prompts: lastPrompts)
        applyMergedFeed(merged)
        promptWatcher?.watch(sessionIds: PromptRules.sessionIds(in: merged))
    }

    /// The shared tail of both a server poll and a live prompt push (item 2): defect-4 filtering,
    /// `FeedDiff` against whatever is CURRENTLY displayed, then the per-item callbacks and the
    /// once-per-call `onPollEvents` (item 6) — called exactly once whether triggered by a poll or
    /// by `promptWatcher.onChange`, so a request surfaced early by a prompt push is never also
    /// re-announced (sound, popover, notification) by the next ordinary poll.
    private func applyMergedFeed(_ mergedFeed: HuddleFeed) {
        // Defect 4: forget ids the feed no longer lists, then hide any it still (stale-ly) does
        // before diffing — otherwise a request Johnny just answered can reappear as "new".
        answeredRequestIds = AnsweredRequestFilter.pruning(answeredRequestIds, stillListedIn: mergedFeed)
        let newFeed = AnsweredRequestFilter.removingAnswered(mergedFeed, answeredIds: answeredRequestIds)
        let diff = FeedDiff.diff(old: feed, new: newFeed)
        feed = newFeed
        assignColors()
        // Item 2: forget an expanded id once its request is gone for ANY reason (answered here,
        // in Slack, or resolved any other way) — ids are never reused, so this only prevents the
        // set from growing forever; it never un-blocks anything still actually open.
        let stillOpenRequestIds = Set(newFeed.groups.flatMap(\.agents).flatMap(\.requests).map(\.id))
        expandedCommandIds.formIntersection(stillOpenRequestIds)
        for request in diff.newRequests { onNewRequest(request) }
        for agentId in diff.finishedAgentIds {
            if let agent = agent(agentId) { onFinished(agent) }
        }
        onPollEvents(diff.newRequests.count, diff.finishedAgentIds.count)
    }

    // MARK: - Derived state

    var visibleGroups: [HuddleGroup] { GroupingRules.orderedGroups(feed, dismissedAt: dismissedAt) }
    var recentGroups: [HuddleGroup] { GroupingRules.recentGroups(visibleGroups, now: now()) }
    var doneEarlierGroups: [HuddleGroup] { GroupingRules.doneEarlierGroups(visibleGroups, now: now()) }
    var needsAttention: Bool { AttentionRules.needsAttention(feed) }
    /// Which robot the minimized icon shows right now.
    var mascot: Mascot { MascotRules.mascot(for: feed, dismissedAt: dismissedAt) }

    func group(_ id: String) -> HuddleGroup? { feed.groups.first { $0.id == id } }
    func agent(_ id: String) -> HuddleAgent? { feed.groups.flatMap(\.agents).first { $0.id == id } }

    /// Read-only access to the injected clock, for row-age display (G: "rows show their age once
    /// the feed is older than 30s", `LinkLineText.rowAge`).
    var currentTime: Double { now() }

    /// The age every row shows once the FEED is older than 30 s (D12); nil while it is fresh and
    /// always nil for demo data. Rows use this, never their own `updatedAt`.
    var staleAge: String? {
        linkState == .demo ? nil : LinkLineText.rowAge(updatedAt: feed.generatedAt, now: now())
    }

    /// Bound by `UI/Settings/SettingsScreen.swift`; persisted via `AppSettings`. Setting it also
    /// triggers `connectionChanged` (defect 8): Settings only ever calls this property's setter
    /// to save the URL, so the rebuild must happen right here, not wait on a call-site this
    /// store doesn't own.
    var dashboardURL: String {
        get { settings.dashboardURL }
        set {
            settings.dashboardURL = newValue
            connectionChanged()
        }
    }

    /// The explicit "Show demo team" switch (auth lane's need, swarm board 14:57:27): works both
    /// directions even with a dashboard URL saved — unlike the demo-by-default behaviour, this
    /// is a deliberate user choice, so it's allowed to override a saved URL where the legacy
    /// sign-out side effect (defect 8) is not. Triggers `connectionChanged` the same way
    /// `dashboardURL`'s setter does.
    var demoMode: Bool {
        get { settings.showDemoOverride }
        set {
            settings.showDemoOverride = newValue
            connectionChanged()
        }
    }

    /// Visible members of `agent`'s own group (B.4: the team screen hides crossed-off members).
    func teammates(of agent: HuddleAgent?) -> [HuddleAgent] {
        guard let agent, let group = group(agent.groupId) else { return [] }
        return GroupingRules.visibleAgents(group, dismissedAt: dismissedAt)
    }

    func visibleAgents(in group: HuddleGroup) -> [HuddleAgent] {
        GroupingRules.visibleAgents(group, dismissedAt: dismissedAt)
    }

    // MARK: - Navigation (B.5)

    func openGroup(_ group: HuddleGroup) { route = .team(groupId: group.id) }
    func openAgent(_ agent: HuddleAgent) { route = .agent(agentId: agent.id) }
    func openSettings() { route = .settings }

    /// From an agent: to its team, unless that group has only one member (then straight to the
    /// list — there is no team screen worth showing).
    func back() {
        guard case .agent(let agentId) = route, let agent = agent(agentId), let group = group(agent.groupId) else {
            route = .list
            return
        }
        route = NavigationRules.backFromAgentGoesToList(groupMemberCount: group.agents.count) ? .list : .team(groupId: group.id)
    }

    // MARK: - Cross off (B.4)

    /// Defect 13: dismissals are timestamped on the FEED's own clock (`generatedAt` — the VPS's,
    /// or in demo mode the demo feed's own build time), never the Mac's wall clock. `GroupingRules
    /// .isDismissed` compares this against `agent.updatedAt`, which also comes from the feed —
    /// comparing against a Mac timestamp there would drift and un-cross-off (or wrongly keep
    /// hidden) rows depending on Mac/VPS clock skew.
    func dismiss(_ group: HuddleGroup) {
        dismissedAt[group.id] = feed.generatedAt
    }

    func dismiss(_ agent: HuddleAgent) {
        dismissedAt[agent.id] = feed.generatedAt
        if case .agent(let agentId) = route, agentId == agent.id { back() }
    }

    // MARK: - Colours (B.9)

    /// Stable per-agent colour across list/team/detail; a group row uses its PM's colour
    /// (`GroupRow` passes the PM's id).
    func robotColor(for id: String) -> Color {
        let index = colorIndex[id] ?? (Color.robotIndex(for: id) % Color.robotPalette.count)
        return Color.robotPalette[index]
    }

    /// Defect 15 (D5): PM ids are assigned first, in list order, THEN members — so the four
    /// video rows land on blue/pink/orange/purple as in the reference video. The old code
    /// flattened every group's agents together (PM, its own member, next PM, its member, …), so
    /// a member could claim a palette slot before a later PM got to it.
    private func assignColors() {
        let groups = GroupingRules.recentGroups(GroupingRules.orderedGroups(feed, dismissedAt: dismissedAt), now: now())
        let pmIds = groups.compactMap(\.agents.first?.id)
        let memberIds = groups.flatMap { $0.agents.dropFirst().map(\.id) }
        colorIndex = ColorAssignment.assign(
            visibleIds: pmIds + memberIds, existing: colorIndex, hash: { Color.robotIndex(for: $0) }, paletteSize: Color.robotPalette.count
        )
    }

    // MARK: - Requests: queue (B.6), free text (B.7), answers (B.3)

    /// Defect 1: scoped to what's actually on screen — `.team(groupId)` searches ONLY that
    /// team's own agents, never the first request of any group; `.list` searches every visible
    /// group (its first requesting row is the one shown expanded inline).
    private func activeAgentForKeys() -> HuddleAgent? {
        switch route {
        case .agent(let agentId):
            return agent(agentId)
        case .team(let groupId):
            guard let group = group(groupId) else { return nil }
            return ActiveRequestRules.firstRequesting(in: visibleAgents(in: group))
        case .list:
            return ActiveRequestRules.firstRequesting(in: visibleGroups.flatMap(\.agents))
        case .settings:
            return nil
        }
    }

    func focusedRequest(for agent: HuddleAgent) -> HuddleRequest? {
        QueueRules.focusedRequest(for: agent, focusedId: focusedRequestIds[agent.id])
    }

    func queuePosition(of request: HuddleRequest, in agent: HuddleAgent) -> (index: Int, count: Int) {
        QueueRules.position(of: request, in: agent)
    }

    func moveInQueue(_ agent: HuddleAgent, by delta: Int) {
        guard let current = focusedRequest(for: agent) else { return }
        focusedRequestIds[agent.id] = QueueRules.moveInQueue(current: current, agent: agent, by: delta)
    }

    func picks(for request: HuddleRequest) -> Set<String> { picks[request.id] ?? [] }
    func otherAnswer(for request: HuddleRequest) -> String { otherAnswers[request.id] ?? "" }
    func setOtherAnswer(_ text: String, for request: HuddleRequest) { otherAnswers[request.id] = text }

    /// r4 integration item 2: the one place `expandedCommandIds` is ever written — `PermissionCard`
    /// calls this instead of keeping its own `@State`, so a card's Allow button and the Return
    /// key (`handleKey`'s `allow(_:)` call) can never see a different answer to "has he actually
    /// expanded this command".
    func setCommandExpanded(_ expanded: Bool, for request: HuddleRequest) {
        if expanded { expandedCommandIds.insert(request.id) } else { expandedCommandIds.remove(request.id) }
    }

    func toggleChoice(_ request: HuddleRequest, _ choice: String) {
        picks[request.id] = RequestRules.togglePick(picks[request.id] ?? [], multiSelect: request.multiSelect, choice: choice)
    }

    func canSend(_ request: HuddleRequest) -> Bool {
        RequestRules.canSend(request, picks: picks[request.id] ?? [], otherAnswer: otherAnswers[request.id] ?? "")
    }

    func answerOutcome(for request: HuddleRequest) -> AnswerOutcome? { answerOutcomes[request.id] }

    /// Defect 2: does nothing unless `AllowDenyRules.canAllow` says this request can actually be
    /// allowed this way (binding board contract), and never while an outcome for it is already
    /// `.sending` — the card's own button could otherwise fire this twice. r4 integration item 2:
    /// also never while `RequestRules.allowBlockedByUnseenCommand` says the command is still
    /// long and collapsed — both the Return key (`handleKey`, below) and `PermissionCard`'s own
    /// button go through this SAME guard via the SAME `expandedCommandIds` set, so they can never
    /// disagree about whether he has actually seen the whole command yet.
    func allow(_ request: HuddleRequest) {
        guard answerOutcomes[request.id] != .sending, AllowDenyRules.canAllow(request),
              !RequestRules.allowBlockedByUnseenCommand(request.summary, expanded: expandedCommandIds.contains(request.id))
        else { return }
        respond(request, answer: .choice("once"))
    }

    /// Defect 2: same guard, via `AllowDenyRules.canDeny`.
    func deny(_ request: HuddleRequest) {
        guard answerOutcomes[request.id] != .sending, AllowDenyRules.canDeny(request) else { return }
        respond(request, answer: .choice("deny"))
    }

    func sendAnswers(_ request: HuddleRequest) {
        guard answerOutcomes[request.id] != .sending, canSend(request) else { return }
        respond(request, answer: RequestRules.buildAnswer(request: request, picks: picks[request.id] ?? [], otherAnswer: otherAnswers[request.id] ?? ""))
    }

    /// No longer swallows errors with `try?` (B.3): `.sending` while in flight, `.sent(label)`
    /// on success (the row keeps the label for 2s, video frame 9), `.failed(message)` on error
    /// (the card and its picks stay so Johnny can retry, shown via `error.localizedDescription` —
    /// defect 6, never a raw `String(describing:)` enum name). In demo mode (no `responder`) the
    /// answer succeeds locally.
    private func respond(_ request: HuddleRequest, answer: RequestAnswer) {
        answerOutcomes[request.id] = .sending
        guard let responder else {
            applyAnsweredOutcome(request, answer: answer)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let receipt = try await responder.respond(to: request, with: answer)
                await MainActor.run {
                    switch receipt {
                    case .resolved: self.applyAnsweredOutcome(request, answer: answer)
                    case .alreadyResolved: self.applyAlreadyAnsweredOutcome(request)
                    }
                }
            } catch {
                await MainActor.run { self.answerOutcomes[request.id] = .failed(message: error.localizedDescription) }
            }
        }
    }

    private func applyAnsweredOutcome(_ request: HuddleRequest, answer: RequestAnswer) {
        answerOutcomes[request.id] = .sent(label: AnswerResultText.sentLabel(kind: request.kind, answer: answer))
        // Defect 4: remember this id so a stale re-listing on the next poll never counts as new.
        answeredRequestIds.insert(request.id)
        removeRequestFromFeed(request)
        picks[request.id] = nil
        otherAnswers[request.id] = nil
        clearOutcomeAfterTwoSeconds(request.id)
    }

    /// Item 5: `.alreadyResolved` (someone else — Slack, another client — answered it first) used
    /// to leave `.alreadyAnswered` on the card forever; nothing ever cleared it or removed the
    /// card, so it sat there after the request was already gone everywhere else. Now it behaves
    /// exactly like a card Johnny himself just sent: shown for 2s, then removed like a sent one,
    /// and its id is remembered the same way so a lagging poll can't bring it back as "new".
    private func applyAlreadyAnsweredOutcome(_ request: HuddleRequest) {
        answerOutcomes[request.id] = .alreadyAnswered
        answeredRequestIds.insert(request.id)
        removeRequestFromFeed(request)
        picks[request.id] = nil
        otherAnswers[request.id] = nil
        clearOutcomeAfterTwoSeconds(request.id)
    }

    private func clearOutcomeAfterTwoSeconds(_ requestId: String) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await MainActor.run { self?.answerOutcomes[requestId] = nil }
        }
    }

    /// Round-3 items 3/4: via the shared `AgentCopy.withRemainingRequests` (this used to
    /// hand-rebuild the agent itself, which dropped `sessionId` and stamped `updatedAt` with the
    /// Mac's own clock instead of keeping the feed's own — dismissals compare against the feed's
    /// clock, defect 13).
    private func removeRequestFromFeed(_ request: HuddleRequest) {
        feed = HuddleFeed(version: feed.version, generatedAt: feed.generatedAt, groups: feed.groups.map { group in
            HuddleGroup(id: group.id, title: group.title, slackUrl: group.slackUrl, agents: group.agents.map { agent in
                AgentCopy.withRemainingRequests(agent, removing: [request.id])
            })
        })
    }

    // MARK: - Keyboard (B.6, B.8)

    /// The card opens inline in the list row (video frame 8), so keys act on the first visible
    /// request when the route is `.list`/`.team`, not only `.agent` (scoped per defect 1). Escape
    /// is not a request key (left to the shell lane's panel-close handling). Defect 2: every key
    /// is ignored while that request's outcome is `.sending`, so nothing is sent twice.
    func handleKey(_ key: String) -> Bool {
        guard let agent = activeAgentForKeys(), let request = focusedRequest(for: agent) else { return false }
        guard answerOutcomes[request.id] != .sending else { return false }
        switch key {
        case "left":
            moveInQueue(agent, by: -1)
            return true
        case "right":
            moveInQueue(agent, by: 1)
            return true
        case "return":
            if request.kind == .question { sendAnswers(request) } else { allow(request) }
            return true
        case "d":
            guard request.kind == .permission else { return false }
            deny(request)
            return true
        default:
            guard let index = RequestRules.choiceIndex(forKey: key, choiceCount: request.choices.count) else { return false }
            toggleChoice(request, request.choices[index])
            return true
        }
    }

    // MARK: - Jump (B.10)

    /// Opens the agent's own Slack thread, else its group's, through an injected opener so tests
    /// and CI open nothing.
    func jump(to agent: HuddleAgent) {
        guard let urlString = agent.slackUrl ?? group(agent.groupId)?.slackUrl, let url = URL(string: urlString) else { return }
        jumpOpener(url)
    }
}

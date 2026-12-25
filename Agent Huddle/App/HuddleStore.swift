import Foundation

/// Navigation within the panel (D4: list -> group team -> agent detail), plus Settings.
enum HuddleRoute: Equatable {
    case list
    case team(groupId: String)
    case agent(agentId: String)
    case settings
}

/// The app's single source of truth. PM-owned: lanes read it and call its methods, never edit
/// it — if a lane needs something this file doesn't expose, that is a scaffold defect to report,
/// not a lane edit (xcode-project-from-linux skill, "parallel lanes on one Xcode repo").
@MainActor
final class HuddleStore: ObservableObject {
    @Published var feed: HuddleFeed
    @Published var linkState: LinkState
    @Published var route: HuddleRoute = .list
    @Published var dismissedIds: Set<String> = []
    /// requestId -> questionId -> picked option labels / free text.
    @Published var picks: [String: [String: [String]]] = [:]
    @Published var denyNotes: [String: String] = [:]
    @Published var soundOn = true
    @Published var compact = false

    /// Set by the app delegate; calling it closes the popover (shell lane owns the real panel).
    var closePopover: () -> Void = {}
    /// Set by the app delegate; called whenever a request starts needing attention.
    var onNewRequest: (HuddleRequest) -> Void = { _ in }

    private let responder: RequestResponder?
    private let now: () -> Double

    init(responder: RequestResponder? = nil, now: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.responder = responder
        self.now = now
        if let variant = DemoTeam.envVariant {
            feed = DemoTeam.feed(now: now(), variant: variant == "1" ? nil : variant)
            linkState = .demo
        } else {
            feed = HuddleFeed(version: 1, generatedAt: now(), groups: [])
            linkState = .signedOut
        }
    }

    // MARK: - Derived state

    var visibleGroups: [HuddleGroup] { GroupingRules.orderedGroups(feed, dismissedIds: dismissedIds) }
    var recentGroups: [HuddleGroup] { GroupingRules.recentGroups(visibleGroups, now: now()) }
    var doneEarlierGroups: [HuddleGroup] { GroupingRules.doneEarlierGroups(visibleGroups, now: now()) }
    var needsAttention: Bool { AttentionRules.needsAttention(feed) }

    func group(_ id: String) -> HuddleGroup? { feed.groups.first { $0.id == id } }
    func agent(_ id: String) -> HuddleAgent? { feed.groups.flatMap(\.agents).first { $0.id == id } }

    func teammates(of agent: HuddleAgent?) -> [HuddleAgent] {
        guard let agent, let group = group(agent.groupId) else { return [] }
        return group.agents
    }

    // MARK: - Navigation

    func openGroup(_ group: HuddleGroup) { route = .team(groupId: group.id) }
    func openAgent(_ agent: HuddleAgent) { route = .agent(agentId: agent.id) }
    func openSettings() { route = .settings }
    func back() { route = .list }

    // MARK: - Row actions (D7)

    func dismiss(_ agent: HuddleAgent) { dismissedIds.insert(agent.id) }

    /// Jump to the agent's Slack thread. No-op stub: the feed/shell lanes wire the real
    /// `NSWorkspace.open(agent's slackUrl / its group's slackUrl)`.
    func jump(to agent: HuddleAgent) {}

    // MARK: - Requests (D6)

    func canSend(_ request: HuddleRequest) -> Bool {
        RequestRules.canSend(request, picks: picks[request.id] ?? [:])
    }

    func toggleOption(_ request: HuddleRequest, _ question: HuddleQuestion, _ label: String) {
        picks[request.id] = RequestRules.togglePick(picks[request.id] ?? [:], question: question, optionLabel: label)
    }

    func allow(_ request: HuddleRequest) { respond(request, answer: .allow) }
    func deny(_ request: HuddleRequest) { respond(request, answer: .deny(note: denyNotes[request.id])) }
    func sendAnswers(_ request: HuddleRequest) { respond(request, answer: RequestRules.buildAnswer(picks: picks[request.id] ?? [:])) }

    /// No-op unless a `RequestResponder` was injected (answer lane wires the real `AnswerSocket`).
    private func respond(_ request: HuddleRequest, answer: RequestAnswer) {
        guard let responder else { return }
        Task { try? await responder.respond(to: request, with: answer) }
    }

    // MARK: - Keyboard

    /// Pure dispatch for the keys the video shows (return/d/1-9); the shell lane's `KeyMonitor`
    /// calls this for every keydown while the panel is focused.
    func handleKey(_ key: String) -> Bool {
        guard case .agent(let agentId) = route, let agent = agent(agentId), let request = agent.requests.first else { return false }
        switch key {
        case "return":
            if request.kind == .question { sendAnswers(request) } else { allow(request) }
            return true
        case "d":
            guard request.kind != .question else { return false }
            deny(request)
            return true
        default:
            guard let index = RequestRules.optionIndex(forKey: key),
                  let question = request.questions.first, index < question.options.count else { return false }
            toggleOption(request, question, question.options[index].label)
            return true
        }
    }
}

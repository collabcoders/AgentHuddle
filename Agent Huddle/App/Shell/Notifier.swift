import AppKit
import UserNotifications

/// Abstraction over `UNUserNotificationCenter` so `Notifier` never has to touch the real class
/// directly — `UNUserNotificationCenter.current()` traps when called from an unbundled test
/// process. The real center conforms for free (matching method signatures); tests inject a fake.
protocol NotificationCentering: AnyObject {
    func requestAuthorization(options: UNAuthorizationOptions, completionHandler: @escaping (Bool, Error?) -> Void)
    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: ((Error?) -> Void)?)
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: NotificationCentering {}

/// macOS notification fallback when the panel can't show itself (D11, `AttentionRules`), and the
/// "an agent finished" notification. Decisions (what the body says, which ids to withdraw) all
/// come from `AttentionRules`; this file only does the AppKit/UserNotifications plumbing.
///
/// Permission is asked the first time there is something to notify — never at launch. The real
/// center is only ever reached lazily, and never at all when `HUDDLE_CI_HEADLESS`,
/// `HUDDLE_SNAPSHOT_DIR` or an XCTest run is detected (`AppDelegate` already returns before
/// constructing a `Notifier` in the first two cases; this check is the second line of defence and
/// is what keeps a direct `Notifier()` construction from ever calling the trapping
/// `UNUserNotificationCenter.current()` in a test binary). Tests that want to exercise `notify`/
/// `removeAnswered` construct `Notifier` with the designated initializer and their own fake
/// `NotificationCentering`, bypassing this gate entirely.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let store: HuddleStore
    private let openAgent: (String) -> Void
    private let centerProvider: () -> NotificationCentering?
    /// Ids of notifications this instance has posted and not yet withdrawn (`AttentionRules.idsToWithdraw`).
    private var deliveredIds = Set<String>()
    /// Round-3 item 5: a plain `askedPermission` bool conflated "the question was ASKED" with
    /// "the question was ANSWERED" — it flipped true the instant the first `post` called
    /// `requestAuthorization`, so a second request arriving while the OS dialog was still on
    /// screen took the "already asked" branch and posted immediately, before the grant (or
    /// refusal) actually arrived, racing (and usually losing to) the real permission state.
    private enum PermissionState { case unknown, asking, granted, denied }
    private var permissionState: PermissionState = .unknown
    /// Notifications queued while `permissionState == .asking`; flushed (all posted) once
    /// granted, dropped entirely (none posted) once denied. `removeAnswered` also prunes this —
    /// a request answered while its notification was still queued must never be posted once the
    /// grant finally arrives.
    private var pendingNotifications: [UNNotificationRequest] = []

    private static var isHeadless: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["HUDDLE_CI_HEADLESS"] != nil || env["HUDDLE_SNAPSHOT_DIR"] != nil { return true }
        return NSClassFromString("XCTestCase") != nil
    }

    convenience init(store: HuddleStore, openAgent: @escaping (String) -> Void) {
        self.init(store: store, openAgent: openAgent, centerProvider: {
            Notifier.isHeadless ? nil : UNUserNotificationCenter.current()
        })
    }

    init(store: HuddleStore, openAgent: @escaping (String) -> Void, centerProvider: @escaping () -> NotificationCentering?) {
        self.store = store
        self.openAgent = openAgent
        self.centerProvider = centerProvider
        super.init()
        if let center = centerProvider() as? UNUserNotificationCenter {
            center.delegate = self
        }
    }

    /// A permission or question prompt waiting on Johnny: posts the agent's title and what it
    /// needs (`AttentionRules.notificationBody` — at most 80 characters of a command/question,
    /// never the full thing). No Allow/Deny action on the notification in v1: he has to open the
    /// app and see the whole command before acting, so no `UNNotificationCategory` is registered.
    func notify(_ request: HuddleRequest) {
        guard let center = centerProvider() else { return }
        let content = UNMutableNotificationContent()
        content.title = store.agent(request.agentId)?.title ?? "Agent Huddle"
        content.body = AttentionRules.notificationBody(for: request)
        content.userInfo = ["agentId": request.agentId]
        post(UNNotificationRequest(identifier: request.id, content: content, trigger: nil), on: center)
        deliveredIds.insert(request.id)
    }

    /// The "an agent finished" notification (D11).
    func notifyFinished(_ agent: HuddleAgent) {
        guard let center = centerProvider() else { return }
        let content = UNMutableNotificationContent()
        content.title = agent.title
        content.body = "Finished"
        content.userInfo = ["agentId": agent.id]
        let identifier = "finished-\(agent.id)-\(agent.updatedAt)"
        post(UNNotificationRequest(identifier: identifier, content: content, trigger: nil), on: center)
    }

    /// Withdraws notifications whose request is gone (answered elsewhere, e.g. in Slack). Called
    /// on every store change, so it must do nothing when nothing was posted — guarded before
    /// `AttentionRules.idsToWithdraw` even runs, so an empty `deliveredIds` never touches the
    /// notification center.
    func removeAnswered() {
        guard !deliveredIds.isEmpty, let center = centerProvider() else { return }
        let stillOpen = Set(store.feed.groups.flatMap(\.agents).flatMap(\.requests).map(\.id))
        let gone = AttentionRules.idsToWithdraw(delivered: deliveredIds, stillOpenRequestIds: stillOpen)
        guard !gone.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: Array(gone))
        deliveredIds.subtract(gone)
        // Item 5: a request answered while its notification was still queued (permission not yet
        // resolved) must never be posted once the grant finally arrives.
        pendingNotifications.removeAll { gone.contains($0.identifier) }
    }

    /// Item 7's race fix (the very first notification must wait for the real grant) plus item 5
    /// (a SECOND notification arriving while that first grant is still pending must queue, not
    /// post immediately and lose the race itself): `.unknown` asks and queues; `.asking` just
    /// queues (the first call's `requestAuthorization` completion flushes everything queued);
    /// `.granted` posts straight away; `.denied` never posts again, ever, this session.
    private func post(_ notificationRequest: UNNotificationRequest, on center: NotificationCentering) {
        switch permissionState {
        case .granted:
            center.add(notificationRequest, withCompletionHandler: nil)
        case .denied:
            break
        case .asking:
            pendingNotifications.append(notificationRequest)
        case .unknown:
            permissionState = .asking
            pendingNotifications.append(notificationRequest)
            center.requestAuthorization(options: [.alert]) { [weak self] granted, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.permissionState = granted ? .granted : .denied
                    let queued = self.pendingNotifications
                    self.pendingNotifications = []
                    guard granted else { return }
                    for queuedRequest in queued {
                        center.add(queuedRequest, withCompletionHandler: nil)
                    }
                }
            }
        }
    }

    /// Clicking a notification opens that agent — the only action available (no Allow button).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let agentId = response.notification.request.content.userInfo["agentId"] as? String ?? ""
        Task { @MainActor in
            self.openAgent(agentId)
            completionHandler()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}

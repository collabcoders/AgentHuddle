import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@main
struct AgentHuddleApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// Round-2 defect 6: `SessionControllerError.notSignedIn` (auth lane's file, frozen) maps to
/// `LinkState.signedOut` through the `SignedOutError` protocol (`Core/Store/PollingRules.swift`)
/// via this extension — added here, in the app delegate's own file, so the auth lane's file
/// never needs to know this protocol exists.
extension SessionControllerError: SignedOutError {}

/// Menu-bar entry point: a status item + a transient popover holding `HuddleRoot`. No Dock icon
/// (`LSUIElement` in Info.plist + `.accessory` here). Round 2 (item C): `showAttention` never
/// steals keyboard focus and never yanks Johnny off a request he's already looking at; it opens
/// the LIST (D4's inline card), not the detail screen; the real ⌃⌥A hotkey constants; the status
/// item is the MIT `robotGlyph` template image (lime when attention is needed); real services
/// (`KeychainTokenStore`/`FeedClient`/`AnswerSocket`) are constructed from `AppSettings` once
/// demo mode is off and a dashboard URL is saved.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private(set) var store: HuddleStore!
    private var settings: AppSettings!
    private var sessionController: SessionController!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var cancellables = Set<AnyCancellable>()
    private var hotKey: HotKey?
    private let keyMonitor = KeyMonitor()
    private var notifier: Notifier?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let dir = ProcessInfo.processInfo.environment["HUDDLE_SNAPSHOT_DIR"] {
            // Snapshot mode (section 6): no status item, no popover shown on screen —
            // `SnapshotRunner` renders every screen offscreen and calls `exit()` itself.
            SnapshotRunner.run(outputDir: dir)
            return
        }
        if ProcessInfo.processInfo.environment["HUDDLE_CI_HEADLESS"] != nil {
            // CI's "App opens" check (ci.yml): prove the binary launches and keeps running with
            // ZERO on-screen footprint — no status item, no popover, no Dock icon, no sound, no
            // permission prompt. The runner is Johnny's own Mac; CI must stay invisible to him.
            return
        }

        let settings = AppSettings()
        self.settings = settings
        let tokenStore = KeychainTokenStore()
        let sessionController = SessionController(tokenStore: tokenStore, settings: settings)
        self.sessionController = sessionController

        let (feedSource, responder) = buildServices()
        store = HuddleStore(settings: settings, feedSource: feedSource, responder: responder, jumpOpener: BrowserOpener.open)
        sessionController.onStateChange = { [weak self] state in self?.store.linkState = state }
        store.signInAction = { [weak self, sessionController] in
            await sessionController.signIn()
            self?.store.connectionChanged()
        }
        store.signOutAction = { [weak self, sessionController] in
            sessionController.signOut()
            self?.store.connectionChanged()
        }
        // Defect 8: rebuilds the feed/answer services from the now-current `AppSettings` and
        // swaps them into the SAME store — no restart needed after saving a URL or signing
        // in/out. `HuddleStore.dashboardURL`'s own setter already calls this too.
        store.connectionChanged = { [weak self] in
            guard let self else { return }
            let (feedSource, responder) = self.buildServices()
            self.store.configure(feedSource: feedSource, responder: responder)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        statusItem.button?.imagePosition = .imageLeading

        let host = NSHostingController(rootView: HuddleRoot().environmentObject(store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        popover.appearance = NSAppearance(named: .darkAqua)
        // Defect 9: the popover can close itself (an outside click, `.transient`'s own
        // behaviour) without ever calling `setPanelOpen(false)`, which silently left the feed
        // loop polling at the fast (panel-open) interval forever. This is the only reliable way
        // to hear about that close.
        popover.delegate = self

        store.closePopover = { [weak self] in self?.popover.performClose(nil) }
        store.onNewRequest = { [weak self] request in self?.showAttention(for: request) }
        store.onFinished = { [weak self] agent in self?.handleFinished(agent) }
        notifier = Notifier(store: store) { [weak self] agentId in self?.openFromNotification(agentId: agentId) }

        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateButton()
                self?.notifier?.removeAnswered()
            }
            .store(in: &cancellables)
        updateButton()
        store.start()

        // The real ⌃⌥A constants (D2); `HotKey`'s own Carbon registration is the shell lane's.
        hotKey = HotKey(keyCode: kVK_ANSI_A, modifiers: controlKey | optionKey) { [weak self] in
            DispatchQueue.main.async { self?.hotKeyPressed() }
        }
        keyMonitor.start { [weak self] event in
            guard let self, self.popover.isShown else { return false }
            // Defect 3 (MIT `handleKeyDown`): typing in a text field (the free-text "Other
            // answer…"/dashboard-URL fields) must never trigger a shortcut — "d" denying and
            // digits picking options while Johnny is mid-sentence. A focused `NSTextField`'s
            // editor IS an `NSTextView` (the field editor), so checking the first responder's
            // type catches every text field in the panel. Likewise ⌘/⌃/⌥ combinations are left
            // to the system (e.g. ⌘C copy) rather than swallowed as a shortcut.
            let firstResponder = self.popover.contentViewController?.view.window?.firstResponder
            let textView = firstResponder as? NSTextView
            let hasAppKitModifier = !event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            let keyName = self.keyName(for: event)
            if keyName == "escape" {
                // Defect 3: Escape with text typed keeps the field (lets the field editor itself
                // handle it); only an EMPTY field (or no field focused) closes the panel.
                if let textView, !textView.string.isEmpty { return false }
                self.popover.performClose(nil)
                self.store.setPanelOpen(false)
                return true
            }
            if textView != nil || hasAppKitModifier { return false }
            return self.store.handleKey(keyName)
        }
    }

    /// Defect 8: built fresh from `AppSettings`/`SessionController` every time the connection
    /// might have changed (launch, URL save, sign in/out, demo-override toggle) — demo mode (no
    /// URL yet, or the explicit `showDemoOverride` switch) or `HUDDLE_DEMO` means no services at
    /// all (demo/signed-out, decided by `HuddleStore.resetFeedForCurrentConnection`).
    private func buildServices() -> (FeedSource?, RequestResponder?) {
        guard DemoTeam.envVariant == nil, !settings.showDemoOverride,
              !settings.dashboardURL.isEmpty, let baseURL = URL(string: settings.dashboardURL) else {
            return (nil, nil)
        }
        let feedClient = FeedClient(baseURL: baseURL, transport: URLSessionTransport()) { [sessionController] in
            try await sessionController.validAccessToken()
        }
        let answerSocket = AnswerSocket()
        return (feedClient, answerSocket)
    }

    private func openFromNotification(agentId: String) {
        store.route = .agent(agentId: agentId)
        guard let button = statusItem.button else { return }
        if !popover.isShown { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
        PanelFocus.focus(popover)
        store.setPanelOpen(popover.isShown)
    }

    /// D2: never takes keyboard focus (no `PanelFocus.focus` here) and never changes the screen
    /// if Johnny is already looking at an open request. D11: when the menu bar is hidden
    /// (a full-screen app is in front), notify only — never open the panel then.
    private func showAttention(for request: HuddleRequest) {
        guard NSMenu.menuBarVisible() else {
            notifier?.notify(request)
            return
        }
        // Defect 10: only when sound is on (`AttentionRules` is the home of this family of
        // rules; the old code played the sound unconditionally, ignoring the setting entirely).
        if store.soundOn { Sound.playAttention() }
        if popover.isShown {
            if !isCurrentlyShowingAnOpenRequest() { store.route = .list }
            return
        }
        // Opens the LIST with the asking row expanded inline (D4/video frame 8) — never the
        // detail screen.
        store.route = .list
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        store.setPanelOpen(true)
    }

    /// Defect 10: the sound still plays regardless of whether the panel is visible (same as
    /// `showAttention`'s own sound), but the finished NOTIFICATION only goes out when the menu
    /// bar is hidden (D11) — the panel itself already shows a finished row when it's visible.
    private func handleFinished(_ agent: HuddleAgent) {
        if store.soundOn { Sound.playAttention() }
        guard !NSMenu.menuBarVisible() else { return }
        notifier?.notifyFinished(agent)
    }

    /// `.list`/`.team` always show their matching requests inline (D4), so only `.agent` needs
    /// an explicit check for whether it's still showing an open request.
    private func isCurrentlyShowingAnOpenRequest() -> Bool {
        switch store.route {
        case .list, .team:
            return true
        case .agent(let agentId):
            return store.agent(agentId)?.requests.isEmpty == false
        case .settings:
            return false
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            store.setPanelOpen(false)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            PanelFocus.focus(popover)
            store.setPanelOpen(true)
        }
    }

    /// Defect 11 (MIT `hotKeyPressed`): ⌃⌥A is NOT a plain toggle — pressed while the panel is
    /// open but unfocused (e.g. Johnny clicked back into another app) it gives the panel focus
    /// rather than closing something he wasn't even looking at; it only closes when the panel
    /// is both open AND focused. Opening it from scratch always focuses it (same as a manual
    /// click, `togglePopover`).
    private func hotKeyPressed() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            if panelHasFocus() {
                popover.performClose(nil)
                store.setPanelOpen(false)
            } else {
                PanelFocus.focus(popover)
            }
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            PanelFocus.focus(popover)
            store.setPanelOpen(true)
        }
    }

    private func panelHasFocus() -> Bool {
        popover.contentViewController?.view.window?.isKeyWindow ?? false
    }

    /// Defect 9: `NSPopoverDelegate` — the only reliable way to hear that the popover closed
    /// itself (outside click, `.transient` behaviour) rather than through `togglePopover`.
    func popoverDidClose(_ notification: Notification) {
        store.setPanelOpen(false)
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let count = store.recentGroups.count
        button.image = robotGlyph(alert: store.needsAttention)
        button.title = count > 0 ? " \(count)" : ""
        button.contentTintColor = store.needsAttention ? NSColor(red: 0.85, green: 0.96, blue: 0.36, alpha: 1) : nil
    }

    /// Ported verbatim from the MIT reference's `main.swift` (`oss-ref/Sources/AgentHuddle/main.swift:170-188`).
    private func robotGlyph(alert: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
            NSColor.black.setFill()
            let body = NSBezierPath(roundedRect: NSRect(x: 2, y: 1, width: 12, height: 11), xRadius: 2.5, yRadius: 2.5)
            body.fill()
            NSColor.clear.setFill()
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(rect: NSRect(x: 5, y: 4, width: 1.8, height: 3)).fill()
            NSBezierPath(rect: NSRect(x: 9.2, y: 4, width: 1.8, height: 3)).fill()
            NSBezierPath(rect: NSRect(x: 6, y: 8.6, width: 4, height: 1.2)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(rect: NSRect(x: 4.5, y: 12, width: 2, height: 3)).fill()
            NSBezierPath(rect: NSRect(x: 9.5, y: 12, width: 2, height: 3)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func keyName(for event: NSEvent) -> String {
        let named: [UInt16: String] = [36: "return", 76: "return", 123: "left", 124: "right", 53: "escape"]
        return named[event.keyCode] ?? (event.charactersIgnoringModifiers ?? "").lowercased()
    }
}

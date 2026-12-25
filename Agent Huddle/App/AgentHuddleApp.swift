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

/// Menu-bar entry point: a status item + a transient popover holding `HuddleRoot`. No Dock icon
/// (`LSUIElement` in Info.plist + `.accessory` here). Round 2 (item C): `showAttention` never
/// steals keyboard focus and never yanks Johnny off a request he's already looking at; it opens
/// the LIST (D4's inline card), not the detail screen; the real ⌃⌥A hotkey constants; the status
/// item is the MIT `robotGlyph` template image (lime when attention is needed); real services
/// (`KeychainTokenStore`/`FeedClient`/`AnswerSocket`) are constructed from `AppSettings` once
/// demo mode is off and a dashboard URL is saved.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var store: HuddleStore!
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
        let tokenStore = KeychainTokenStore()
        let sessionController = SessionController(tokenStore: tokenStore, settings: settings)
        self.sessionController = sessionController

        if !settings.demoMode, !settings.dashboardURL.isEmpty, let baseURL = URL(string: settings.dashboardURL) {
            let feedClient = FeedClient(baseURL: baseURL, transport: URLSessionTransport()) { [sessionController] in
                try await sessionController.validAccessToken()
            }
            let answerSocket = AnswerSocket()
            store = HuddleStore(settings: settings, feedSource: feedClient, responder: answerSocket, jumpOpener: BrowserOpener.open)
        } else {
            store = HuddleStore(settings: settings, jumpOpener: BrowserOpener.open)
        }
        sessionController.onStateChange = { [weak self] state in self?.store.linkState = state }
        store.signInAction = { [sessionController] in await sessionController.signIn() }
        store.signOutAction = { [sessionController] in sessionController.signOut() }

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
            DispatchQueue.main.async { self?.togglePopover() }
        }
        keyMonitor.start { [weak self] event in
            guard let self, self.popover.isShown else { return false }
            return self.store.handleKey(self.keyName(for: event))
        }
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
        Sound.playAttention()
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

    private func handleFinished(_ agent: HuddleAgent) {
        Sound.playAttention()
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

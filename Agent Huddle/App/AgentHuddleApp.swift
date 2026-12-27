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
        // `NSApplication.delegate` is weak: an optimized build may free it before `run()`.
        withExtendedLifetime(delegate) { app.run() }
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
    private let panelAnchor = PanelAnchor()
    private var cancellables = Set<AnyCancellable>()
    private var hotKey: HotKey?
    private let keyMonitor = KeyMonitor()
    private var notifier: Notifier?
    /// The floating window/minimized-icon surfaces, built once `store`/`settings` exist.
    private var panelController: FloatingPanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let opensPanel: Bool
        switch LaunchRules.mode(environment: ProcessInfo.processInfo.environment) {
        case .snapshots(let dir):
            // Snapshot mode (section 6): no status item, no popover shown on screen —
            // `SnapshotRunner` renders every screen offscreen and calls `exit()` itself.
            SnapshotRunner.run(outputDir: dir)
            return
        case .headless:
            // CI's "App opens" check (ci.yml): prove the binary launches and keeps running with
            // ZERO on-screen footprint — no status item, no popover, no Dock icon, no sound, no
            // permission prompt. The runner is Johnny's own Mac; CI must stay invisible to him.
            // The unit-test host counts too: it runs as him, with his saved dashboard and Keychain.
            return
        case .normal(let opens):
            opensPanel = opens
        }

        NSApp.mainMenu = EditMenu.make()

        let settings = AppSettings()
        self.settings = settings
        let tokenStore = KeychainTokenStore()
        let sessionController = SessionController(tokenStore: tokenStore, settings: settings)
        self.sessionController = sessionController

        let (feedSource, responder, promptWatcher) = buildServices()
        store = HuddleStore(settings: settings, feedSource: feedSource, responder: responder, promptWatcher: promptWatcher, jumpOpener: BrowserOpener.open)
        sessionController.onStateChange = { [weak self] state in self?.store.linkState = state }
        panelController = FloatingPanelController(settings: settings, store: store)
        panelController.onModeChanged = { [weak self] mode in
            guard let self else { return }
            // `setPanelOpen(true)` while the window OR the icon is visible, so the icon
            // reacts within about 3s; going back to `.closed` is each closer's own job (so a
            // late `popoverDidClose` after a break-off never undoes it — see that delegate
            // method below).
            if mode != .closed { self.store.setPanelOpen(true) }
        }
        panelController.startObservingScreenChanges()
        store.signInAction = { [weak self, sessionController] in
            guard let self else { return }
            // Item 1: `isSigningIn` is the explicit signal `HuddleStore.poll()` checks instead of
            // ever reading `linkState` for this — `.connecting` alone doesn't mean a sign-in is
            // running (board contract, queen 17:51). A count, not a flag: `beginSignIn`/
            // `endSignIn` nest correctly even if a cancelled attempt's cleanup runs after a new
            // one already began.
            self.store.beginSignIn()
            await sessionController.signIn()
            self.store.endSignIn()
            // Item 1: only a SUCCESSFUL sign-in may rebuild services — this used to run
            // unconditionally and wiped out a failed/cancelled sign-in's error sentence the
            // instant `signIn()` returned. `onStateChange(.live)` (the only state `signIn()`
            // reports on success) already updated `store.linkState` synchronously by here.
            if self.store.linkState == .live {
                self.store.connectionChanged()
            }
        }
        store.signOutAction = { [weak self, sessionController] in
            sessionController.signOut()
            self?.store.connectionChanged()
        }
        // r4 integration item 5: the same `sessionController.signOut()`, but deliberately WITHOUT
        // the `connectionChanged()` rebuild — `SettingsScreen.saveURL()`'s origin-change branch
        // needs this one, since `store.dashboardURL`'s own setter (right after it, same call)
        // already triggers the one rebuild that matters (for the NEW origin).
        store.signOutWithoutRebuild = { [sessionController] in
            sessionController.signOut()
        }
        // Defect 8: rebuilds the feed/answer services from the now-current `AppSettings` and
        // swaps them into the SAME store — no restart needed after saving a URL or signing
        // in/out. `HuddleStore.dashboardURL`'s own setter already calls this too.
        store.connectionChanged = { [weak self] in
            guard let self else { return }
            let (feedSource, responder, promptWatcher) = self.buildServices()
            self.store.configure(feedSource: feedSource, responder: responder, promptWatcher: promptWatcher)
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

        store.closePopover = { [weak self] in self?.closePanel() }
        store.openAsWindow = { [weak self] in self?.breakOffToWindow() }
        store.minimizeWindow = { [weak self] in
            self?.panelController.minimizeWindow()
        }
        store.windowDragEnded = { [weak self] in self?.panelController.windowDidFinishDragging() }
        store.windowContentHeightChanged = { [weak self] height in self?.panelController.contentHeightChanged(height) }
        store.onNewRequest = { [weak self] request in self?.showAttention(for: request) }
        store.onFinished = { [weak self] agent in self?.handleFinished(agent) }
        // Item 6: the sound decision is made ONCE PER POLL (`AttentionRules.soundToPlay`), not
        // once per event — `showAttention`/`handleFinished` below are for per-item UI effects
        // only (opening the panel, a notification) and never touch `Sound` themselves, so several
        // new requests or finishes arriving in the same poll still play at most one sound, and a
        // finished agent plays `playFinished()` (it used to incorrectly reuse `playAttention()`,
        // the "needs you" sound, via `handleFinished`).
        store.onPollEvents = { [weak self] newRequestCount, finishedAgentCount in
            guard let self, let sound = AttentionRules.soundToPlay(
                newRequestCount: newRequestCount, finishedAgentCount: finishedAgentCount, soundOn: self.store.soundOn
            ) else { return }
            switch sound {
            case .needsYou: Sound.playAttention()
            case .finished: Sound.playFinished()
            }
        }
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
            guard let self else { return false }
            // The key monitor now also acts on the floating WINDOW (never the icon, which
            // can't become key at all) when it is actually key — the popover path is unchanged.
            let keyWindow: NSWindow?
            if self.popover.isShown {
                keyWindow = self.popover.contentViewController?.view.window
            } else if let windowSurface = self.panelController.keyEventWindow, windowSurface.isKeyWindow {
                keyWindow = windowSurface
            } else {
                keyWindow = nil
            }
            guard let keyWindow else { return false }
            // Defect 3 (MIT `handleKeyDown`): typing in a text field (the free-text "Other
            // answer…"/dashboard-URL fields) must never trigger a shortcut — "d" denying and
            // digits picking options while Johnny is mid-sentence. A focused `NSTextField`'s
            // editor IS an `NSTextView` (the field editor), so checking the first responder's
            // type catches every text field in the panel. Likewise ⌘/⌃/⌥ combinations are left
            // to the system (e.g. ⌘C copy) rather than swallowed as a shortcut.
            let firstResponder = keyWindow.firstResponder
            let textView = firstResponder as? NSTextView
            let hasAppKitModifier = !event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            let keyName = self.keyName(for: event)
            if keyName == "escape" {
                // Defect 3: Escape with text typed keeps the field (lets the field editor itself
                // handle it); only an EMPTY field (or no field focused) acts.
                if let textView, !textView.string.isEmpty { return false }
                // Esc in the window minimizes it (same guard as the popover's own close);
                // the popover keeps its existing close behaviour.
                if self.popover.isShown {
                    self.popover.performClose(nil)
                    self.store.setPanelOpen(false)
                } else if PanelPlacement.escMinimizesWindow(mode: self.panelController.mode) {
                    self.panelController.minimizeWindow()
                }
                return true
            }
            if textView != nil || hasAppKitModifier { return false }
            return self.store.handleKey(keyName)
        }

        if opensPanel {
            // Launching has to show something: the icon alone is easy to miss, and macOS may hide
            // it. The short wait lets the menu bar place the icon first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.restoreOnLaunch() }
        }
    }

    /// Reopens exactly how the panel was left (popover, window or icon); `HUDDLE_BACKGROUND`
    /// already short-circuited `opensPanel` to false before this is ever scheduled. Reads the
    /// SAVED mode directly (`settings.panelMode`) — `panelController.mode` always starts
    /// `.closed` until this runs.
    private func restoreOnLaunch() {
        switch PanelPlacement.launchAction(mode: settings.panelMode, opensPanel: true) {
        case .showNothing:
            break
        case .openPopover:
            openPanel()
        case .showWindow, .showIcon:
            // Johnny could have clicked the tray icon himself during the short wait before this
            // ran, opening the popover — close it first so the window/icon doesn't open as a
            // second surface alongside it.
            if popover.isShown { popover.performClose(nil) }
            panelController.restoreOnLaunch()
        }
    }

    /// Opening the app again (Finder, Spotlight) while it runs shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if store != nil { bringToFront() }
        return false
    }

    private func openPanel() {
        if !popover.isShown { panelAnchor.show(popover, from: statusItem.button) }
        PanelFocus.focus(popover)
        store.setPanelOpen(popover.isShown)
    }

    /// Tray icon click / reopening the app / clicking a notification — all three bring
    /// whichever surface is active to the front the same way.
    private func bringToFront() {
        switch PanelPlacement.bringToFrontAction(mode: panelController.mode) {
        case .openPopover:
            openPanel()
        case .expandFromIcon:
            panelController.expandFromIcon()
        case .focusWindow:
            panelController.focusWindow()
        }
    }

    /// Closes the popover and opens the window in the same on-screen place the popover's
    /// CONTENT had (not the popover window's own frame, which includes the arrow).
    private func breakOffToWindow() {
        let popoverFrame = popoverContentScreenFrame() ?? CGRect(x: 0, y: 0, width: 340, height: 400)
        popover.performClose(nil)
        panelAnchor.release()
        panelController.openAsWindow(popoverFrame: popoverFrame)
    }

    /// The popover content view's own frame, converted to screen coordinates — deliberately NOT
    /// `popover.contentViewController?.view.window?.frame`, which is the popover's window and
    /// includes the arrow.
    private func popoverContentScreenFrame() -> CGRect? {
        guard let view = popover.contentViewController?.view, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// The X always calls this — routes to whichever surface (popover, window, icon) is
    /// actually open. The window/icon path sets `setPanelOpen(false)` itself (there is no
    /// `NSPopoverDelegate`-style callback for a plain `NSPanel` close); the popover path reuses
    /// the existing `popoverDidClose` plumbing.
    private func closePanel() {
        if panelController.mode != .closed {
            panelController.close()
            store.setPanelOpen(false)
        } else if popover.isShown {
            popover.performClose(nil)
        }
    }

    /// Defect 8: built fresh from `AppSettings`/`SessionController` every time the connection
    /// might have changed (launch, URL save, sign in/out, demo-override toggle) — demo mode (no
    /// URL yet, or the explicit `showDemoOverride` switch) or `HUDDLE_DEMO` means no services at
    /// all (demo/signed-out, decided by `HuddleStore.resetFeedForCurrentConnection`). Item 1: the
    /// real `AnswerSocket(baseURL:tokenProvider:)` (was the never-sending no-arg stub) and
    /// `FeedClient(refreshedTokenProvider:)` (so a 401's retry uses a forced refresh, not the
    /// token the server just refused). Item 2: one `PromptWatcher` per connection, same lifecycle.
    private func buildServices() -> (FeedSource?, RequestResponder?, PromptWatching?) {
        guard DemoTeam.envVariant == nil, !settings.showDemoOverride,
              !settings.dashboardURL.isEmpty, let baseURL = URL(string: settings.dashboardURL) else {
            return (nil, nil, nil)
        }
        let tokenProvider: @Sendable () async throws -> String = { [sessionController] in
            try await sessionController.accessToken(for: baseURL)
        }
        let feedClient = FeedClient(
            baseURL: baseURL, transport: URLSessionTransport(),
            refreshedTokenProvider: { [sessionController] in
                try await sessionController.accessToken(for: baseURL, forceRefresh: true)
            },
            tokenProvider: tokenProvider
        )
        let answerSocket = AnswerSocket(baseURL: baseURL, tokenProvider: tokenProvider)
        let promptWatcher = PromptWatcher(baseURL: baseURL, tokenProvider: tokenProvider)
        return (feedClient, answerSocket, promptWatcher)
    }

    private func openFromNotification(agentId: String) {
        store.route = .agent(agentId: agentId)
        bringToFront()
    }

    /// Never takes keyboard focus in list/team context and never changes the screen if Johnny is
    /// already looking at an open request. The sound itself is decided once per poll by
    /// `store.onPollEvents`, never here. The window/icon surfaces are checked FIRST, before the
    /// menu-bar check: both stay visible above a full-screen app (their own `.statusBar` level
    /// and `.fullScreenAuxiliary` collection behaviour), so they must never fall back to a
    /// notification just because the menu bar itself is hidden. In `.window` mode this is
    /// identical to the popover's own rule; in `.icon` mode the icon stays an icon (the badge/
    /// sound already follow `store.mascot`/`onPollEvents`) and must never pop the popover open
    /// by itself.
    private func showAttention(for request: HuddleRequest) {
        switch panelController.mode {
        case .window:
            if !isCurrentlyShowingAnOpenRequest() { store.route = .list }
            return
        case .icon:
            store.route = .list
            return
        case .closed:
            break
        }
        guard NSMenu.menuBarVisible() else {
            notifier?.notify(request)
            return
        }
        if popover.isShown {
            if !isCurrentlyShowingAnOpenRequest() { store.route = .list }
            return
        }
        // Opens the LIST with the asking row expanded inline (D4/video frame 8) — never the
        // detail screen.
        store.route = .list
        panelAnchor.show(popover, from: statusItem.button)
        store.setPanelOpen(popover.isShown)
    }

    /// Item 6: the finished sound (now `Sound.playFinished()`, once-per-poll via
    /// `store.onPollEvents` — it used to incorrectly replay `playAttention()`, the "needs you"
    /// sound, from here) is no longer decided in this function. The finished NOTIFICATION still
    /// only goes out when the menu bar is hidden (D11) — the panel itself already shows a
    /// finished row when it's visible.
    private func handleFinished(_ agent: HuddleAgent) {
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

    /// A tray icon click brings whichever surface is active to the front; only in `.closed`
    /// mode does it keep today's toggle (open the popover / close it if already shown).
    @objc private func togglePopover() {
        switch panelController.mode {
        case .closed:
            if popover.isShown {
                popover.performClose(nil)
                store.setPanelOpen(false)
            } else {
                openPanel()
            }
        case .window, .icon:
            bringToFront()
        }
    }

    /// Defect 11 (MIT `hotKeyPressed`): ⌃⌥A is NOT a plain toggle — pressed while the panel
    /// is open but unfocused (e.g. Johnny clicked back into another app) it gives the panel focus
    /// rather than closing something he wasn't even looking at; it only closes/minimizes when the
    /// panel is both open AND focused. Opening it from scratch always focuses it (same as a
    /// manual click, `togglePopover`).
    private func hotKeyPressed() {
        switch PanelPlacement.hotKeyAction(mode: panelController.mode, windowIsFocused: panelController.isWindowFocused) {
        case .openPopover:
            if popover.isShown {
                if panelHasFocus() {
                    popover.performClose(nil)
                    store.setPanelOpen(false)
                } else {
                    PanelFocus.focus(popover)
                }
            } else {
                openPanel()
            }
        case .expandFromIcon:
            panelController.expandFromIcon()
        case .focusWindow:
            panelController.focusWindow()
        case .minimizeWindow:
            panelController.minimizeWindow()
        }
    }

    private func panelHasFocus() -> Bool {
        popover.contentViewController?.view.window?.isKeyWindow ?? false
    }

    /// Defect 9: `NSPopoverDelegate` — the only reliable way to hear that the popover closed
    /// itself (outside click, `.transient` behaviour) rather than through `togglePopover`. It
    /// also fires right after `breakOffToWindow`'s own `popover.performClose(nil)` — by then the
    /// window is already open, so this must never flip polling back to slow underneath it.
    func popoverDidClose(_ notification: Notification) {
        // Already open again (closed and reopened quickly): keep its anchor and polling rate.
        guard !popover.isShown else { return }
        panelAnchor.release()
        guard PanelPlacement.popoverDidCloseShouldHaltPolling(mode: panelController.mode) else { return }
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

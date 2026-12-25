import AppKit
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
/// (`LSUIElement` in Info.plist + `.accessory` here). Ported minimum from the MIT reference's
/// `main.swift`: click opens/closes the popover and the demo team list shows (`HUDDLE_DEMO=1`).
/// Hotkey, notifications, sound and focus are real call sites into `App/Shell` stubs the shell
/// lane fills in.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = HuddleStore()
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

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🤖"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let host = NSHostingController(rootView: HuddleRoot().environmentObject(store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        popover.appearance = NSAppearance(named: .darkAqua)

        store.closePopover = { [weak self] in self?.popover.performClose(nil) }
        store.onNewRequest = { [weak self] request in self?.showAttention(for: request) }
        notifier = Notifier(store: store) { [weak self] agentId in self?.openFromNotification(agentId: agentId) }

        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateButton()
                self?.notifier?.removeAnswered()
            }
            .store(in: &cancellables)
        updateButton()

        hotKey = HotKey(keyCode: 0, modifiers: 0) { [weak self] in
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
    }

    private func showAttention(for request: HuddleRequest) {
        guard let agent = store.agent(request.agentId) else { return }
        if !NSMenu.menuBarVisible() {
            notifier?.notify(request)
        }
        store.route = .agent(agentId: agent.id)
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        PanelFocus.focus(popover)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            PanelFocus.focus(popover)
        }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        let count = store.recentGroups.count
        button.title = count > 0 ? "🤖 \(count)" : "🤖"
    }

    private func keyName(for event: NSEvent) -> String {
        let named: [UInt16: String] = [36: "return", 76: "return", 123: "left", 124: "right", 53: "escape"]
        return named[event.keyCode] ?? (event.charactersIgnoringModifiers ?? "").lowercased()
    }
}

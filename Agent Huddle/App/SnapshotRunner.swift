import AppKit
import SwiftUI

/// Renders the judged-by-eye screens OFFSCREEN (no window shown, no status item) to 2x PNGs and
/// exits 0, or non-zero if any PNG is missing or blank. Launch with
/// `HUDDLE_SNAPSHOT_DIR=<dir>`. Each screen gets its own fresh `HuddleStore` so no screen's
/// state leaks into another's PNG. `@MainActor`: `DispatchQueue`/`Task` closures are NOT
/// automatically main-actor-isolated even when they run on the main queue, so every static func
/// here must be explicitly isolated to touch `HuddleStore`/AppKit from inside the `Task` below.
@MainActor
enum SnapshotRunner {
    static let screenNames = ["list", "team", "detail", "permission", "question", "queue", "long", "empty", "settings"]

    static func run(outputDir: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            var failed = false
            for name in screenNames {
                if !renderOne(name: name, outputDir: outputDir) { failed = true }
            }
            exit(failed ? 1 : 0)
        }
    }

    private static func renderOne(name: String, outputDir: String) -> Bool {
        let store = storeFor(screen: name)
        let root = HuddleRoot(solidBackground: true).environmentObject(store)
        let host = NSHostingController(rootView: root)
        host.view.frame = NSRect(x: 0, y: 0, width: 340, height: 560)
        host.view.layoutSubtreeIfNeeded()
        guard let rep = host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds) else { return false }
        rep.pixelsWide = Int(host.view.bounds.width * 2)
        rep.pixelsHigh = Int(host.view.bounds.height * 2)
        host.view.cacheDisplay(in: host.view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        let url = URL(fileURLWithPath: outputDir).appendingPathComponent("\(name).png")
        do {
            try png.write(to: url)
        } catch {
            return false
        }
        return (try? Data(contentsOf: url))?.isEmpty == false
    }

    private static func storeFor(screen: String) -> HuddleStore {
        let store = HuddleStore()
        let now = Date().timeIntervalSince1970
        switch screen {
        case "list", "empty":
            store.feed = DemoTeam.feed(now: now, variant: screen == "empty" ? "empty" : nil)
            store.route = .list
        case "team":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            if let group = store.feed.groups.first { store.route = .team(groupId: group.id) }
        case "detail":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            if let agent = store.feed.groups.first?.agents.first { store.route = .agent(agentId: agent.id) }
        case "permission", "question", "queue", "long":
            store.feed = DemoTeam.feed(now: now, variant: screen)
            if let agent = store.feed.groups.flatMap(\.agents).first(where: { !$0.requests.isEmpty }) {
                store.route = .agent(agentId: agent.id)
            }
        case "settings":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            store.route = .settings
        default:
            store.route = .list
        }
        return store
    }
}

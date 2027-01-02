import AppKit
import SwiftUI

/// Renders the judged-by-eye screens OFFSCREEN (no window shown, no status item) to 2x PNGs and
/// exits 0, or non-zero if any PNG is missing or blank. Launch with
/// `HUDDLE_SNAPSHOT_DIR=<dir>`. Each screen gets its own fresh `HuddleStore` (built on a
/// throwaway `UserDefaults` suite — round-2 item A: CI/snapshots never touch Johnny's real
/// defaults) so no screen's state leaks into another's PNG. `@MainActor`: `DispatchQueue`/`Task`
/// closures are NOT automatically main-actor-isolated even when they run on the main queue, so
/// every static func here must be explicitly isolated to touch `HuddleStore`/AppKit from inside
/// the `Task` below.
@MainActor
enum SnapshotRunner {
    /// Round-2 item F.2: four screens added to the original nine. Round-2 brief item 1:
    /// `permission-sent` (frame 9) added to prove the `onChange(initial:)` fix actually works.
    /// PM review follow-up item 3: `very-long` proves Allow stays blocked past 10 lines.
    static let screenNames = [
        "list", "team", "detail", "permission", "question", "queue", "long", "empty", "settings",
        "permission-detail", "team-request", "settings-connected", "link-failed", "permission-sent",
        "very-long",
        // The floating window/minimized-icon surfaces.
        "window", "icon-working", "icon-working-top", "icon-done", "icon-asks",
        // User-sized window (window-resize lane): a detail screen rendered at the minimum size
        // (300x180) and at a large size (560x700), proving nothing clips or overlaps at either end.
        "window-small", "window-large",
        // The two most crowded headers at the minimum width: a two-digit count, and six robots.
        "window-small-list", "window-small-robots",
    ]

    /// Icons are their own tiny content (just the robot, no `HuddleRoot` chrome) — rendered
    /// separately from everything else.
    private static let iconScreenNames: Set<String> = ["icon-working", "icon-working-top", "icon-done", "icon-asks"]
    /// User-sized window screens: a FIXED pixel size, never fit-to-content sizing.
    private static let windowSizedScreens: [String: CGSize] = [
        "window-small": CGSize(width: 300, height: 180),
        "window-large": CGSize(width: 560, height: 700),
        "window-small-list": PanelPlacement.minimumWindowSize,
        "window-small-robots": PanelPlacement.minimumWindowSize,
    ]

    static func run(outputDir: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            var failed = false
            for name in screenNames {
                let ok: Bool
                if iconScreenNames.contains(name) {
                    ok = renderIcon(name: name, outputDir: outputDir)
                } else if let size = windowSizedScreens[name] {
                    ok = renderUserSizedWindow(name: name, size: size, outputDir: outputDir)
                } else {
                    ok = renderOne(name: name, outputDir: outputDir)
                }
                if !ok { failed = true }
            }
            exit(failed ? 1 : 0)
        }
    }

    private static func renderOne(name: String, outputDir: String) -> Bool {
        let store = storeFor(screen: name)
        // Freeze `phaseAnimator` (RobotAvatar bounce, IndeterminateBar sweep, item E) so two
        // runs of the same screen render identically.
        let root = HuddleRoot(solidBackground: true)
            .environmentObject(store)
            .environment(\.huddleFreezeAnimations, true)
            .environment(\.huddlePanelSurface, name == "window" ? .window : .popover)
        let host = NSHostingController(rootView: root)
        host.sizingOptions = [.preferredContentSize]

        // Size to content (item F.2: no black/white bands): lay out once at a nominal height to
        // let SwiftUI report its ideal height for the fixed 340pt width, then resize to that.
        let width: CGFloat = 340
        host.view.frame = NSRect(x: 0, y: 0, width: width, height: 1)
        host.view.layoutSubtreeIfNeeded()
        // Round-2 brief item 1 (frame 9): mount the row with its request OPEN first (this first
        // layout pass is also what makes `onChange(of:initial:true)` fire with the request still
        // present), THEN answer+remove it — reproducing the actual defect ("Allowed ✓ does not
        // show for a request that was open when the row appeared") instead of a scene that was
        // never really open in this view instance's lifetime. The SECOND layout pass below
        // picks up the mutation.
        if name == "permission-sent" { settlePermissionSent(store) }
        var height = host.view.fittingSize.height
        if !height.isFinite || height < 60 || height > 2000 { height = 560 }
        host.view.frame = NSRect(x: 0, y: 0, width: width, height: height)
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
        return !isBlank(rep)
    }

    /// "Blank" means decoded pixels are all one colour, not an empty file (round-2 item F.3) —
    /// samples a grid of pixels across the bitmap rather than reading every one. Internal (not
    /// private) so `SnapshotRunnerTests` can exercise it directly against a solid bitmap.
    /// `nonisolated`: pure pixel math on a value already in hand, no `HuddleStore`/AppKit-main-
    /// thread state — it must stay callable from a plain (non-main-actor) XCTest method.
    nonisolated static func isBlank(_ rep: NSBitmapImageRep) -> Bool {
        guard rep.pixelsWide > 0, rep.pixelsHigh > 0, let first = rep.colorAt(x: 0, y: 0) else { return true }
        let stepX = max(1, rep.pixelsWide / 24)
        let stepY = max(1, rep.pixelsHigh / 24)
        for x in stride(from: 0, to: rep.pixelsWide, by: stepX) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: stepY) {
                guard let color = rep.colorAt(x: x, y: y) else { continue }
                if !colorsApproximatelyEqual(color, first) { return false }
            }
        }
        return true
    }

    nonisolated static func colorsApproximatelyEqual(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let a = a.usingColorSpace(.deviceRGB), let b = b.usingColorSpace(.deviceRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.02
            && abs(a.greenComponent - b.greenComponent) < 0.02
            && abs(a.blueComponent - b.blueComponent) < 0.02
    }

    /// A USER-SIZED window at a FIXED pixel size — never fit-to-content, unlike `renderOne`.
    /// `store.windowUserSized = true` is the one flag that flips `HuddleRoot` into the
    /// fill-width/fill-height path (`isUserSizedWindow`); `sizingOptions = []` keeps
    /// `NSHostingController` from fighting the fixed frame the way `HuddleHostingView` already
    /// does for the real panel.
    private static func renderUserSizedWindow(name: String, size: CGSize, outputDir: String) -> Bool {
        let store = storeFor(screen: "detail")
        store.windowUserSized = true
        if let first = store.feed.groups.first, let pm = first.agents.first {
            let now = Date().timeIntervalSince1970
            if name == "window-small-list" {
                let groups = (0..<12).map { HuddleGroup(id: "g\($0)", title: first.title, slackUrl: nil, agents: first.agents) }
                store.feed = HuddleFeed(version: 1, generatedAt: now, groups: groups)
                store.route = .list
            } else if name == "window-small-robots" {
                let agents = (0..<6).map { index in
                    HuddleAgent(
                        id: "a\(index)", groupId: first.id, role: pm.role, title: pm.title, statusLine: pm.statusLine,
                        state: pm.state, progress: pm.progress, steps: pm.steps, terminal: nil, slackUrl: nil,
                        requests: [], updatedAt: now, workingSince: pm.workingSince
                    )
                }
                store.feed = HuddleFeed(version: 1, generatedAt: now, groups: [HuddleGroup(id: first.id, title: first.title, slackUrl: nil, agents: agents)])
                store.route = .agent(agentId: "a0")
            }
        }
        let root = HuddleRoot(solidBackground: true)
            .environmentObject(store)
            .environment(\.huddleFreezeAnimations, true)
            .environment(\.huddlePanelSurface, .window)
        let host = NSHostingController(rootView: root)
        host.sizingOptions = []
        host.view.frame = NSRect(origin: .zero, size: size)
        for _ in 0..<4 { host.view.layoutSubtreeIfNeeded() }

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
        return !isBlank(rep)
    }

    private static func storeFor(screen: String) -> HuddleStore {
        let store = HuddleStore(settings: AppSettings(suite: AppSettings.throwawaySuite()))
        let now = Date().timeIntervalSince1970
        switch screen {
        case "list", "empty":
            store.feed = DemoTeam.feed(now: now, variant: screen == "empty" ? "empty" : nil)
            store.route = .list
        case "window":
            // The list, but rendered with the window-mode header.
            store.feed = DemoTeam.feed(now: now, variant: nil)
            store.route = .list
        case "team":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            if let group = store.feed.groups.first { store.route = .team(groupId: group.id) }
        case "detail":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            if let agent = store.feed.groups.first?.agents.first { store.route = .agent(agentId: agent.id) }
        case "permission", "question", "queue", "long", "very-long":
            // Item F.1: the attention variants show the full list (as the video does), with the
            // request inline on its matching row — not a list collapsed to one group.
            store.feed = DemoTeam.feed(now: now, variant: screen)
            store.route = .list
        case "permission-detail":
            store.feed = DemoTeam.feed(now: now, variant: "permission")
            if let agent = requestingAgent(in: store.feed) { store.route = .agent(agentId: agent.id) }
        case "permission-sent":
            store.feed = DemoTeam.feed(now: now, variant: "permission")
            store.route = .list
        case "team-request":
            store.feed = DemoTeam.feed(now: now, variant: "question")
            if let agent = requestingAgent(in: store.feed) { store.route = .team(groupId: agent.groupId) }
        case "settings":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            store.route = .settings
        case "settings-connected":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            store.route = .settings
            store.linkState = .live
        case "link-failed":
            store.feed = DemoTeam.feed(now: now, variant: nil)
            store.route = .list
            store.linkState = .failed(message: "Could not reach the dashboard")
        default:
            store.route = .list
        }
        return store
    }

    private static func requestingAgent(in feed: HuddleFeed) -> HuddleAgent? {
        feed.groups.flatMap(\.agents).first { !$0.requests.isEmpty }
    }

    /// Round-2 brief item 1 (frame 9): answers the one open request in `store.feed` ("Allowed
    /// ✓") and removes it, exactly as `HuddleStore.allow(_:)`'s real `applyAnsweredOutcome` does
    /// (`answerOutcomes[id] = .sent(...)` then drop it from the feed) — reusing the same Core
    /// rule (`AnsweredRequestFilter`) rather than re-deriving the "agent reverts to working"
    /// logic here.
    private static func settlePermissionSent(_ store: HuddleStore) {
        guard let agent = requestingAgent(in: store.feed), let request = agent.requests.first else { return }
        store.answerOutcomes[request.id] = .sent(label: AnswerResultText.sentLabel(kind: .permission, answer: .choice("once")))
        store.feed = AnsweredRequestFilter.removingAnswered(store.feed, answeredIds: [request.id])
    }

    // MARK: - Icons

    /// Rendered on a mid-grey background with some margin, so a clipped robot is visible.
    /// `icon-working-top` freezes at the TOP of the jump (`huddleFreezeAtJumpTop`); `icon-working`
    /// freezes at ground (the one-phase `huddleFreezeAnimations` case); the non-jumping screens
    /// don't animate at all, so freezing changes nothing for them.
    private static func renderIcon(name: String, outputDir: String) -> Bool {
        let mascot: Mascot
        switch name {
        case "icon-working", "icon-working-top":
            mascot = Mascot(agentId: "demo-icon-working", title: "Rendering animations", mood: .jumping)
        case "icon-done":
            mascot = Mascot(agentId: "demo-icon-done", title: "Cheat sheet · Tokens", mood: .still)
        case "icon-asks":
            mascot = Mascot(agentId: "demo-icon-asks", title: "Which hook should I use?", mood: .asking)
        default:
            mascot = Mascot(agentId: nil, title: nil, mood: .still)
        }
        let color = mascot.agentId.map { Color.robot(for: $0) } ?? Color.huddleDim
        let freezeAtTop = name == "icon-working-top"
        let content = MascotIcon(mascot: mascot, color: color)
            .environment(\.huddleFreezeAnimations, true)
            .environment(\.huddleFreezeAtJumpTop, freezeAtTop)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(white: 0.5))

        let host = NSHostingController(rootView: content)
        host.sizingOptions = [.preferredContentSize]
        let width: CGFloat = 140
        host.view.frame = NSRect(x: 0, y: 0, width: width, height: 1)
        host.view.layoutSubtreeIfNeeded()
        var height = host.view.fittingSize.height
        if !height.isFinite || height < 40 || height > 400 { height = 140 }
        host.view.frame = NSRect(x: 0, y: 0, width: width, height: height)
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
        return !isBlank(rep)
    }
}

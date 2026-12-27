import SwiftUI

/// The panel's chrome: picks a header + a scrollable body from `store.route`. Shared and
/// PM-owned (xcode-project-from-linux skill): lanes build the screens this hosts
/// (`UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings`) but never edit this file.
struct HuddleRoot: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface
    @State private var contentHeight: CGFloat = 200
    /// Item 9: whether the scroll view's own content is currently scrolled all the way to its
    /// bottom — the fade below must never show once there, even though the content is still
    /// taller than the viewport (that only tells us there WAS more to scroll, not that there
    /// still is right now).
    @State private var isScrolledToBottom = false
    var solidBackground = false

    var body: some View {
        VStack(spacing: 0) {
            header
            linkLine
            promptProblemLine
            scroll { content }
        }
        .frame(width: 340)
        .background(solidBackground ? Color.huddleBackground : Color.clear)
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
        // W2: the window surface needs its own TOTAL height (header down to the scroll view,
        // not just the scroll content) to keep its top edge put through `PanelPlacement
        // .heightChanged` — the popover is unaffected (`FloatingPanelController` is the only
        // reader, and only acts while `surface == .window`).
        .background(GeometryReader { geo in
            Color.clear.preference(key: TotalHeightKey.self, value: geo.size.height)
        })
        .onPreferenceChange(TotalHeightKey.self) { height in
            if surface == .window { store.windowContentHeightChanged(height) }
        }
    }

    /// D12 / round-2 item G: one line under the header when signed out, stale or failed, with
    /// one button ("Sign in"/"Retry") — pure text from `Core/Store/LinkLineText.swift`. Hidden on
    /// the Settings screen itself (which already shows the same connection state).
    @ViewBuilder
    private var linkLine: some View {
        if store.route != .settings, let text = LinkLineText.line(for: store.linkState) {
            HStack(spacing: 8) {
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(store.linkState == .signedOut || store.linkState == .demo ? Color.huddleDim : Color.red.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if let buttonLabel = LinkLineText.buttonLabel(for: store.linkState) {
                    PillButton(title: buttonLabel) { linkLineButtonTapped() }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.huddleInset)
        }
    }

    /// Defect 7: the one button on the link line always opened Settings, even for "Retry" (which
    /// must call `refreshNow()` so a stale/failed feed actually retries). "Sign in" calls
    /// `signInAction` directly, except with no dashboard URL saved yet — then there's nothing to
    /// sign into, so it opens Settings instead (matching the brief's exact wording).
    private func linkLineButtonTapped() {
        switch store.linkState {
        case .signedOut:
            if store.dashboardURL.isEmpty {
                store.openSettings()
            } else {
                Task { await store.signInAction() }
            }
        case .stale, .failed:
            store.refreshNow()
        case .demo:
            store.openSettings()
        case .connecting, .live:
            break
        }
    }

    /// Item 2: one plain sentence while prompts can't be read right now (D12) — never hides the
    /// list the way the link line's `.signedOut`/`.failed` states do; the feed below keeps
    /// rendering whatever it last had. Hidden on Settings for the same reason the link line is.
    @ViewBuilder
    private var promptProblemLine: some View {
        if store.route != .settings, let message = store.promptProblem {
            HStack(spacing: 8) {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.huddleInset)
        }
    }

    @ViewBuilder
    private var header: some View {
        switch store.route {
        case .list:
            ListHeader()
        case .team(let groupId):
            TeamHeader(group: store.group(groupId))
        case .agent(let agentId):
            DetailHeader(agent: store.agent(agentId))
        case .settings:
            SettingsHeader()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch store.route {
        case .list:
            GroupListScreen()
        case .team(let groupId):
            if let group = store.group(groupId) {
                TeamScreen(group: group)
            } else {
                GroupListScreen()
            }
        case .agent(let agentId):
            if let agent = store.agent(agentId) {
                DetailScreen(agent: agent)
            } else {
                GroupListScreen()
            }
        case .settings:
            SettingsScreen()
        }
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content()
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: HeightKey.self, value: geo.size.height)
                })
                // Item 9: the content's own bottom edge, measured in the SCROLL VIEW's
                // coordinate space — this moves up as Johnny scrolls down, so comparing it
                // against the viewport height tells us whether we're actually at the bottom
                // right now, not just whether the content was ever taller than the viewport.
                .background(GeometryReader { geo in
                    Color.clear.preference(key: ScrollBottomKey.self, value: geo.frame(in: .named("huddleScroll")).maxY)
                })
        }
        .coordinateSpace(name: "huddleScroll")
        .scrollIndicators(.never)
        .frame(height: min(contentHeight, 520))
        .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
        .onPreferenceChange(ScrollBottomKey.self) { bottomEdge in
            isScrolledToBottom = bottomEdge <= min(contentHeight, 520) + 1
        }
        // Defect 17/item 9: the old panel just cut the last row off mid-text with no hint that
        // there was more below, and once fixed with a fade, that fade kept showing even once
        // Johnny had scrolled all the way down (it only ever checked total content height, never
        // actual scroll position) — show it only while there is still more below right now.
        .overlay(alignment: .bottom) {
            if OverflowRules.showsFade(contentHeight: contentHeight, maxHeight: 520) && !isScrolledToBottom {
                LinearGradient(
                    colors: [Color.huddleBackground.opacity(0), Color.huddleBackground.opacity(0.9)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 22)
                .allowsHitTesting(false)
            }
        }
    }
}

private struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// W2: the whole panel's own total height (not just the scroll content) — see `HuddleRoot.body`.
private struct TotalHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Item 9: the content's bottom-edge Y in the scroll view's own coordinate space; only the
/// latest measurement matters (unlike `HeightKey`, never a max — the whole point is tracking
/// where the bottom edge is RIGHT NOW as Johnny scrolls).
private struct ScrollBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = .greatestFiniteMagnitude
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Sound / compact / settings / close icons shown in every header. Shared and PM-owned.
/// W1/W4: tells `HeaderControls` which buttons to show — default `.popover` (today's look
/// unchanged); the window surface swaps the break-off button for minimize.
enum HuddlePanelSurface: Equatable {
    case popover
    case window
}

private struct HuddlePanelSurfaceKey: EnvironmentKey {
    static let defaultValue: HuddlePanelSurface = .popover
}

extension EnvironmentValues {
    var huddlePanelSurface: HuddlePanelSurface {
        get { self[HuddlePanelSurfaceKey.self] }
        set { self[HuddlePanelSurfaceKey.self] = newValue }
    }
}

struct HeaderControls: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: store.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", help: "Sound") { store.soundOn.toggle() }
            IconButton(symbol: store.compact ? "rectangle.expand.vertical" : "rectangle.compress.vertical", help: "Compact") { store.compact.toggle() }
            IconButton(symbol: "gearshape", help: "Settings") { store.openSettings() }
            // W1/W4: break off into a window (popover) <-> minimize to the agent icon (window),
            // just before the X.
            switch surface {
            case .popover:
                IconButton(symbol: "macwindow.on.rectangle", help: "Open as window") { store.openAsWindow() }
            case .window:
                IconButton(symbol: "minus", help: "Minimize") { store.minimizeWindow() }
            }
            // W4/W7: the X always calls `closePopover()` — the delegate routes it to whichever
            // surface (popover, window or icon) is actually open; the name stays so every other
            // caller of it keeps working unchanged.
            IconButton(symbol: "xmark", help: surface == .popover ? "Close (Esc)" : "Close") { store.closePopover() }
        }
    }
}

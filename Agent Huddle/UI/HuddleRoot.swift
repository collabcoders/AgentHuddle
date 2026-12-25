import SwiftUI

/// The panel's chrome: picks a header + a scrollable body from `store.route`. Shared and
/// PM-owned (xcode-project-from-linux skill): lanes build the screens this hosts
/// (`UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings`) but never edit this file.
struct HuddleRoot: View {
    @EnvironmentObject var store: HuddleStore
    @State private var contentHeight: CGFloat = 200
    var solidBackground = false

    var body: some View {
        VStack(spacing: 0) {
            header
            linkLine
            scroll { content }
        }
        .frame(width: 340)
        .background(solidBackground ? Color.huddleBackground : Color.clear)
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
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
                    .foregroundStyle(store.linkState == .signedOut ? Color.huddleDim : Color.red.opacity(0.85))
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
        case .demo, .connecting, .live:
            break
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
        }
        .scrollIndicators(.never)
        .frame(height: min(contentHeight, 520))
        .onPreferenceChange(HeightKey.self) { contentHeight = $0 }
        // Defect 17: the old panel just cut the last row off mid-text with no hint that there was
        // more below. A short bottom fade (never intercepting scroll/click events) hints it.
        .overlay(alignment: .bottom) {
            if OverflowRules.showsFade(contentHeight: contentHeight, maxHeight: 520) {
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

/// Sound / compact / settings / close icons shown in every header. Shared and PM-owned.
struct HeaderControls: View {
    @EnvironmentObject var store: HuddleStore

    var body: some View {
        HStack(spacing: 2) {
            IconButton(symbol: store.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", help: "Sound") { store.soundOn.toggle() }
            IconButton(symbol: store.compact ? "rectangle.expand.vertical" : "rectangle.compress.vertical", help: "Compact") { store.compact.toggle() }
            IconButton(symbol: "gearshape", help: "Settings") { store.openSettings() }
            IconButton(symbol: "xmark", help: "Close (Esc)") { store.closePopover() }
        }
    }
}

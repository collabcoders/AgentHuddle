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
            scroll { content }
        }
        .frame(width: 340)
        .background(solidBackground ? Color.huddleBackground : Color.clear)
        .foregroundStyle(Color.white)
        .environment(\.colorScheme, .dark)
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

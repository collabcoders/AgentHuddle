import SwiftUI

/// Detail screen header: back chevron, mini avatars of the agent's teammates, jump, header
/// controls (D4's detail view). Detail lane owns this file.
struct DetailHeader: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface
    let agent: HuddleAgent?

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", help: "Back") { store.back() }
            // The plain row first: when it fits, there is no `ScrollView` eating the empty
            // space around it, so the header stays draggable there in window mode. Falls back
            // to the scrolling version only when there isn't room — same popover look either way.
            ViewThatFits(in: .horizontal) {
                robotsRow
                ScrollView(.horizontal) {
                    robotsRow
                }
                .scrollIndicators(.never)
            }
            Spacer().allowsHitTesting(false)
            if let agent { IconButton(symbol: "arrow.up.forward", help: "Jump to Slack") { store.jump(to: agent) } }
            HeaderControls()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(surface == .window ? AnyView(HuddleDragArea(onDragEnded: { store.windowDragEnded() })) : AnyView(EmptyView()))
    }

    private var robotsRow: some View {
        HStack(spacing: 4) {
            ForEach(store.teammates(of: agent), id: \.id) { other in
                MiniRobot(color: store.robotColor(for: other.id), selected: other.id == agent?.id)
                    .onTapGesture { store.openAgent(other) }
            }
        }
        .padding(3)
    }
}

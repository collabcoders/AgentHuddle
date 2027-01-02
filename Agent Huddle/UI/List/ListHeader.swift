import SwiftUI

/// Top header: title, attention dot, visible-group count badge, header controls (list lane).
struct ListHeader: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface

    var body: some View {
        HStack(spacing: 7) {
            // brief: "The dot is lime while any agent works (MIT `anyBusy`)" — distinct from
            // `AttentionRules.needsAttention` (shell lane's "something needs Johnny" signal).
            let anyBusy = RowText.anyBusy(store.feed)
            Circle()
                .fill(anyBusy ? Color.huddleLime : Color.white.opacity(0.3))
                .frame(width: 7, height: 7)
                .shadow(color: anyBusy ? Color.huddleLime.opacity(0.7) : .clear, radius: 3)
                .allowsHitTesting(false)
            Text("Agent Huddle").font(.system(size: 13, weight: .semibold)).lineLimit(1).allowsHitTesting(false)
            Text("\(store.recentGroups.count)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .fixedSize()
                .foregroundStyle(Color.huddleDim)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.1)))
                .allowsHitTesting(false)
            Spacer().allowsHitTesting(false)
            HeaderControls()
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
        // The drag area sits BEHIND the header's buttons, window mode only.
        .background(surface == .window ? AnyView(HuddleDragArea(onDragEnded: { store.windowDragEnded() })) : AnyView(EmptyView()))
    }
}

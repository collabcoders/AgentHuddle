import SwiftUI

/// Top header: title, attention dot, visible-group count badge, header controls (list lane).
struct ListHeader: View {
    @EnvironmentObject var store: HuddleStore

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(store.needsAttention ? Color.huddleLime : Color.white.opacity(0.3))
                .frame(width: 7, height: 7)
                .shadow(color: store.needsAttention ? Color.huddleLime.opacity(0.7) : .clear, radius: 3)
            Text("Agent Huddle").font(.system(size: 13, weight: .semibold))
            Text("\(store.recentGroups.count)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.huddleDim)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            Spacer()
            HeaderControls()
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 9)
    }
}

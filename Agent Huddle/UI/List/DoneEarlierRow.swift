import SwiftUI

/// The collapsed row for groups done more than an hour ago (D5). List lane owns this file.
struct DoneEarlierRow: View {
    @EnvironmentObject var store: HuddleStore
    let groups: [HuddleGroup]
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    HStack(spacing: -8) {
                        ForEach(groups.prefix(4), id: \.id) { group in
                            MiniRobot(color: store.robotColor(for: group.agents.first?.id ?? group.id)).scaleEffect(0.75)
                        }
                    }
                    Text("\(groups.count) done earlier")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.huddleDim)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.huddleFaint)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Color.huddleCard : Color.clear))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            if expanded {
                ForEach(groups, id: \.id) { group in GroupRow(group: group) }
            }
        }
    }
}

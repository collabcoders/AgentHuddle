import SwiftUI

/// The top-level list body (D4): one row per project/PM, plus the collapsed "done earlier" row.
/// List lane owns this file and `GroupRow.swift`/`DoneEarlierRow.swift`/`TeamScreen.swift`.
struct GroupListScreen: View {
    @EnvironmentObject var store: HuddleStore

    var body: some View {
        VStack(spacing: 6) {
            if store.recentGroups.isEmpty && store.doneEarlierGroups.isEmpty {
                VStack(spacing: 6) {
                    RobotAvatar(color: .robot(for: "empty"), size: 30, dim: true)
                    Text("No agents are running")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.huddleDim)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
            ForEach(store.recentGroups, id: \.id) { group in
                GroupRow(group: group)
            }
            if !store.doneEarlierGroups.isEmpty {
                DoneEarlierRow(groups: store.doneEarlierGroups)
            }
        }
    }
}

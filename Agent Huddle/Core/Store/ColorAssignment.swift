import Foundation

/// One colour per visible row, stable across list/team/detail (D5, round-2 item B.9). Ported
/// from the MIT reference's `HuddleStore.assignColors` (`oss-ref/Sources/AgentHuddle/HuddleStore.swift:84-94`):
/// keeps an id's existing palette slot while it is still visible, and gives each newly-visible id
/// the first free slot starting from its own hash (wrapping; reuses a slot once there are more
/// visible ids than palette colours).
public enum ColorAssignment {
    public static func assign(
        visibleIds: [String], existing: [String: Int], hash: (String) -> Int, paletteSize: Int
    ) -> [String: Int] {
        guard paletteSize > 0 else { return [:] }
        var colorIndex = existing.filter { visibleIds.contains($0.key) }
        for id in visibleIds where colorIndex[id] == nil {
            let used = Set(colorIndex.values)
            let hashed = ((hash(id) % paletteSize) + paletteSize) % paletteSize
            let free = (0..<paletteSize).first { !used.contains(($0 + hashed) % paletteSize) }
            colorIndex[id] = free.map { ($0 + hashed) % paletteSize } ?? hashed
        }
        return colorIndex
    }
}

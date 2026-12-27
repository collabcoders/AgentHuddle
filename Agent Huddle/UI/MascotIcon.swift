import SwiftUI

/// The minimized panel's whole content (W5/W6): just the robot, no window background/frame/
/// shadow (the panel itself is made transparent, `App/Shell/FloatingPanel.swift`). Tall enough,
/// with margin, that the jump (12pt), the lime "?" badge and the shadow are never clipped.
struct MascotIcon: View {
    let mascot: Mascot
    let color: Color

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RobotAvatar(
                color: color, size: 44, active: mascot.mood == .jumping, dim: mascot.agentId == nil,
                jumpHeight: 12, jumpTiming: (up: 0.35, down: 0.35)
            )
            .padding(.top, 16)
            if mascot.mood == .asking {
                Circle()
                    .fill(Color.huddleLime)
                    .frame(width: 15, height: 15)
                    .overlay(Text("?").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.black.opacity(0.8)))
                    .offset(x: 2, y: 12)
            }
        }
        .padding(6)
        .help(mascot.title ?? "Agent Huddle")
    }
}

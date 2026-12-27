import SwiftUI

/// The minimized panel's whole content: just the robot, no window background/frame/shadow (the
/// panel itself is made transparent, `App/Shell/FloatingPanel.swift`). `contentSize` is the
/// ONE source of truth for this view's real on-screen size (padding, jump and badge included);
/// the icon panel, `PanelPlacement` calls and the `.frame` below all use it, so nothing resizes
/// behind anyone's back. The robot itself stays its usual 44pt.
struct MascotIcon: View {
    let mascot: Mascot
    let color: Color

    static let contentSize = CGSize(width: 58, height: 88)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RobotAvatar(
                color: color, size: 44, active: mascot.mood == .jumping, dim: mascot.agentId == nil,
                jumpHeight: 12, jumpTiming: (up: 0.35, down: 0.35)
            )
            .padding(.top, 16)
            // A fresh identity per mood: the jump always starts/stops cleanly instead of
            // continuing a stale animation across a mood change while this view stays mounted.
            .id(mascot.mood)
            if mascot.mood == .asking {
                Circle()
                    .fill(Color.huddleLime)
                    .frame(width: 15, height: 15)
                    .overlay(Text("?").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.black.opacity(0.8)))
                    .offset(x: 2, y: 12)
            }
        }
        .padding(6)
        .frame(width: Self.contentSize.width, height: Self.contentSize.height)
        .help(mascot.title ?? "Agent Huddle")
    }
}

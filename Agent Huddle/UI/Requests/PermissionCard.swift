import AppKit
import SwiftUI

/// "needs permission" card (D6): description + command, Allow/Deny, jump to Slack. Requests
/// lane owns this file. Round 2: a prompt with `hasJobs` (a batched schedule card) offers only
/// Deny and "In Slack" — this app never builds the `include` answer that kind of prompt needs
/// (item D). Button/hint visibility is `RequestRules`' job (board contract 14:48:16); this view
/// stays thin and just reads it.
struct PermissionCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent
    /// Round-2 PM review (safety follow-up): lifted out of `CommandBlock` so this card can gate
    /// Allow on it too — `HuddleStore`/wire mirrors this with its own per-request state at the
    /// merge (board contract) so the Return key respects it as well.
    @State private var commandExpanded = false

    var body: some View {
        let sending = store.answerOutcome(for: request) == .sending
        let allowBlocked = RequestRules.allowBlockedByUnseenCommand(request.summary, expanded: commandExpanded)
        VStack(alignment: .leading, spacing: 8) {
            if let description = request.detail, !description.isEmpty {
                Text(description)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(2)
            }
            CommandBlock(text: request.summary, expanded: $commandExpanded)
            HStack(spacing: 6) {
                if RequestRules.showsAllowButton(request) {
                    PillButton(title: "Allow", primary: true) { store.allow(request) }
                        .disabled(sending || allowBlocked)
                }
                if RequestRules.showsDenyButton(request) {
                    PillButton(title: "Deny") { store.deny(request) }
                        .disabled(sending)
                }
                PillButton(title: "In Slack") { store.jump(to: agent) }
                    .disabled(sending)
            }
            // The unseen-command hint takes priority (it's the active safety gate); the
            // batched-jobs hint only matters once that one is satisfied (both are rare at once).
            if let hint = RequestRules.allowBlockedHintText(request.summary, expanded: commandExpanded) {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.huddleDim)
            } else if let hint = RequestRules.jobsHintText(request) {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.huddleDim)
            }
            KeyHints(hints: RequestRules.permissionKeyHints(
                request, queueCount: store.queuePosition(of: request, in: agent).count, allowBlocked: allowBlocked))
        }
    }
}

/// The command block (D6/video frame 8): monospace, 10 lines collapsed (PM review, safety
/// follow-up: raised from 3 — a command cut at 3 lines hid most of a real one); a longer command
/// shows `Show all`/`Show less` (scrolls inside 180pt when expanded) and `Copy`, so he can always
/// read ALL of a command before allowing it — truncation is never silent, and past
/// `collapsedLines`, Allow itself stays blocked until "Show all" (`PermissionCard`). Ported from
/// the MIT `CommandBlock` (`oss-ref/Sources/AgentHuddle/RequestPanels.swift:226-291`), "is it
/// long" moved into `RequestRules.commandIsLong` so it's tested. `expanded` is now owned by the
/// caller (`PermissionCard`) instead of local `@State`, so the same flag can gate Allow.
struct CommandBlock: View {
    let text: String
    @Binding var expanded: Bool

    private static let collapsedLines = 10

    var body: some View {
        let long = RequestRules.commandIsLong(text, collapsedLines: Self.collapsedLines)
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if expanded {
                    ScrollView(.vertical) {
                        commandText
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                } else {
                    commandText
                        .lineLimit(Self.collapsedLines)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .clipped()
            if long {
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                    } label: {
                        Label(expanded ? "Show less" : "Show all", systemImage: expanded ? "chevron.up" : "chevron.down")
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    Spacer(minLength: 0)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.huddleDim)
                .labelStyle(.titleAndIcon)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.huddleInset))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var commandText: some View {
        Text(text)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color.white.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
    }
}

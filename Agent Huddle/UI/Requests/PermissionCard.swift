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

    var body: some View {
        let sending = store.answerOutcome(for: request) == .sending
        VStack(alignment: .leading, spacing: 8) {
            if let description = request.detail, !description.isEmpty {
                Text(description)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(2)
            }
            CommandBlock(text: request.summary)
            HStack(spacing: 6) {
                if RequestRules.showsAllowButton(request) {
                    PillButton(title: "Allow", primary: true) { store.allow(request) }
                        .disabled(sending)
                }
                if RequestRules.showsDenyButton(request) {
                    PillButton(title: "Deny") { store.deny(request) }
                        .disabled(sending)
                }
                PillButton(title: "In Slack") { store.jump(to: agent) }
                    .disabled(sending)
            }
            if let hint = RequestRules.jobsHintText(request) {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.huddleDim)
            }
            KeyHints(hints: RequestRules.permissionKeyHints(
                request, queueCount: store.queuePosition(of: request, in: agent).count))
        }
    }
}

/// The command block (D6/video frame 8): monospace, 3 lines collapsed; a longer command shows
/// `Show all`/`Show less` (scrolls inside 180pt when expanded) and `Copy`, so he can always read
/// ALL of a command before allowing it — truncation is never silent. Ported from the MIT
/// `CommandBlock` (`oss-ref/Sources/AgentHuddle/RequestPanels.swift:226-291`), "is it long" moved
/// into `RequestRules.commandIsLong` so it's tested.
struct CommandBlock: View {
    let text: String
    @State private var expanded = false

    private static let collapsedLines = 3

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

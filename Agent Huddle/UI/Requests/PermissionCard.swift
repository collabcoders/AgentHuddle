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
    /// r4 integration item 2: moved from this view's own `@State` into `HuddleStore
    /// .expandedCommandIds`/`setCommandExpanded(_:for:)` (board/PM review follow-up), so the
    /// Return key — which fires `HuddleStore.allow(_:)` directly, never through this view at all
    /// — reads the exact same bit this card's own button does; a view-local `@State` could never
    /// be seen by the key handler, which is how a long unseen command could be approved by
    /// Return even while the button stayed correctly disabled.
    private var commandExpanded: Bool { store.expandedCommandIds.contains(request.id) }
    private var expandedBinding: Binding<Bool> {
        Binding(get: { commandExpanded }, set: { store.setCommandExpanded($0, for: request) })
    }

    var body: some View {
        let sending = store.answerOutcome(for: request) == .sending
        let allowBlocked = RequestRules.allowBlockedByUnseenCommand(request.summary, expanded: commandExpanded)
        VStack(alignment: .leading, spacing: 8) {
            if let description = request.detail, !description.isEmpty {
                DescriptionBlock(text: description)
            }
            CommandBlock(text: request.summary, expanded: expandedBinding)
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

/// The description above the command (D6's tool description — prompts puts multi-line detail
/// here too, e.g. `Why:`/`Runs on:`, PM review second follow-up): no line limit at all, so it
/// can never silently hide where a command runs. Past 6 lines it scrolls instead of growing the
/// card forever.
struct DescriptionBlock: View {
    let text: String
    private static let visibleLinesBeforeScroll = 6

    var body: some View {
        let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
        Group {
            if lineCount > Self.visibleLinesBeforeScroll {
                ScrollView(.vertical) {
                    descriptionText.frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 96)
            } else {
                descriptionText.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var descriptionText: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.9))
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
                } else if long {
                    commandText
                        .lineLimit(Self.collapsedLines)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // PM review (second follow-up): a line limit applied ONLY when the rule
                    // itself says the command is long — a short command gets NO line limit at
                    // all, so nothing can be cut unseen by some other, unrelated constraint.
                    commandText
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

import SwiftUI

/// "asks a question" card (D6): question text, single/multi-select choices, free text, Send.
/// Requests lane owns this file. Round 2: operates on `HuddleRequest.choices`/`question`/
/// `multiSelect` directly (one request = one question, matching the real gateway wire, item D)
/// — there is no more per-question sub-object or per-option detail text.
struct QuestionCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(request.question ?? request.summary)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(request.choices.enumerated()), id: \.offset) { index, choice in
                choiceRow(choice, number: index + 1)
            }
            NoteField(
                placeholder: "Other answer…",
                text: Binding(get: { store.otherAnswer(for: request) }, set: { store.setOtherAnswer($0, for: request) }),
                onSubmit: { store.sendAnswers(request) }
            )
            HStack(spacing: 6) {
                PillButton(title: "Send", primary: true) { store.sendAnswers(request) }
                    .disabled(!store.canSend(request))
                    .opacity(store.canSend(request) ? 1 : 0.5)
                PillButton(title: "Type in Slack") { store.jump(to: agent) }
            }
            KeyHints(hints: keyHints)
        }
    }

    private var keyHints: [String] {
        var hints: [String] = []
        if !request.choices.isEmpty { hints.append("1–\(min(request.choices.count, 9)) Pick") }
        hints.append("↩ Send")
        if store.queuePosition(of: request, in: agent).count > 1 { hints.append("← → Switch") }
        hints.append("Esc Close")
        return hints
    }

    private func choiceRow(_ choice: String, number: Int) -> some View {
        let picked = store.picks(for: request).contains(choice)
        return Button {
            store.toggleChoice(request, choice)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: indicator(picked))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(picked ? Color.huddleLime : Color.huddleFaint)
                    .padding(.top, 1)
                Text(choice).font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                if number <= 9 {
                    Text("\(number)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.huddleFaint)
                        .frame(width: 16, height: 16)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.15)))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(picked ? Color.huddleLime.opacity(0.1) : Color.huddleInset))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(picked ? Color.huddleLime.opacity(0.8) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func indicator(_ picked: Bool) -> String {
        if request.multiSelect { return picked ? "checkmark.square.fill" : "square" }
        return picked ? "circle.fill" : "circle"
    }
}

import SwiftUI

/// "asks a question" card (D6): lime header tag (when `detail` holds one, video: `HOOK`),
/// question text, single/multi-select choices, free text, Send. Requests lane owns this file.
/// Round 2: operates on `HuddleRequest.choices`/`question`/`multiSelect` directly (one request =
/// one question, matching the real gateway wire, item D) — there is no more per-question
/// sub-object or per-option detail text.
struct QuestionCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        let sending = store.answerOutcome(for: request) == .sending
        let ready = store.canSend(request)
        VStack(alignment: .leading, spacing: 10) {
            if let header = request.detail, !header.isEmpty {
                Text(header.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.huddleLime))
            }
            Text(request.question ?? request.summary)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(request.choices.enumerated()), id: \.offset) { index, choice in
                choiceRow(choice, number: index + 1)
            }
            NoteField(
                placeholder: "Other answer…",
                text: Binding(
                    get: { store.otherAnswer(for: request) },
                    set: { newText in
                        store.setOtherAnswer(newText, for: request)
                        // Typing on a single-choice question clears the picked option, so what
                        // he sees is what is sent (brief). `picks`/`otherAnswers` both live in
                        // `HuddleStore` (not this lane's file), so this is orchestration over its
                        // existing public API rather than a new pure Core function.
                        if !request.multiSelect, !newText.isEmpty {
                            for pick in store.picks(for: request) { store.toggleChoice(request, pick) }
                        }
                    }
                ),
                onSubmit: { store.sendAnswers(request) }
            )
            .disabled(sending)
            HStack(spacing: 6) {
                // Round-2 item 8 (brief): `PillButton` itself switches to the neutral style
                // while disabled (readable), so no extra opacity hack is needed here — the old
                // `.opacity(ready ? 1 : 0.55)` dimmed the already-dim-text-on-lime combo further,
                // which is what read as olive-on-olive.
                PillButton(title: "Send", primary: true) { store.sendAnswers(request) }
                    .disabled(!ready || sending)
                PillButton(title: "Type in Slack") { store.jump(to: agent) }
                    .disabled(sending)
            }
            KeyHints(hints: RequestRules.questionKeyHints(
                request, queueCount: store.queuePosition(of: request, in: agent).count))
        }
    }

    private func choiceRow(_ choice: String, number: Int) -> some View {
        let picked = store.picks(for: request).contains(choice)
        return Button {
            store.toggleChoice(request, choice)
            // Picking an option clears the text, so what he sees is what is sent (brief).
            if !request.multiSelect { store.setOtherAnswer("", for: request) }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: indicator(picked))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(picked ? Color.huddleLime : Color.huddleFaint)
                    .padding(.top, 1)
                Text(choice).font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                if number <= 9 {
                    // Round-2 item 8 (brief): the number hint was too faint to read at a glance.
                    Text("\(number)")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(picked ? Color.huddleLime : Color.huddleDim)
                        .frame(width: 16, height: 16)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.28)))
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

import SwiftUI

/// "asks a question" card (D6): header tag, question text, single/multi-select options, Send.
/// Requests lane owns this file.
struct QuestionCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(request.questions, id: \.id) { question in
                questionView(question)
            }
            HStack(spacing: 6) {
                PillButton(title: "Send", primary: true) { store.sendAnswers(request) }
                    .disabled(!store.canSend(request))
                    .opacity(store.canSend(request) ? 1 : 0.5)
                PillButton(title: "Type in Slack") { store.jump(to: agent) }
            }
        }
    }

    @ViewBuilder
    private func questionView(_ question: HuddleQuestion) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header = question.header, !header.isEmpty {
                Text(header.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.huddleLime))
            }
            Text(question.text)
                .font(.system(size: 13, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(question.options, id: \.label) { option in
                optionRow(question, option)
            }
        }
    }

    private func optionRow(_ question: HuddleQuestion, _ option: QuestionOption) -> some View {
        let picked = store.picks[request.id]?[question.id]?.contains(option.label) ?? false
        return Button {
            store.toggleOption(request, question, option.label)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: indicator(question.multiSelect, picked))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(picked ? Color.huddleLime : Color.huddleFaint)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.label).font(.system(size: 12, weight: .medium))
                    if let detail = option.detail, !detail.isEmpty {
                        Text(detail).font(.system(size: 11)).foregroundStyle(Color.huddleDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(picked ? Color.huddleLime.opacity(0.1) : Color.huddleInset))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(picked ? Color.huddleLime.opacity(0.8) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func indicator(_ multi: Bool, _ picked: Bool) -> String {
        if multi { return picked ? "checkmark.square.fill" : "square" }
        return picked ? "circle.fill" : "circle"
    }
}

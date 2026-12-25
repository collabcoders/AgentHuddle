import SwiftUI

/// The step checklist (D5's "it's doing step"). Detail lane owns this file and `DetailText.swift`.
struct Checklist: View {
    let agent: HuddleAgent
    var compact: Bool = false

    private var windowed: (hiddenEarlier: Int, visible: [HuddleStep]) {
        DetailText.visibleSteps(agent.steps, limit: compact ? 4 : 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("STEPS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.huddleFaint)
            if agent.steps.isEmpty {
                Text("No steps yet").font(.system(size: 12)).foregroundStyle(Color.huddleDim)
            } else {
                let window = windowed
                if window.hiddenEarlier > 0 {
                    Text(DetailText.hiddenEarlierLabel(window.hiddenEarlier))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.huddleFaint)
                }
                ForEach(window.visible, id: \.id) { step in
                    StepRow(step: step)
                }
            }
        }
    }
}

struct StepRow: View {
    let step: HuddleStep

    var body: some View {
        HStack(spacing: 8) {
            Group {
                switch step.state {
                case .running:
                    ProgressView().controlSize(.mini)
                case .failed:
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.red.opacity(0.85))
                case .done:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.huddleFaint)
                case .pending:
                    Image(systemName: "circle").foregroundStyle(Color.huddleFaint)
                }
            }
            .font(.system(size: 12))
            .frame(width: 14)
            Image(systemName: stepSymbol(step.kind))
                .font(.system(size: 10.5))
                .foregroundStyle(Color.huddleDim)
                .frame(width: 14)
            Text(step.label)
                .font(.system(size: 12, weight: step.state == .running ? .medium : .regular))
                .foregroundStyle(step.state == .running ? Color.white : Color.white.opacity(0.72))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

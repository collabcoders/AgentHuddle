import SwiftUI

/// Shared look: colours, robot avatars, progress bars, buttons. Ported from the MIT reference's
/// `Components.swift` (`THIRD_PARTY_NOTICES.md`), retyped onto our contract (`HuddleAgent`,
/// `HuddleProgress`, `StepKind`) in place of its `AgentSession`/`Step`. PM-owned and shared —
/// lanes read these, never edit them.

/// Set only by `SnapshotRunner` (round-2 item E) so offscreen renders are deterministic — a
/// `phaseAnimator` captured mid-cycle would make two runs of the same screen differ by nothing
/// but animation phase.
private struct HuddleFreezeAnimationsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var huddleFreezeAnimations: Bool {
        get { self[HuddleFreezeAnimationsKey.self] }
        set { self[HuddleFreezeAnimationsKey.self] = newValue }
    }
}

/// Snapshot-only (the `icon-working-top` screen): freezes a jumping `RobotAvatar` at the TOP of
/// its jump instead of at ground level, so the up-in-the-air pose is judgeable from a still PNG.
private struct HuddleFreezeAtJumpTopKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var huddleFreezeAtJumpTop: Bool {
        get { self[HuddleFreezeAtJumpTopKey.self] }
        set { self[HuddleFreezeAtJumpTopKey.self] = newValue }
    }
}

extension Color {
    static let huddleBackground = Color(red: 0.14, green: 0.14, blue: 0.15)
    static let huddleCard = Color.white.opacity(0.055)
    static let huddleCardHover = Color.white.opacity(0.085)
    static let huddleInset = Color.black.opacity(0.22)
    static let huddleStroke = Color.white.opacity(0.07)
    static let huddleLime = Color(red: 0.84, green: 0.95, blue: 0.40)
    static let huddleDim = Color.white.opacity(0.55)
    static let huddleFaint = Color.white.opacity(0.32)

    static let robotPalette: [Color] = [
        Color(red: 0.36, green: 0.55, blue: 0.98),
        Color(red: 0.95, green: 0.50, blue: 0.66),
        Color(red: 0.98, green: 0.66, blue: 0.36),
        Color(red: 0.62, green: 0.48, blue: 0.92),
        Color(red: 0.38, green: 0.80, blue: 0.58),
        Color(red: 0.33, green: 0.78, blue: 0.86),
        Color(red: 0.93, green: 0.80, blue: 0.35),
        Color(red: 0.88, green: 0.42, blue: 0.38),
    ]

    static func robotIndex(for id: String) -> Int {
        let hash = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return hash % robotPalette.count
    }

    static func robot(for id: String) -> Color {
        robotPalette[robotIndex(for: id)]
    }
}

struct RobotAvatar: View {
    let color: Color
    var size: CGFloat = 28
    var active = false
    var dim = false
    /// W6: the icon passes 12pt; every existing call site keeps the default (today's look).
    var jumpHeight: CGFloat = 2
    /// nil keeps today's single `.easeInOut(duration: 0.5)` for both legs of the bounce. The
    /// icon passes `(up: 0.35, down: 0.35)` with the up leg easing out and the down leg easing
    /// in (W6), so it reads as a real jump rather than the list's gentler idle wobble.
    var jumpTiming: (up: Double, down: Double)?
    @Environment(\.huddleFreezeAnimations) private var freezeAnimations
    @Environment(\.huddleFreezeAtJumpTop) private var freezeAtJumpTop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let w = size
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: w * 0.2, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(1), color.opacity(0.82)], startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.9, height: w)
                VStack(spacing: w * 0.12) {
                    HStack(spacing: w * 0.24) { eye; eye }
                    Capsule().frame(width: w * 0.26, height: max(1.5, w * 0.06))
                }
                .foregroundStyle(Color.black.opacity(0.75))
            }
            HStack(spacing: w * 0.28) { leg; leg }
        }
        .phaseAnimator(jumpPhases) { content, phase in
            content.offset(y: phase)
        } animation: { phase in
            guard let jumpTiming else { return .easeInOut(duration: 0.5) }
            // Transitioning TO ground (phase 0) is the down leg (ease in); transitioning to the
            // raised phase is the up leg (ease out).
            return phase == 0 ? .easeIn(duration: jumpTiming.down) : .easeOut(duration: jumpTiming.up)
        }
        .background(alignment: .bottom) {
            Ellipse().fill(Color.black.opacity(0.35))
                .frame(width: w * 0.75, height: w * 0.1)
                .blur(radius: 1)
                .offset(y: w * 0.12)
        }
        .saturation(dim ? 0.3 : 1)
        .opacity(dim ? 0.55 : 1)
        .frame(width: w + 2, height: w * 1.35)
    }

    /// W6: the jump starts the instant `active` goes true and stops AT GROUND LEVEL (phase 0)
    /// once it goes false, since `[0]` alone is then the only phase to settle on — never mid-air.
    /// Reduce Motion and the snapshot freeze both collapse to a single still phase too.
    private var jumpPhases: [CGFloat] {
        if freezeAtJumpTop { return [-jumpHeight] }
        guard active, !freezeAnimations, !reduceMotion else { return [0] }
        return [0, -jumpHeight]
    }

    private var eye: some View {
        RoundedRectangle(cornerRadius: size * 0.03).frame(width: size * 0.1, height: size * 0.16)
    }

    private var leg: some View {
        RoundedRectangle(cornerRadius: 1).fill(color.opacity(0.85)).frame(width: size * 0.1, height: size * 0.14)
    }
}

struct MiniRobot: View {
    let color: Color
    var selected = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color).frame(width: 22, height: 16)
            HStack(spacing: 4) {
                Capsule().frame(width: 2.5, height: 5)
                Capsule().frame(width: 2.5, height: 5)
            }
            .foregroundStyle(Color.black.opacity(0.75))
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(selected ? Color.white.opacity(0.9) : .clear, lineWidth: 1.5))
        .opacity(selected ? 1 : 0.75)
    }
}

/// An agent's progress bar. Round 2 (item E): numbers lime, word faint (as in the MIT source);
/// a row with real progress (`4/6 Scoring`) always shows it — it never repeats the state word
/// (`needs permission`/`asks a question`) that already sits on the subtitle line above.
/// Round-2 item 4 (brief): frame 6 shows the `N/M label` line ABOVE a full-width bar, not a bar
/// squeezed next to the label — side by side, the bar's trailing edge moved with the label's own
/// width, so it ended at a different place on every row. Stacking them fixes that: the bar is
/// always the row's full content width.
struct ProgressRow: View {
    let agent: HuddleAgent
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            labelLine
            bar
        }
    }

    @ViewBuilder
    private var labelLine: some View {
        if let progress = agent.progress, progress.displayString != nil {
            let (numbers, word) = numberAndWord(progress)
            label(numbers: numbers, word: word)
        } else if agent.state == .working {
            label(numbers: "", word: "Working")
        } else if agent.state == .needsPermission {
            label(numbers: "", word: "Needs permission")
        } else if agent.state == .asksQuestion {
            label(numbers: "", word: "Asks a question")
        } else if agent.state == .failed {
            label(numbers: "", word: "Failed")
        } else {
            label(numbers: "", word: agent.state == .done ? "Done" : "Idle")
        }
    }

    @ViewBuilder
    private var bar: some View {
        if let progress = agent.progress, progress.displayString != nil {
            ProgressBar(fraction: fraction(progress))
        } else if agent.state == .working || agent.state == .needsPermission || agent.state == .asksQuestion {
            IndeterminateBar()
        } else {
            ProgressBar(fraction: 1, muted: true)
        }
    }

    private func fraction(_ progress: HuddleProgress) -> Double {
        if let completed = progress.completed, let total = progress.total, total > 0 {
            return Double(completed) / Double(total)
        }
        if let percent = progress.percent {
            return Double(percent) / 100
        }
        return 0
    }

    private func numberAndWord(_ progress: HuddleProgress) -> (numbers: String, word: String) {
        if let completed = progress.completed, let total = progress.total {
            return ("\(completed)/\(total)", progress.label ?? "")
        }
        if let percent = progress.percent {
            return ("\(percent)%", "")
        }
        return ("", "")
    }

    private func label(numbers: String, word: String) -> some View {
        HStack(spacing: 3) {
            if !numbers.isEmpty {
                Text(numbers).foregroundStyle(Color.huddleLime).monospacedDigit()
            }
            if !word.isEmpty {
                Text(word).foregroundStyle(Color.huddleFaint)
            }
        }
        .font(.system(size: large ? 12 : 11, weight: .medium))
        .fixedSize()
    }
}

struct ProgressBar: View {
    let fraction: Double
    var muted = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(muted ? Color.white.opacity(0.25) : Color.huddleLime)
                    .frame(width: geo.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .animation(.easeOut(duration: 0.4), value: fraction)
    }
}

struct IndeterminateBar: View {
    @Environment(\.huddleFreezeAnimations) private var freezeAnimations

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(Color.huddleLime)
                    .frame(width: geo.size.width * 0.3)
                    .phaseAnimator(freezeAnimations ? [0] : [0, 1]) { content, phase in
                        content.offset(x: geo.size.width * 0.7 * phase)
                    } animation: { _ in .easeInOut(duration: 1.1) }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
    }
}

struct IconButton: View {
    let symbol: String
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(hovering ? 0.95 : 0.6))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct PillButton: View {
    let title: String
    var primary = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    /// Round-2 item 8 (brief): a disabled primary button used to dim the whole lime pill
    /// (fill and black text together), which read as dark olive text on dull olive — barely
    /// legible. Disabled now falls back to the same neutral/secondary style every non-primary
    /// button already uses, which stays readable at any opacity.
    private var showsPrimaryStyle: Bool { primary && isEnabled }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: showsPrimaryStyle ? .semibold : .medium))
                .foregroundStyle(showsPrimaryStyle ? Color.black.opacity(0.85) : Color.white.opacity(isEnabled ? 0.9 : 0.45))
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(showsPrimaryStyle ? Color.huddleLime.opacity(hovering ? 0.9 : 1) : Color.white.opacity(hovering && isEnabled ? 0.16 : 0.1))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Inline editable note / free-text field (round-2 item E): collapsed to a tappable placeholder
/// until focused or non-empty. Used by the requests lane's "Other answer…" and "Deny, with a
/// reason" (if it adds one) and by Settings. Ported from the MIT `RequestPanels.swift:124-156`.
struct NoteField: View {
    let placeholder: String
    @Binding var text: String
    let onSubmit: () -> Void
    @State private var editing = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if editing || !text.isEmpty {
                TextField(placeholder, text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit(onSubmit)
                    .onChange(of: focused) { _, isFocused in
                        if !isFocused, text.isEmpty { editing = false }
                    }
                    .onAppear { focused = editing }
            } else {
                Text(placeholder)
                    .foregroundStyle(Color.huddleFaint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = true }
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.huddleInset))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.huddleStroke))
    }
}

/// The keyboard-shortcut hint line under a request card (round-2 item E). Ported from the MIT
/// `RequestPanels.swift:158-166`. Round-2 item 8 (brief): `0.28` read as nearly invisible on the
/// dark card — bumped so the hints (and the choice number badges that share this tone,
/// `QuestionCard.swift`) are legible without competing with the main text.
struct KeyHints: View {
    let hints: [String]

    var body: some View {
        Text(hints.joined(separator: "   "))
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.46))
    }
}

func stepSymbol(_ kind: StepKind) -> String {
    switch kind {
    case .terminal: return "terminal"
    case .edit: return "pencil"
    case .read: return "doc.text"
    case .search: return "magnifyingglass"
    case .web: return "globe"
    case .agent: return "person.2"
    case .other: return "wrench.and.screwdriver"
    }
}

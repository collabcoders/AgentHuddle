import SwiftUI

/// Settings screen (D9): dashboard URL (a LOCAL draft, saved on Return or on "Sign in" — never
/// on each keystroke, since every save switches demo mode off), sign-in/out, and the link state
/// line (D12: nothing silent). Auth lane owns this file and `Core/Auth`/`App/Auth`.
struct SettingsHeader: View {
    @EnvironmentObject var store: HuddleStore

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", help: "Back") { store.back() }
            Text("Settings").font(.system(size: 13, weight: .semibold))
            Spacer()
            HeaderControls()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
    }
}

struct SettingsScreen: View {
    @EnvironmentObject var store: HuddleStore
    @State private var urlDraft: String = ""
    @State private var urlError: String?
    @State private var signInTask: Task<Void, Never>?
    @State private var showDemoTeam: Bool = false

    /// A second `AppSettings()` instance on the SAME `.standard` suite the app delegate's real
    /// one reads/writes (the type holds no state besides that suite, so the two stay in sync —
    /// never a second source of truth). This branch builds AGAINST MAIN's `HuddleStore`, which
    /// has no `demoMode` yet — core has since posted the contract on the round-2 swarm board
    /// (`HuddleStore gains var demoMode: Bool, passthrough to AppSettings.showDemoOverride, calls
    /// connectionChanged() on set`) but that only exists in core's own worktree until the harness
    /// merges. The PM should drop this `liveSettings` workaround and bind `demoTeamBinding`
    /// straight to `store.demoMode` once that lands — swapping it now would fail THIS branch's
    /// own build (same reason shell/answer's new cross-lane APIs aren't called from core yet).
    private let liveSettings = AppSettings()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DASHBOARD URL")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.huddleFaint)
            NoteField(placeholder: "https://…", text: $urlDraft, onSubmit: saveURL)
            if let urlError {
                Text(urlError).font(.system(size: 11)).foregroundStyle(Color.red.opacity(0.85))
            }
            linkStateLine
            HStack(spacing: 10) {
                PillButton(title: buttonTitle, primary: isPrimaryButton, action: buttonAction)
                Spacer()
                Toggle("Show demo team", isOn: demoTeamBinding)
                    .toggleStyle(.switch)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.huddleDim)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.huddleCard))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.huddleStroke, lineWidth: 1))
        .onAppear {
            urlDraft = store.dashboardURL
            showDemoTeam = liveSettings.demoMode
        }
    }

    // MARK: - URL draft (D9: a local draft, saved on Return or "Sign in", never per keystroke)

    private func saveURL() {
        guard urlDraft != store.dashboardURL else {
            urlError = nil
            return
        }
        do {
            let normalized = try PKCE.validatedBaseURL(urlDraft)
            urlDraft = normalized.absoluteString
            urlError = nil
            store.dashboardURL = normalized.absoluteString
            store.connectionChanged() // no-op in THIS branch today (core wires it; see gotcha post)
        } catch {
            urlError = Self.urlErrorMessage(for: error)
        }
    }

    private static func urlErrorMessage(for error: Error) -> String {
        switch error {
        case DashboardURLError.empty: return "Enter a dashboard URL."
        case DashboardURLError.notHTTPS: return "Dashboard URL must start with https://."
        default: return "That doesn't look like a valid URL."
        }
    }

    // MARK: - Sign in / Cancel / Sign out button

    private var isSignedIn: Bool {
        switch store.linkState {
        case .connecting, .live, .stale: return true
        case .demo, .signedOut, .failed: return false
        }
    }

    private var isSigningIn: Bool { signInTask != nil }

    private var buttonTitle: String {
        if isSigningIn { return "Cancel" }
        if isSignedIn { return "Sign out" }
        if case .failed = store.linkState { return "Retry" }
        return "Sign in"
    }

    /// "Sign out" (and "Cancel") are never the lime primary button (D9) — only "Sign in"/"Retry" are.
    private var isPrimaryButton: Bool { !isSignedIn && !isSigningIn }

    private func buttonAction() {
        if isSigningIn {
            signInTask?.cancel() // SessionController.signIn() reacts via withTaskCancellationHandler.
            return
        }
        if isSignedIn {
            store.signOutAction()
            return
        }
        saveURL()
        guard urlError == nil else { return }
        signInTask = Task {
            await store.signInAction()
            signInTask = nil
        }
    }

    // MARK: - Demo team switch (D9: works in both directions, independent of a saved URL)

    private var demoTeamBinding: Binding<Bool> {
        Binding(
            get: { showDemoTeam },
            set: { newValue in
                showDemoTeam = newValue
                liveSettings.demoMode = newValue
                store.connectionChanged()
            }
        )
    }

    // MARK: - Link state line (D12: nothing silent)

    @ViewBuilder
    private var linkStateLine: some View {
        switch store.linkState {
        case .demo:
            Text("Showing demo data").font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .signedOut:
            Text("Not signed in").font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .connecting:
            Text("Connecting…").font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .live:
            Text("Connected").font(.system(size: 11)).foregroundStyle(Color.huddleLime)
        case .stale(let since):
            Text("Stale (last update \(Int(store.currentTime - since))s ago)")
                .font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .failed(let message):
            Text(message).font(.system(size: 11)).foregroundStyle(Color.red.opacity(0.85))
        }
    }
}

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
                Toggle("Show demo team", isOn: $store.demoMode)
                    .toggleStyle(.switch)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.huddleDim)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.huddleCard))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.huddleStroke, lineWidth: 1))
        .onAppear { urlDraft = store.dashboardURL }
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
            // `store.dashboardURL`'s setter already calls `connectionChanged()` (round-2 item 5,
            // board contract queen 15:23:23) — calling it again here would rebuild the feed/
            // session services twice for one save.
            store.dashboardURL = normalized.absoluteString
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

    /// Round-2 item 5: `LinkState.failed` alone doesn't say whether Johnny was ever actually
    /// signed in — a sign-in attempt that never produced a session, and a feed fetch that failed
    /// AFTER he was already signed in, both land here (`SessionController` vs. `HuddleStore
    /// .poll()`). `SignedInSignal` (in-process, `App/Auth/SessionController.swift`) is the real
    /// signal: a failed feed while signed in must still offer "Sign out", not fall back to
    /// "Retry"/"Sign in" as if nothing was ever connected.
    private var isSignedIn: Bool {
        switch store.linkState {
        case .connecting, .live, .stale: return true
        case .failed: return SignedInSignal.isActive
        case .demo, .signedOut: return false
        }
    }

    /// `.connecting` durably means "a sign-in is in flight" — set the instant
    /// `SessionController.signIn()` starts and held in `store.linkState` (`HuddleStore`, which
    /// outlives this view), not in local `@State` (round-2 item 5: the old `@State private var
    /// signInTask` was lost whenever Johnny left Settings and came back, since SwiftUI tears
    /// down and rebuilds this view's state each time; "Cancel" then had no running `Task` left to
    /// call `.cancel()` on). Pressing "Cancel" now just calls `store.signOutAction()` — exactly
    /// what `SessionController.signOut()` already does mid sign-in (`listener?.stop()` ends the
    /// pending loopback wait), so the real running attempt stays reachable no matter how many
    /// times this view is torn down and rebuilt while it's in flight.
    private var isSigningIn: Bool {
        if case .connecting = store.linkState { return true }
        return false
    }

    private var buttonTitle: String {
        if isSigningIn { return "Cancel" }
        if isSignedIn { return "Sign out" }
        if case .failed = store.linkState { return "Retry" }
        return "Sign in"
    }

    /// "Sign out" (and "Cancel") are never the lime primary button (D9) — only "Sign in"/"Retry" are.
    private var isPrimaryButton: Bool { !isSignedIn && !isSigningIn }

    private func buttonAction() {
        if isSigningIn || isSignedIn {
            store.signOutAction()
            return
        }
        saveURL()
        guard urlError == nil else { return }
        // Round-2 item 5: starting a real sign-in while "Show demo team" is on would otherwise
        // leave both on at once — turn the switch off first (its own setter already calls
        // `connectionChanged()`, so this alone flips the panel back to the real feed).
        if store.demoMode { store.demoMode = false }
        Task { await store.signInAction() }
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

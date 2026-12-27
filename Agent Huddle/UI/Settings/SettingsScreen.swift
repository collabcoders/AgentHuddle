import SwiftUI

/// Settings screen (D9): dashboard URL (a LOCAL draft, saved on Return or on "Sign in" — never
/// on each keystroke, since every save switches demo mode off), sign-in/out, and the link state
/// line (D12: nothing silent). Auth lane owns this file and `Core/Auth`/`App/Auth`.
struct SettingsHeader: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", help: "Back") { store.back() }
            Text("Settings").font(.system(size: 13, weight: .semibold)).allowsHitTesting(false)
            Spacer().allowsHitTesting(false)
            HeaderControls()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .background(surface == .window ? AnyView(HuddleDragArea(onDragEnded: { store.windowDragEnded() })) : AnyView(EmptyView()))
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
                PillButton(title: buttonDecision.title, primary: buttonDecision.isPrimary, action: buttonAction)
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
            // Round-3 item 2: the stored session isn't tied to a server — saving a DIFFERENT
            // origin while signed in would otherwise send the old session's access token (and,
            // on expiry, its refresh token) to the new host. Sign out FIRST, while the OLD url
            // is still set (so the logout call targets the OLD server), then save the new one.
            // Same origin with a different path or trailing slash keeps the session. r4
            // integration item 5: `signOutWithoutRebuild` (never `signOutAction`) — the
            // `dashboardURL` setter right below already triggers the ONE rebuild that matters,
            // for the NEW origin; `signOutAction` would ALSO rebuild for the origin about to be
            // abandoned, wastefully running services (and a poll) for it for no reason.
            if let oldOrigin = try? PKCE.validatedBaseURL(store.dashboardURL), !PKCE.sameOrigin(oldOrigin, normalized) {
                store.signOutWithoutRebuild()
            }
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

    /// Round-2 PM correction (swarm board queen 17:51:00): `LinkState.connecting` is NOT "a
    /// sign-in is in flight" — it also covers the first load after launch, a dashboard URL save,
    /// and the demo switch. The actual decision lives in `Core/Auth`'s pure
    /// `SettingsButtonRules.decision`, fed by `App/Auth`'s own in-process signals
    /// (`SignInSignal.isRunning` — set only while `SessionController.signIn()` itself is
    /// running, so "Cancel" never appears during a slow first load with a valid session, which
    /// used to call `signOut()` and clear it — and `SignedInSignal.isActive`, for telling a
    /// sign-in attempt that never had a session apart from a feed hiccup after a real one).
    private var buttonDecision: SettingsButtonRules.Decision {
        SettingsButtonRules.decision(
            linkState: store.linkState, isSigningIn: SignInSignal.isRunning, signedInSignalActive: SignedInSignal.isActive
        )
    }

    private func buttonAction() {
        switch buttonDecision.action {
        case .signOut:
            // Pressing "Cancel" mid sign-in just calls `store.signOutAction()` — exactly what
            // `SessionController.signOut()` already does (`listener?.stop()` ends the pending
            // loopback wait), so the real running attempt stays reachable no matter how many
            // times this view is torn down and rebuilt while it's in flight (round-2 item 5).
            store.signOutAction()
        case .signIn:
            saveURL()
            guard urlError == nil else { return }
            // Round-2 item 5: starting a real sign-in while "Show demo team" is on would
            // otherwise leave both on at once — turn the switch off first (its own setter
            // already calls `connectionChanged()`, so this alone flips the panel back to the
            // real feed).
            if store.demoMode { store.demoMode = false }
            Task { await store.signInAction() }
        }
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

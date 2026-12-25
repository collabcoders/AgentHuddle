import SwiftUI

/// Settings screen (D9): dashboard URL + sign-in/retry, and the link state line (D12: nothing
/// silent). Auth lane owns this file and `Core/Auth`/`App/Auth`. Round 2: the URL persists via
/// `HuddleStore.dashboardURL` (-> `AppSettings`), and Sign in/out calls
/// `store.signInAction`/`signOutAction` (the `SessionController` seam the app delegate wires).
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
    @State private var signingIn = false

    private var urlBinding: Binding<String> {
        Binding(get: { store.dashboardURL }, set: { store.dashboardURL = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DASHBOARD URL")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.huddleFaint)
            TextField("https://…", text: urlBinding)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.huddleInset))
            linkStateLine
            PillButton(title: signInTitle, primary: true) {
                if isSignedIn {
                    store.signOutAction()
                } else {
                    signingIn = true
                    Task {
                        await store.signInAction()
                        signingIn = false
                    }
                }
            }
            .disabled(signingIn)
            .opacity(signingIn ? 0.6 : 1)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.huddleCard))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.huddleStroke, lineWidth: 1))
    }

    private var isSignedIn: Bool {
        switch store.linkState {
        case .connecting, .live, .stale: return true
        case .demo, .signedOut, .failed: return false
        }
    }

    private var signInTitle: String {
        if signingIn { return "Signing in…" }
        if isSignedIn { return "Sign out" }
        if case .failed = store.linkState { return "Retry" }
        return "Sign in"
    }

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
            Text("Stale (last update \(Int(store.currentTime - since))s ago)").font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .failed(let message):
            Text(message).font(.system(size: 11)).foregroundStyle(Color.red.opacity(0.85))
        }
    }
}

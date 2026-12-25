import SwiftUI

/// Settings screen (D9): dashboard URL + sign-in/retry, and the link state line (D12: nothing
/// silent). Auth lane owns this file and `Core/Auth`/`App/Auth`.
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
    @State private var dashboardURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DASHBOARD URL")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.huddleFaint)
            TextField("https://…", text: $dashboardURL)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.huddleInset))
            linkStateLine
            PillButton(title: signInTitle, primary: true) {
                // no-op stub: the auth lane wires the real PKCE sign-in / sign-out / retry.
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.huddleCard))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.huddleStroke, lineWidth: 1))
    }

    private var signInTitle: String {
        switch store.linkState {
        case .signedOut, .demo: return "Sign in"
        case .failed: return "Retry"
        case .connecting, .live, .stale: return "Sign out"
        }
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
            Text("Stale since \(Int(since))").font(.system(size: 11)).foregroundStyle(Color.huddleDim)
        case .failed(let message):
            Text(message).font(.system(size: 11)).foregroundStyle(Color.red.opacity(0.85))
        }
    }
}

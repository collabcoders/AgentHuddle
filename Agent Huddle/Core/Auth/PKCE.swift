import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// PKCE (RFC 7636) maths and the native sign-in URL (D8, `docs/design/link-probe.md`,
/// `hermes_cli/dashboard_auth/routes.py`'s `auth_native_authorize`/`auth_native_token`).
/// `GET /auth/native/authorize` needs `code_challenge`, `code_challenge_method=S256`,
/// `redirect_uri` (http, an IP literal, no fragment) and `state`; the callback returns `code` and
/// `state`; `POST /auth/native/token` takes `code` + `code_verifier`.
public enum PKCEError: Error, Equatable, Sendable {
    /// `challenge(for:)` only ever sees verifiers `PKCE.makeVerifier` itself produced (its own
    /// unreserved charset is pure ASCII), so this never fires in practice — it exists so a bad
    /// verifier fails loudly instead of the challenge silently being wrong.
    case verifierNotASCII
}

/// A dashboard URL Johnny typed into Settings failed validation (D9: "an invalid URL gets one
/// red sentence", never a raw Swift enum name — `UI/Settings/SettingsScreen.swift` maps each
/// case to that sentence).
public enum DashboardURLError: Error, Equatable, Sendable {
    case empty
    case invalidURL
    /// Not `https://`, and not a loopback address (127.0.0.1 / ::1) — loopback stays http-only
    /// because that's what a local fake test server binds to; a real dashboard is always https.
    case notHTTPS
}

public enum PKCE {
    private static let unreserved = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    private static let loopbackHosts: Set<String> = ["127.0.0.1", "::1"]

    /// A random 64-char URL-safe verifier (RFC 7636 allows 43-128), from `SystemRandomNumberGenerator`
    /// so it is cryptographically unpredictable, not merely well-distributed.
    public static func makeVerifier(length: Int = 64) -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in unreserved.randomElement(using: &rng)! })
    }

    /// The `S256` challenge of `verifier`: base64url(SHA-256(ascii(verifier))), no padding.
    /// CryptoKit computes the digest on the Mac app; Linux (where CryptoKit doesn't exist, so
    /// `Tools/CorePackage` can still build and test this) falls back to a small pure-Swift
    /// SHA-256 — both paths are proven against the RFC 7636 Appendix B vector in `AuthTests`.
    public static func challenge(for verifier: String) throws -> String {
        guard let data = verifier.data(using: .ascii) else { throw PKCEError.verifierNotASCII }
        return base64URLEncode(sha256(data))
    }

    /// Builds the `GET /auth/native/authorize` URL: `code_challenge`, `code_challenge_method`,
    /// `redirect_uri` (loopback, http, IP literal, no fragment) and `state` (CSRF token, echoed
    /// back by the callback alongside `code`). `baseURL` must already be validated/normalized —
    /// callers use `validatedBaseURL(_:)` first, never the raw string Johnny typed.
    public static func authorizeURL(baseURL: URL, challenge: String, redirectPort: Int, state: String) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("auth/native/authorize"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(redirectPort)/callback"),
            URLQueryItem(name: "state", value: state),
        ]
        return components?.url
    }

    /// Validates and normalizes the dashboard URL Johnny typed into Settings (D9): requires
    /// `https://`, except a loopback host (127.0.0.1 / ::1) which stays `http://` — that is what
    /// tests point at a local fake server, never a real dashboard. Strips a trailing slash, path,
    /// query or fragment he pasted (`baseURL.appendingPathComponent("auth/native/authorize")`
    /// would otherwise build the wrong route). Used by `SessionController` and the Settings
    /// screen's validation message — never the raw string.
    public static func validatedBaseURL(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DashboardURLError.empty }
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else {
            throw DashboardURLError.invalidURL
        }
        let isLoopback = loopbackHosts.contains(host)
        guard scheme == "https" || (scheme == "http" && isLoopback) else {
            throw DashboardURLError.notHTTPS
        }
        var normalized = URLComponents()
        normalized.scheme = scheme
        normalized.host = host
        normalized.port = components.port
        guard let url = normalized.url else { throw DashboardURLError.invalidURL }
        return url
    }

    /// Whether `a` and `b` are the same origin — scheme, host and port (round-3 item 2): the
    /// stored session isn't tied to a server, so saving a DIFFERENT origin while signed in would
    /// otherwise send the old session's access token (and, on expiry, its refresh token) to the
    /// new host on the next poll/refresh. `UI/Settings/SettingsScreen.swift`'s `saveURL()` calls
    /// this on two already-`validatedBaseURL`-normalized URLs (scheme+host+port only, no path/
    /// query/fragment), so a different path or trailing slash on the SAME origin never looks
    /// like a change — but works the same on any two URLs regardless (pure, no normalization of
    /// its own).
    public static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        a.scheme?.lowercased() == b.scheme?.lowercased()
            && a.host?.lowercased() == b.host?.lowercased()
            && a.port == b.port
    }

    // MARK: - base64url

    private static func base64URLEncode(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: - SHA-256

    private static func sha256(_ data: Data) -> [UInt8] {
        #if canImport(CryptoKit)
        return Array(SHA256.hash(data: data))
        #else
        return SHA256Pure.hash(Array(data))
        #endif
    }
}

/// Settings' sign-in/out button decision (round-2 PM correction, swarm board queen 17:51:00):
/// `LinkState.connecting` does NOT mean "a sign-in is in flight" — it also covers the first
/// load after launch, a dashboard URL save, and the demo switch. `isSigningIn` must come from
/// `SessionController`'s own in-process signal (`App/Auth`'s `SignInSignal`, set only while
/// `signIn()` itself is running), never derived from `LinkState` alone — otherwise a slow first
/// load with a valid session shows "Cancel", and pressing it calls `signOut()` and clears a
/// perfectly good session. `signedInSignalActive` similarly comes from `App/Auth`'s
/// `SignedInSignal`: for `.connecting` (first load, URL save, demo switch) and `.failed` (a
/// sign-in attempt that never had a session vs. a feed hiccup AFTER a real sign-in), `LinkState`
/// alone can't tell "was there already a session" apart from "was there never one" — pure and
/// Linux-testable; neither signal type needs to exist here, only their current `Bool` value.
public enum SettingsButtonRules {
    public struct Decision: Equatable, Sendable {
        /// Round-3 item 7: what pressing the button should DO, decoupled from its display
        /// `title` — `UI/Settings/SettingsScreen.swift` used to dispatch by comparing `title`
        /// strings ("Cancel", "Sign out", …), which breaks silently the moment either string
        /// changes. "Cancel" and "Sign out" share `.signOut` (both already go through
        /// `SessionController.signOut()` today — round-2 item 5: `listener?.stop()` IS
        /// "cancel"); "Retry" and "Sign in" share `.signIn`.
        public enum Action: Equatable, Sendable {
            case signOut
            case signIn
        }
        public let title: String
        public let isPrimary: Bool
        public let action: Action
        public init(title: String, isPrimary: Bool, action: Action) {
            self.title = title
            self.isPrimary = isPrimary
            self.action = action
        }
    }

    public static func decision(linkState: LinkState, isSigningIn: Bool, signedInSignalActive: Bool) -> Decision {
        if isSigningIn { return Decision(title: "Cancel", isPrimary: false, action: .signOut) }
        let isSignedIn: Bool
        switch linkState {
        case .live, .stale:
            isSignedIn = true
        case .connecting, .failed:
            isSignedIn = signedInSignalActive
        case .demo, .signedOut:
            isSignedIn = false
        }
        if isSignedIn { return Decision(title: "Sign out", isPrimary: false, action: .signOut) }
        if case .failed = linkState { return Decision(title: "Retry", isPrimary: true, action: .signIn) }
        return Decision(title: "Sign in", isPrimary: true, action: .signIn)
    }
}

#if !canImport(CryptoKit)
/// Pure-Swift SHA-256 (FIPS 180-4), used only where CryptoKit is unavailable (Linux, so
/// `Tools/CorePackage` builds and tests `PKCE.challenge(for:)` without a real Mac). Proven
/// against the empty string, `"abc"` and the RFC 7636 Appendix B vector in `AuthTests`.
private enum SHA256Pure {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]
    private static let h0: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
    ]

    static func hash(_ message: [UInt8]) -> [UInt8] {
        var h = h0
        var bytes = message
        let bitLength = UInt64(message.count) * 8
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0x00) }
        for i in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8((bitLength >> UInt64(i)) & 0xff))
        }

        var w = [UInt32](repeating: 0, count: 64)
        var offset = 0
        while offset < bytes.count {
            for i in 0..<16 {
                let base = offset + i * 4
                w[i] = (UInt32(bytes[base]) << 24) | (UInt32(bytes[base + 1]) << 16)
                    | (UInt32(bytes[base + 2]) << 8) | UInt32(bytes[base + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }

            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let temp1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ temp1
                d = c; c = b; b = a; a = temp1 &+ temp2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
            offset += 64
        }

        var result = [UInt8]()
        result.reserveCapacity(32)
        for value in h {
            result.append(UInt8((value >> 24) & 0xff))
            result.append(UInt8((value >> 16) & 0xff))
            result.append(UInt8((value >> 8) & 0xff))
            result.append(UInt8(value & 0xff))
        }
        return result
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
    }
}
#endif

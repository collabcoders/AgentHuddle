import Foundation

/// Listens on `127.0.0.1` for the PKCE redirect (`docs/design/link-probe.md`). No-op stub: the
/// auth lane wires the real listener (Network.framework or a BSD socket); this pins the shape
/// `UI/Settings` calls to start sign-in.
final class LoopbackListener {
    private(set) var port: Int = 0

    func start(onCode: @escaping (String) -> Void) throws {
        // no-op stub
    }

    func stop() {
        // no-op stub
    }
}

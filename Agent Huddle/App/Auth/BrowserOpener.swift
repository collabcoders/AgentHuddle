import AppKit
import Foundation

/// Opens the system browser at the sign-in URL (D8: native PKCE sign-in). Auth lane owns this
/// file.
enum BrowserOpener {
    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }
}

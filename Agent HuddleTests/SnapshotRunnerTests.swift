#if canImport(HuddleCore)
// Linux: AppKit/NSBitmapImageRep aren't available here; this suite only runs via Xcode on
// macOS (the CorePackage target never compiles this file's body).
#else
import AppKit
import XCTest
@testable import Agent_Huddle

/// Round-2 item F.3: "Blank" means decoded pixels are all one colour, not an empty file — the
/// old check (`!data.isEmpty`) could not catch a blank image (e.g. an all-black render from a
/// layout failure still has plenty of bytes). This proves `SnapshotRunner.isBlank` actually
/// catches a solid-colour bitmap and passes a real gradient.
final class SnapshotRunnerTests: XCTestCase {
    func testIsBlankDetectsASolidColorBitmap() {
        XCTAssertTrue(SnapshotRunner.isBlank(solidBitmap(color: .red, size: 20)))
        XCTAssertTrue(SnapshotRunner.isBlank(solidBitmap(color: .black, size: 20)))
    }

    func testIsBlankIsFalseForAGradient() {
        XCTAssertFalse(SnapshotRunner.isBlank(gradientBitmap(size: 20)))
    }

    private func solidBitmap(color: NSColor, size: Int) -> NSBitmapImageRep {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        color.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        image.unlockFocus()
        return NSBitmapImageRep(data: image.tiffRepresentation!)!
    }

    private func gradientBitmap(size: Int) -> NSBitmapImageRep {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        for x in 0..<size {
            NSColor(white: CGFloat(x) / CGFloat(size), alpha: 1).setFill()
            NSRect(x: x, y: 0, width: 1, height: size).fill()
        }
        image.unlockFocus()
        return NSBitmapImageRep(data: image.tiffRepresentation!)!
    }
}
#endif

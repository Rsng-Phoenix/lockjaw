import AppKit

/// The menu bar icon: a keyboard key with a lock. Outline + open lock when unlocked,
/// filled key with the lock cut out when locked, and a warning mark instead of the lock
/// when another app's secure typing hides key presses from the lock. Drawn as a template
/// image, so macOS colours it for light and dark menu bars.
enum MenuBarIcon {
    enum Kind: String {
        case unlocked
        /// Unlocked, with auto-lock paused.
        case paused
        case locked
        case lockedWarning
    }

    private static let size = NSSize(width: 18, height: 18)
    private static let cornerRatio: CGFloat = 0.24
    private static let outlineWidth: CGFloat = 1.4

    static func image(_ kind: Kind) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let key = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5),
                                   xRadius: rect.width * cornerRatio,
                                   yRadius: rect.width * cornerRatio)
            NSColor.black.set()
            let glyph = symbol(for: kind)
            if kind == .unlocked || kind == .paused {
                key.lineWidth = outlineWidth
                key.stroke()
                glyph?.draw(in: centred(glyph, in: rect))
            } else {
                key.fill()
                // Punch the glyph out of the filled key so the menu bar shows through.
                glyph?.draw(in: centred(glyph, in: rect), from: .zero, operation: .destinationOut,
                            fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        let state = kind == .unlocked ? "unlocked" : kind == .paused ? "auto-lock paused" : "locked"
        image.accessibilityDescription = "\(Config.appName): \(state)"
        return image
    }

    private static func symbol(for kind: Kind) -> NSImage? {
        let name: String
        switch kind {
        case .unlocked: name = "lock.open.fill"
        case .paused: name = "pause.fill"
        case .locked: name = "lock.fill"
        case .lockedWarning: name = "exclamationmark"
        }
        let config = NSImage.SymbolConfiguration(pointSize: 8, weight: .bold)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private static func centred(_ glyph: NSImage?, in rect: NSRect) -> NSRect {
        let glyphSize = glyph?.size ?? .zero
        return NSRect(x: rect.midX - glyphSize.width / 2, y: rect.midY - glyphSize.height / 2,
                      width: glyphSize.width, height: glyphSize.height)
    }
}

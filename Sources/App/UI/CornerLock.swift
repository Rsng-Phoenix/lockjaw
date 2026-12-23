import AppKit

/// The small glowing lock in the top-right corner of the main screen while locked, just
/// under the menu bar. It only shows that the Mac is locked: it never takes clicks.
/// The lock animation flies into it; the unlock animation flies out of it.
final class CornerLock {
    private let panel: NSPanel
    private let halo = CAShapeLayer()
    private var screenObserver: NSObjectProtocol?
    private static var side: CGFloat { Config.cornerLockSize }
    /// Room around the lock for its glow.
    private static var canvas: CGFloat { Config.cornerLockSize * 2 }

    init() {
        let canvas = Self.canvas
        panel = Glass.panel(size: NSSize(width: canvas, height: canvas))
        panel.ignoresMouseEvents = true
        let root = NSView(frame: NSRect(x: 0, y: 0, width: canvas, height: canvas))
        root.wantsLayer = true
        panel.contentView = root

        let haloRect = CGRect(x: 0, y: 0, width: canvas, height: canvas).insetBy(dx: 2, dy: 2)
        halo.path = CGPath(ellipseIn: haloRect, transform: nil)
        halo.fillColor = Glass.water.withAlphaComponent(0.35).cgColor
        root.layer?.addSublayer(halo)

        let side = Self.side
        let glass = Glass.blur(cornerRadius: side / 2)
        glass.frame = NSRect(x: (canvas - side) / 2, y: (canvas - side) / 2, width: side, height: side)
        let icon = Glass.symbol("lock.fill", size: side * 0.48, color: .white)
        icon.frame = glass.bounds
        icon.autoresizingMask = [.width, .height]
        glass.addSubview(icon)
        root.addSubview(glass)

        // A display plugged in or out, or the Dock moved, while locked: move to the new corner.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.panel.isVisible else { return }
            self.place()
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    /// Where the lock is now while shown (the unlock flight starts there).
    var shownCentre: NSPoint? {
        guard panel.isVisible else { return nil }
        return NSPoint(x: panel.frame.midX, y: panel.frame.midY)
    }

    /// Where the lock goes (AppKit screen coordinates), so the lock flight can end there.
    var centre: NSPoint? {
        guard let screen = NSScreen.screens.first else { return nil }
        let area = screen.visibleFrame
        let margin = Config.cornerLockMargin
        return NSPoint(x: area.maxX - margin - Self.side / 2, y: area.maxY - margin - Self.side / 2)
    }

    private func place() {
        guard let centre else { return }
        panel.setFrameOrigin(NSPoint(x: centre.x - Self.canvas / 2, y: centre.y - Self.canvas / 2))
    }

    func show() {
        guard centre != nil else {
            log.notice("corner.skipped reason=no-screen")
            return
        }
        place()
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        // Fade in with Core Animation, not the window's own fade: that one pauses while any
        // menu is open (it left the lock invisible), this one always runs.
        if let layer = panel.contentView?.layer {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            fade.duration = Config.cornerLockFadeIn
            layer.add(fade, forKey: "fadeIn")
        }
        log.notice("corner.shown x=\(Int(self.panel.frame.minX), privacy: .public) y=\(Int(self.panel.frame.minY), privacy: .public) visible=\(self.panel.isVisible, privacy: .public) onActiveSpace=\(self.panel.isOnActiveSpace, privacy: .public)")
        halo.removeAllAnimations()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 0.35
        breathe.toValue = 1
        breathe.duration = Config.cornerLockGlowSeconds / 2
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        halo.add(breathe, forKey: "breathe")
    }

    func hide() {
        if panel.isVisible { log.notice("corner.hidden") }
        halo.removeAllAnimations()
        panel.orderOut(nil)
    }
}

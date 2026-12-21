import AppKit

/// The small glass lock that appears next to the pointer when a real click is blocked,
/// so whoever clicks can tell the Mac is locked. It never takes clicks itself. Repeated
/// clicks keep the one sign up instead of stacking new ones.
final class ClickSign {
    private let panel: NSPanel
    private var hideWork: DispatchWorkItem?

    init() {
        let side = Config.clickSignSize
        panel = Glass.panel(size: NSSize(width: side, height: side))
        panel.ignoresMouseEvents = true
        let glass = Glass.blur(cornerRadius: side / 2)
        glass.frame = NSRect(x: 0, y: 0, width: side, height: side)
        let icon = Glass.symbol("lock.fill", size: side * 0.45, color: .white)
        icon.frame = glass.bounds
        icon.autoresizingMask = [.width, .height]
        glass.addSubview(icon)
        panel.contentView = glass
    }

    /// Shows the sign beside the pointer (AppKit screen coordinates).
    func show(at pointer: NSPoint) {
        hideWork?.cancel()
        let offset = Config.clickSignOffset
        panel.setFrameOrigin(NSPoint(x: pointer.x + offset.width,
                                     y: pointer.y + offset.height - Config.clickSignSize / 2))
        if !panel.isVisible || panel.alphaValue < 1 {
            if !panel.isVisible { panel.alphaValue = 0 }
            panel.orderFrontRegardless()
            Glass.fade(panel, to: 1, duration: Config.clickSignFadeIn)
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Glass.fade(self.panel, to: 0, duration: Config.clickSignFadeOut) {
                if self.panel.alphaValue == 0 { self.panel.orderOut(nil) }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.clickSignFadeIn + Config.clickSignHold,
                                      execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel.orderOut(nil)
    }
}

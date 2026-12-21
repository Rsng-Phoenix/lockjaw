import AppKit

/// The glass panel the fingerprint button opens: Touch ID, or type the Mac password.
/// Keys never reach this window directly; the lock catches them and feeds the dots here.
final class UnlockPanel {
    private static let size = NSSize(width: 340, height: 168)
    private static let maxDots = 24

    var onClose: (() -> Void)?

    private let panel = Glass.panel(size: size)
    private let content = Glass.blur(cornerRadius: 22)
    private let icon = Glass.symbol("touchid", size: 30, color: .white)
    private let subtitle = Glass.label("", size: 12, weight: .regular,
                                       color: NSColor.white.withAlphaComponent(0.75))
    private let dots = Glass.label(" ", size: 16, weight: .bold)
    private let hint = Glass.label("Return to unlock · Esc to close", size: 11, weight: .regular,
                                   color: NSColor.white.withAlphaComponent(0.55))

    init() {
        content.frame = NSRect(origin: .zero, size: Self.size)
        panel.contentView = content

        let title = Glass.label("Unlock", size: 16, weight: .semibold)
        let stack = NSStackView(views: [icon, title, subtitle, dots, hint])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        let close = ClickView(frame: NSRect(x: Self.size.width - 34, y: Self.size.height - 34,
                                            width: 26, height: 26))
        let closeIcon = Glass.symbol("xmark.circle.fill", size: 16,
                                     color: NSColor.white.withAlphaComponent(0.6))
        closeIcon.frame = close.bounds
        close.addSubview(closeIcon)
        close.onClick = { [weak self] in self?.onClose?() }
        content.addSubview(close)
    }

    var isVisible: Bool { panel.isVisible }

    var clickArea: CGRect? {
        panel.isVisible ? Glass.quartzRect(panel.frame) : nil
    }

    func show(on screen: NSScreen?, touchIDAvailable: Bool) {
        Glass.setSymbol(icon, touchIDAvailable ? "touchid" : "lock.fill", size: 30, color: .white)
        subtitle.stringValue = touchIDAvailable
            ? "Touch ID, or type your Mac password"
            : "Type your Mac password"
        setTypedCount(0)
        showHint("Return to unlock · Esc to close")
        if let area = (screen ?? Glass.activeScreen)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: area.midX - Self.size.width / 2,
                                         y: area.minY + area.height * 0.2))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Glass.fade(panel, to: 1, duration: 0.18)
    }

    func hide() {
        guard panel.isVisible else { return }
        Glass.fade(panel, to: 0, duration: 0.15) { [weak self] in
            guard let self, self.panel.alphaValue == 0 else { return }
            self.panel.orderOut(nil)
        }
    }

    func setTypedCount(_ count: Int) {
        dots.stringValue = count == 0 ? " " : String(repeating: "●", count: min(count, Self.maxDots))
    }

    func showHint(_ text: String) {
        hint.stringValue = text
    }

    func shake() {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -12, 12, -9, 9, -5, 5, 0]
        shake.duration = 0.35
        content.layer?.add(shake, forKey: "shake")
    }
}

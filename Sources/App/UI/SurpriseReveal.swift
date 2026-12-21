import AppKit

/// What someone sees instead of the app they tried to open: a glass card with a lock and
/// the owner's text (default "This Mac is locked") that gives a short "no" shake, like the
/// macOS login box after a wrong password, then fades. Never takes clicks.
final class SurpriseReveal {
    private static let cardSize = NSSize(width: 520, height: 150)

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(text: String) {
        hideWork?.cancel()
        panel?.orderOut(nil)
        guard let screen = Glass.activeScreen else { return }
        let frame = screen.frame
        let newPanel = Glass.panel(size: frame.size)
        newPanel.ignoresMouseEvents = true
        newPanel.setFrame(frame, display: false)

        let root = NSView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
        newPanel.contentView = root

        let card = Glass.blur(cornerRadius: 32)
        card.frame = NSRect(x: (frame.width - Self.cardSize.width) / 2,
                            y: (frame.height - Self.cardSize.height) / 2,
                            width: Self.cardSize.width, height: Self.cardSize.height)
        root.addSubview(card)
        let lock = Glass.symbol("lock.fill", size: 30, color: .white)
        lock.frame = NSRect(x: 0, y: Self.cardSize.height - 62, width: Self.cardSize.width, height: 36)
        card.addSubview(lock)
        let label = Glass.label(text, size: 30, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 24, y: 30, width: Self.cardSize.width - 48, height: 40)
        card.addSubview(label)

        // Pop the card from its centre.
        if let layer = card.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: card.frame.midX, y: card.frame.midY)
            let pop = CASpringAnimation(keyPath: "transform.scale")
            pop.fromValue = 0.6
            pop.toValue = 1
            pop.damping = 11
            pop.initialVelocity = 8
            pop.duration = pop.settlingDuration
            layer.add(pop, forKey: "pop")
        }
        shake(card)

        newPanel.alphaValue = 0
        newPanel.orderFrontRegardless()
        Glass.fade(newPanel, to: 1, duration: 0.15)
        panel = newPanel

        let work = DispatchWorkItem { [weak self, weak newPanel] in
            guard let newPanel else { return }
            Glass.fade(newPanel, to: 0, duration: 0.35) {
                newPanel.orderOut(nil)
                if self?.panel === newPanel { self?.panel = nil }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.surpriseRevealSeconds, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }

    /// A quick side-to-side "no" that settles, after the card has popped in.
    private func shake(_ card: NSView) {
        guard let layer = card.layer,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let distance = Config.surpriseShakeDistance
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0, -distance, distance, -distance * 0.6, distance * 0.6, -distance * 0.25, 0]
        shake.duration = Config.surpriseShakeSeconds
        shake.beginTime = CACurrentMediaTime() + Config.surpriseShakeDelay
        shake.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(shake, forKey: "shake")
    }
}

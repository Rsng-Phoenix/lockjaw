import AppKit

/// The punchline: a glass card with the owner's text pops up and bursts confetti out of
/// its edges like a party popper, then it is all gone in under two seconds. Shown
/// instead of the app the stranger picked. Never takes clicks.
final class SurpriseReveal {
    private static let cardSize = NSSize(width: 560, height: 200)
    private static let confettiColors: [NSColor] = [
        .systemPink, .systemYellow, .systemGreen, .systemBlue, .systemOrange, .systemPurple,
    ]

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
        let emoji = Glass.label("🎉", size: 46, weight: .regular)
        emoji.frame = NSRect(x: 0, y: Self.cardSize.height - 84, width: Self.cardSize.width, height: 56)
        let label = Glass.label(text, size: 40, weight: .heavy)
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 24, y: 42, width: Self.cardSize.width - 48, height: 52)
        card.addSubview(emoji)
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
        root.layer?.addSublayer(popper(around: card.frame))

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

    /// Confetti shot out from all round the card's edge in one short burst; the pieces
    /// arc out, fall a little and fade.
    private func popper(around card: NSRect) -> CAEmitterLayer {
        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: card.midX, y: card.midY)
        emitter.emitterShape = .rectangle
        emitter.emitterMode = .outline
        emitter.emitterSize = card.size
        emitter.emitterCells = Self.confettiColors.map { color in
            let cell = CAEmitterCell()
            cell.contents = Self.piece(color: color)
            cell.birthRate = 70
            cell.lifetime = 1.3
            cell.lifetimeRange = 0.3
            cell.velocity = 340
            cell.velocityRange = 160
            cell.emissionRange = .pi * 2
            cell.yAcceleration = -520
            cell.alphaSpeed = -0.7
            cell.spin = 4
            cell.spinRange = 8
            cell.scale = 0.8
            cell.scaleRange = 0.35
            return cell
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.surpriseBurstSeconds) {
            emitter.birthRate = 0
        }
        return emitter
    }

    private static func piece(color: NSColor) -> CGImage? {
        let size = NSSize(width: 8, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}

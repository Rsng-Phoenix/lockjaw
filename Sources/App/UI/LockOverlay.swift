import AppKit

/// The unlock animation: a water drop landing in the centre of every screen, sending
/// soft rings out past the corners, like a drop on still water. Never takes clicks.
final class LockOverlay {
    private var panels: [NSPanel] = []

    func playUnlock() {
        panels.forEach { $0.orderOut(nil) }
        panels = NSScreen.screens.map(ripplePanel(for:))
        panels.forEach { $0.orderFrontRegardless() }
        let shown = panels
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.unlockAnimationSeconds + 0.2) {
            [weak self] in
            shown.forEach { $0.orderOut(nil) }
            self?.panels.removeAll { panel in shown.contains { $0 === panel } }
        }
    }

    private func ripplePanel(for screen: NSScreen) -> NSPanel {
        let size = screen.frame.size
        let panel = Glass.panel(size: size)
        panel.ignoresMouseEvents = true
        panel.setFrame(screen.frame, display: false)
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        panel.contentView = root
        guard let canvas = root.layer else { return panel }

        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        // Big enough to pass the corners when fully grown.
        let radius = hypot(size.width, size.height) / 2 + 60
        let total = Config.unlockAnimationSeconds
        let water = NSColor(calibratedRed: 0.78, green: 0.92, blue: 1.0, alpha: 1)

        // The drop: a bright bead that lands and sinks.
        let drop = circle(radius: 14, centre: centre)
        drop.fillColor = NSColor.white.withAlphaComponent(0.9).cgColor
        drop.shadowColor = water.cgColor
        drop.shadowRadius = 18
        drop.shadowOpacity = 1
        drop.shadowOffset = .zero
        canvas.addSublayer(drop)
        splash(drop, duration: total * 0.3)

        // The rings: each one thinner and fainter than the last, like real ripples.
        // A light crest with a faint dark trough just inside reads as water, not a line.
        for index in 0..<Config.unlockRippleRings {
            let delay = Double(index) * Config.unlockRippleGap
            let duration = total - delay
            let strength = 1 - CGFloat(index) / CGFloat(Config.unlockRippleRings + 1)
            let width = 7 * strength + 1.5

            let crest = circle(radius: radius, centre: centre)
            crest.fillColor = nil
            crest.strokeColor = water.withAlphaComponent(0.85 * strength).cgColor
            crest.lineWidth = width
            crest.shadowColor = water.cgColor
            crest.shadowRadius = 10
            crest.shadowOpacity = Float(0.8 * strength)
            crest.shadowOffset = .zero

            let trough = circle(radius: radius - width * 1.6, centre: centre)
            trough.fillColor = nil
            trough.strokeColor = NSColor.black.withAlphaComponent(0.16 * strength).cgColor
            trough.lineWidth = width * 0.7

            for layer in [trough, crest] {
                canvas.addSublayer(layer)
                spread(layer, delay: delay, duration: duration, opacity: 1)
            }
        }

        // A faint sheen of water passing over the screen with the first ring.
        let sheen = circle(radius: radius, centre: centre)
        sheen.fillColor = water.withAlphaComponent(0.06).cgColor
        canvas.insertSublayer(sheen, at: 0)
        spread(sheen, delay: 0, duration: total * 0.8, opacity: 1)

        return panel
    }

    private func circle(radius: CGFloat, centre: CGPoint) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        layer.position = centre
        layer.path = CGPath(ellipseIn: layer.bounds, transform: nil)
        layer.opacity = 0
        return layer
    }

    /// The drop pops in, swells a little, and sinks away.
    private func splash(_ layer: CAShapeLayer, duration: TimeInterval) {
        let scale = CAKeyframeAnimation(keyPath: "transform.scale")
        scale.values = [0.2, 1.25, 0.4]
        scale.keyTimes = [0, 0.35, 1]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0]
        fade.keyTimes = [0, 0.2, 1]
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(group, forKey: "splash")
    }

    /// Grows a ring from a point to full size, fast at first and slowing like water,
    /// fading as it goes.
    private func spread(_ layer: CAShapeLayer, delay: TimeInterval, duration: TimeInterval,
                        opacity: Float) {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.01
        grow.toValue = 1
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.1, 0.55, 0.25, 1)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, opacity, opacity * 0.7, 0]
        fade.keyTimes = [0, 0.08, 0.6, 1]
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        layer.add(group, forKey: "spread")
    }
}

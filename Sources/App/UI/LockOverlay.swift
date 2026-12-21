import AppKit

/// The lock and unlock animations, on every screen, never taking clicks.
/// - Lock: rings close in from beyond the corners to the centre and meet in a pulse; with
///   the corner lock on, the glow then flies up into it.
/// - Unlock: the reverse: the corner lock flies to the centre and lands as a water drop,
///   and soft rings spread out past the corners.
/// When each part runs comes from LockTimeline / UnlockTimeline. With macOS "Reduce
/// motion" on, both become a short, gentle fade.
final class LockOverlay {
    private var panels: [NSPanel] = []
    private let water = Glass.water
    private var spaceObserver: NSObjectProtocol?

    init() {
        // A Space switch (3-finger swipe) animates the whole desktop; end ours at once
        // so the two never compete and the rings can't be left frozen mid-way.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop(reason: "space-change") }
    }

    deinit {
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
    }

    /// Removes any animation still on screen.
    func stop(reason: String) {
        guard !panels.isEmpty else { return }
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        log.notice("overlay.stopped reason=\(reason, privacy: .public)")
    }

    /// corner: where the corner lock sits (screen coordinates), or nil when it is off.
    func playUnlock(from corner: NSPoint?) {
        let timeline = UnlockTimeline(flies: corner != nil)
        play(duration: timeline.end) { canvas, screen in
            let size = screen.frame.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            if let start = corner.flatMap({ self.local($0, on: screen) }) {
                self.drawFlight(on: canvas, from: start, to: centre, startScale: 0.5, endScale: 1,
                                delay: 0, duration: timeline.rippleStart)
            }
            self.drawUnlock(on: canvas, size: size, timeline: timeline)
        }
    }

    /// corner: where the corner lock will sit, or nil when it is off. `landed` runs when the
    /// glow reaches the corner (or when the pulse ends without one), so the corner lock
    /// appears exactly where and when the glow arrives.
    func playLock(toward corner: NSPoint?, landed: @escaping () -> Void) {
        let timeline = LockTimeline(flies: corner != nil)
        play(duration: timeline.end) { canvas, screen in
            let size = screen.frame.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            self.drawLock(on: canvas, size: size, timeline: timeline)
            if let flightStart = timeline.flightStart,
               let end = corner.flatMap({ self.local($0, on: screen) }) {
                self.drawFlight(on: canvas, from: centre, to: end, startScale: 1, endScale: 0.5,
                                delay: flightStart, duration: Config.lockFlightSeconds)
            }
        }
        let wait = reduceMotion ? Config.reducedMotionSeconds : timeline.landed
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: landed)
    }

    // MARK: Shared

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func play(duration: TimeInterval, draw: @escaping (CALayer, NSScreen) -> Void) {
        panels.forEach { $0.orderOut(nil) }
        let total = reduceMotion ? Config.reducedMotionSeconds : duration
        panels = NSScreen.screens.map { screen in
            let panel = Glass.panel(size: screen.frame.size)
            panel.ignoresMouseEvents = true
            panel.setFrame(screen.frame, display: false)
            let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            root.wantsLayer = true
            panel.contentView = root
            if let canvas = root.layer {
                if reduceMotion {
                    drawFade(on: canvas, size: screen.frame.size, duration: total)
                } else {
                    draw(canvas, screen)
                }
            }
            return panel
        }
        panels.forEach { $0.orderFrontRegardless() }
        let shown = panels
        DispatchQueue.main.asyncAfter(deadline: .now() + total + Config.overlayRemovalPad) {
            [weak self] in
            shown.forEach { $0.orderOut(nil) }
            self?.panels.removeAll { panel in shown.contains { $0 === panel } }
        }
    }

    /// A screen point in the coordinates of that screen's animation layer, or nil when the
    /// point is on another screen.
    private func local(_ point: NSPoint, on screen: NSScreen) -> CGPoint? {
        guard screen.frame.contains(point) else { return nil }
        return CGPoint(x: point.x - screen.frame.minX, y: point.y - screen.frame.minY)
    }

    /// Big enough to pass the corners of a screen this size when fully grown.
    private func coverRadius(_ size: CGSize) -> CGFloat {
        hypot(size.width, size.height) / 2 + Config.ringCoverPadding
    }

    private func circle(radius: CGFloat, centre: CGPoint) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        layer.position = centre
        layer.path = CGPath(ellipseIn: layer.bounds, transform: nil)
        layer.opacity = 0
        return layer
    }

    /// A light crest with a faint dark trough just inside reads as water, not a line.
    /// The glow is a wide, faint stroke behind the crest, not a layer shadow: a shadow on
    /// a screen-sized layer is redrawn off-screen every frame and stutters when macOS is
    /// busy (for example during a 3-finger swipe).
    private func ring(index: Int, of count: Int, radius: CGFloat, centre: CGPoint) -> [CAShapeLayer] {
        let strength = 1 - CGFloat(index) / CGFloat(count + 1)
        let width = 7 * strength + 1.5
        let glow = circle(radius: radius, centre: centre)
        glow.fillColor = nil
        glow.strokeColor = water.withAlphaComponent(0.18 * strength).cgColor
        glow.lineWidth = width * 4
        let crest = circle(radius: radius, centre: centre)
        crest.fillColor = nil
        crest.strokeColor = water.withAlphaComponent(0.85 * strength).cgColor
        crest.lineWidth = width
        let trough = circle(radius: radius - width * 1.6, centre: centre)
        trough.fillColor = nil
        trough.strokeColor = NSColor.black.withAlphaComponent(0.16 * strength).cgColor
        trough.lineWidth = width * 0.7
        return [glow, trough, crest]
    }

    /// A bright dot with a soft halo (a second, larger faint dot instead of a shadow).
    private func glowingDot(radius: CGFloat, centre: CGPoint, alpha: CGFloat) -> [CAShapeLayer] {
        let halo = circle(radius: radius * 2.2, centre: centre)
        halo.fillColor = water.withAlphaComponent(0.25).cgColor
        let dot = circle(radius: radius, centre: centre)
        dot.fillColor = NSColor.white.withAlphaComponent(alpha).cgColor
        return [halo, dot]
    }

    private func animateScale(_ layer: CALayer, from: CGFloat, to: CGFloat, delay: TimeInterval,
                              duration: TimeInterval, timing: CAMediaTimingFunction,
                              opacity: [Float], keyTimes: [NSNumber]) {
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = from
        scale.toValue = to
        scale.timingFunction = timing
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = opacity
        fade.keyTimes = keyTimes
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = duration
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        layer.add(group, forKey: "move")
    }

    /// A glowing dot travelling between two points, shrinking or growing on the way.
    private func drawFlight(on canvas: CALayer, from start: CGPoint, to end: CGPoint,
                            startScale: CGFloat, endScale: CGFloat, delay: TimeInterval,
                            duration: TimeInterval) {
        for layer in glowingDot(radius: Config.flightDotRadius, centre: end, alpha: 0.95) {
            canvas.addSublayer(layer)
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: start)
            move.toValue = NSValue(point: end)
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = startScale
            scale.toValue = endScale
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.15, 0.85, 1]
            let group = CAAnimationGroup()
            group.animations = [move, scale, fade]
            group.duration = duration
            group.beginTime = CACurrentMediaTime() + delay
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            group.fillMode = .backwards
            layer.add(group, forKey: "flight")
        }
    }

    // MARK: Unlock: drop and spreading rings

    private func drawUnlock(on canvas: CALayer, size: CGSize, timeline: UnlockTimeline) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = coverRadius(size)
        let ripple = Config.unlockAnimationSeconds

        let dropLayers = glowingDot(radius: Config.dropRadius, centre: centre, alpha: 0.9)
        dropLayers.forEach(canvas.addSublayer)
        let splash = CAKeyframeAnimation(keyPath: "transform.scale")
        splash.values = [0.2, 1.25, 0.4]
        splash.keyTimes = [0, 0.35, 1]
        let splashFade = CAKeyframeAnimation(keyPath: "opacity")
        splashFade.values = [0, 1, 0]
        splashFade.keyTimes = [0, 0.2, 1]
        let splashGroup = CAAnimationGroup()
        splashGroup.animations = [splash, splashFade]
        splashGroup.duration = ripple * Config.unlockSplashShare
        splashGroup.beginTime = CACurrentMediaTime() + timeline.rippleStart
        splashGroup.fillMode = .backwards
        splashGroup.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dropLayers.forEach { $0.add(splashGroup, forKey: "splash") }

        let spreading = CAMediaTimingFunction(controlPoints: 0.1, 0.55, 0.25, 1)
        let count = timeline.ringStarts.count
        for (index, start) in timeline.ringStarts.enumerated() {
            for layer in ring(index: index, of: count, radius: radius, centre: centre) {
                canvas.addSublayer(layer)
                animateScale(layer, from: 0.01, to: 1, delay: start,
                             duration: timeline.duration(ofRingAt: index), timing: spreading,
                             opacity: [0, 1, 0.7, 0], keyTimes: [0, 0.08, 0.6, 1])
            }
        }

        let sheen = circle(radius: radius, centre: centre)
        sheen.fillColor = water.withAlphaComponent(0.06).cgColor
        canvas.insertSublayer(sheen, at: 0)
        animateScale(sheen, from: 0.01, to: 1, delay: timeline.rippleStart, duration: ripple * Config.unlockSheenShare,
                     timing: spreading, opacity: [0, 1, 0.7, 0], keyTimes: [0, 0.08, 0.6, 1])
    }

    // MARK: Lock: rings closing in, then a pulse

    private func drawLock(on canvas: CALayer, size: CGSize, timeline: LockTimeline) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = coverRadius(size)
        // Starts slow at the edges and speeds up as it closes, like water drawing in.
        let closing = CAMediaTimingFunction(controlPoints: 0.55, 0, 0.85, 0.45)
        let count = timeline.ringStarts.count
        for (index, start) in timeline.ringStarts.enumerated() {
            for layer in ring(index: index, of: count, radius: radius, centre: centre) {
                canvas.addSublayer(layer)
                animateScale(layer, from: 1, to: 0.02, delay: start, duration: timeline.ringTravel,
                             timing: closing, opacity: [0, 0.9, 1, 0], keyTimes: [0, 0.2, 0.85, 1])
            }
        }
        for layer in glowingDot(radius: Config.pulseRadius, centre: centre, alpha: 0.85) {
            canvas.addSublayer(layer)
            animateScale(layer, from: 0.3, to: 1.4, delay: timeline.pulseStart,
                         duration: timeline.pulseEnd - timeline.pulseStart,
                         timing: CAMediaTimingFunction(name: .easeOut), opacity: [0, 1, 0],
                         keyTimes: [0, 0.3, 1])
        }
    }

    // MARK: Reduce motion

    private func drawFade(on canvas: CALayer, size: CGSize, duration: TimeInterval) {
        let tint = CALayer()
        tint.frame = CGRect(origin: .zero, size: size)
        tint.backgroundColor = water.withAlphaComponent(0.08).cgColor
        tint.opacity = 0
        canvas.addSublayer(tint)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0]
        fade.keyTimes = [0, 0.4, 1]
        fade.duration = duration
        tint.add(fade, forKey: "fade")
    }
}

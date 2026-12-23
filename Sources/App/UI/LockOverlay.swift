import AppKit

/// The lock and unlock animations, on every screen, never taking clicks.
/// - Lock: a band of liquid glass (macOS's live blur, with lit edges) and soft rings close in
///   from beyond the corners and meet in a pulse; with the corner lock on, the glow then
///   flies up into it.
/// - Unlock: the reverse: the corner lock flies to the centre and lands as a water drop,
///   and the glass band and rings spread out past the corners.
/// When each part runs comes from LockTimeline / UnlockTimeline. With macOS "Reduce
/// motion" on, both become a short, gentle fade.
/// That is the "Glass rings" style; Settings → Look also offers Iris (a glass circle closes to
/// the centre, opens on unlock), Curtain (a glass sheet slides down, up on unlock), Pulse (one
/// ring of light from the centre), Fade and None.
final class LockOverlay {
    /// Spreading out: fast start, long gentle finish. Closing in: slow at the edges, faster
    /// towards the centre, like water drawing in.
    private static let spreading = CAMediaTimingFunction(controlPoints: 0.1, 0.55, 0.25, 1)
    private static let closing = CAMediaTimingFunction(controlPoints: 0.55, 0, 0.85, 0.45)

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
        let style = AppSettings.shared.lockAnimation
        guard style == .glassRings else {
            playSimple(style, locking: false)
            return
        }
        let timeline = UnlockTimeline(flies: corner != nil)
        play(duration: timeline.end) { canvas, screen, glass in
            let size = screen.frame.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            if let start = corner.flatMap({ self.local($0, on: screen) }) {
                self.drawFlight(on: canvas, from: start, to: centre, startScale: 0.5, endScale: 1,
                                delay: 0, duration: timeline.rippleStart)
            }
            self.drawGlassBand(glass, on: canvas, size: size, growing: true,
                               delay: timeline.rippleStart, duration: Config.unlockAnimationSeconds)
            self.drawUnlock(on: canvas, size: size, timeline: timeline)
        }
    }

    /// corner: where the corner lock will sit, or nil when it is off. `landed` runs when the
    /// glow reaches the corner (or when the pulse ends without one), so the corner lock
    /// appears exactly where and when the glow arrives.
    func playLock(toward corner: NSPoint?, landed: @escaping () -> Void) {
        let style = AppSettings.shared.lockAnimation
        guard style == .glassRings else {
            let seconds = playSimple(style, locking: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: landed)
            return
        }
        let timeline = LockTimeline(flies: corner != nil)
        play(duration: timeline.end) { canvas, screen, glass in
            let size = screen.frame.size
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            self.drawGlassBand(glass, on: canvas, size: size, growing: false,
                               delay: 0, duration: timeline.ringsEnd)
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

    /// The styles other than Glass rings; gives how long it runs (when the corner lock appears).
    @discardableResult
    private func playSimple(_ style: LockAnimationStyle, locking: Bool) -> TimeInterval {
        let seconds = Config.simpleAnimationSeconds
        switch style {
        case .none:
            stop(reason: "style-none")
            return 0
        case .fade:
            play(duration: Config.reducedMotionSeconds, fadeOnly: true) { _, _, _ in }
            return Config.reducedMotionSeconds
        case .iris:
            play(duration: seconds) { canvas, screen, glass in
                self.drawIris(glass, on: canvas, size: screen.frame.size, locking: locking, duration: seconds)
            }
        case .curtain:
            play(duration: seconds) { canvas, screen, glass in
                self.drawCurtain(glass, on: canvas, size: screen.frame.size, locking: locking, duration: seconds)
            }
        case .glassRings:
            assertionFailure("Glass rings is played by playLock / playUnlock themselves")
            return 0
        case .pulse:
            play(duration: seconds, withGlass: false) { canvas, screen, _ in
                self.drawPulse(on: canvas, size: screen.frame.size, duration: seconds)
            }
        }
        return reduceMotion ? Config.reducedMotionSeconds : seconds
    }

    /// `withGlass` false: no live blur is made (the style draws only light).
    private func play(duration: TimeInterval, fadeOnly: Bool = false, withGlass: Bool = true,
                      draw: @escaping (_ canvas: CALayer, _ screen: NSScreen, _ glass: CAShapeLayer) -> Void) {
        panels.forEach { $0.orderOut(nil) }
        let fadeOnly = fadeOnly || reduceMotion
        let total = fadeOnly ? Config.reducedMotionSeconds : duration
        panels = NSScreen.screens.map { screen in
            let panel = Glass.panel(size: screen.frame.size)
            panel.ignoresMouseEvents = true
            panel.setFrame(screen.frame, display: false)
            let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            root.wantsLayer = true
            panel.contentView = root
            // The glass view goes underneath; the rings, glow and edges are drawn on top in
            // a layer-hosting view of their own. (Layers added by hand to a view that also has
            // subviews are dropped by AppKit, which made the whole animation disappear.)
            let glass = fadeOnly ? nil : withGlass ? addGlass(to: root) : CAShapeLayer()
            let canvas = addCanvas(to: root)
            if let glass {
                draw(canvas, screen, glass)
            } else {
                drawFade(on: canvas, size: screen.frame.size, duration: total)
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

    // MARK: Liquid glass

    /// A full-screen layer of macOS's own live glass (the frosted material of menus and the
    /// Dock: it blurs whatever is on screen behind it, without the app reading the screen),
    /// shown only through the returned mask.
    private func addGlass(to root: NSView) -> CAShapeLayer {
        let glass = NSVisualEffectView(frame: root.bounds)
        glass.material = .fullScreenUI
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.wantsLayer = true
        root.addSubview(glass)
        let mask = CAShapeLayer()
        mask.fillRule = .evenOdd
        mask.fillColor = NSColor.black.cgColor
        mask.frame = root.bounds
        mask.opacity = 0
        glass.layer?.mask = mask
        return mask
    }

    /// A view whose layer is ours alone (layer-hosting), so AppKit never removes what we
    /// draw into it.
    private func addCanvas(to root: NSView) -> CALayer {
        let host = NSView(frame: root.bounds)
        let layer = CALayer()
        layer.frame = root.bounds
        host.layer = layer
        host.wantsLayer = true
        root.addSubview(host)
        return layer
    }

    /// A ring of the given middle radius and width, as one shape (outer circle minus inner).
    private func bandPath(centre: CGPoint, radius: CGFloat, width: CGFloat) -> CGPath {
        let outer = max(radius + width / 2, 0.5)
        let inner = max(radius - width / 2, 0.25)
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: centre.x - outer, y: centre.y - outer, width: outer * 2, height: outer * 2))
        path.addEllipse(in: CGRect(x: centre.x - inner, y: centre.y - inner, width: inner * 2, height: inner * 2))
        return path
    }

    /// The band of glass travelling out from the centre (unlock) or in from the edges
    /// (lock), with lit edges and a faint rainbow fringe like light passing through glass.
    private func drawGlassBand(_ glass: CAShapeLayer, on canvas: CALayer, size: CGSize,
                               growing: Bool, delay: TimeInterval, duration: TimeInterval) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let far = coverRadius(size) + Config.glassBandWidth
        let (from, to): (CGFloat, CGFloat) = growing ? (0, far) : (far, 0)
        let width = Config.glassBandWidth
        let timing = growing ? Self.spreading : Self.closing
        let fade: [Float] = [0, 1, 1, 0]
        let fadeTimes: [NSNumber] = [0, 0.1, 0.75, 1]

        func animate(_ layer: CAShapeLayer, radiusOffset: CGFloat, bandWidth: CGFloat) {
            let move = CABasicAnimation(keyPath: "path")
            move.fromValue = bandPath(centre: centre, radius: from + radiusOffset, width: bandWidth)
            move.toValue = bandPath(centre: centre, radius: to + radiusOffset, width: bandWidth)
            move.timingFunction = timing
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = fade
            opacity.keyTimes = fadeTimes
            let group = CAAnimationGroup()
            group.animations = [move, opacity]
            group.duration = duration
            group.beginTime = CACurrentMediaTime() + delay
            group.fillMode = .backwards
            layer.add(group, forKey: "band")
        }

        animate(glass, radiusOffset: 0, bandWidth: width)

        // Lit edges: a bright line at each side of the band, and a faint pink / cyan pair
        // just apart, the way glass splits light at its edge.
        let edges: [(offset: CGFloat, color: NSColor, alpha: CGFloat)] = [
            (width / 2, .white, Config.glassOuterEdgeAlpha),
            (-width / 2, .white, Config.glassInnerEdgeAlpha),
            (width / 2 + Config.glassFringeOffset, .systemPink, Config.glassFringeAlpha),
            (width / 2 - Config.glassFringeOffset, .systemTeal, Config.glassFringeAlpha),
        ]
        for edge in edges {
            let line = CAShapeLayer()
            line.frame = CGRect(origin: .zero, size: size)
            line.fillRule = .evenOdd
            line.fillColor = edge.color.withAlphaComponent(edge.alpha).cgColor
            line.opacity = 0
            canvas.addSublayer(line)
            animate(line, radiusOffset: edge.offset, bandWidth: Config.glassEdgeWidth)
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

        let spreading = Self.spreading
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
        let closing = Self.closing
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

    // MARK: Iris, Curtain, Pulse

    /// Shows the glass through a mask that changes from `from` to `to`, with a lit `edge` line
    /// moving from `edgeFrom` to `edgeTo`; both fade out at the end.
    private func animateGlass(_ glass: CAShapeLayer, from: CGPath, to: CGPath, edge: CAShapeLayer,
                              edgeFrom: CGPath, edgeTo: CGPath, on canvas: CALayer,
                              locking: Bool, duration: TimeInterval) {
        func group(_ fromValue: CGPath, _ toValue: CGPath) -> CAAnimationGroup {
            let move = CABasicAnimation(keyPath: "path")
            move.fromValue = fromValue
            move.toValue = toValue
            move.timingFunction = locking ? Self.closing : Self.spreading
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.08, 0.8, 1]
            let both = CAAnimationGroup()
            both.animations = [move, fade]
            both.duration = duration
            both.fillMode = .backwards
            return both
        }
        glass.fillRule = .evenOdd
        glass.add(group(from, to), forKey: "glass")
        edge.opacity = 0
        canvas.addSublayer(edge)
        edge.add(group(edgeFrom, edgeTo), forKey: "edge")
    }

    private func edgeLayer(size: CGSize) -> CAShapeLayer {
        let edge = CAShapeLayer()
        edge.frame = CGRect(origin: .zero, size: size)
        edge.fillColor = nil
        edge.strokeColor = NSColor.white.withAlphaComponent(Config.glassOuterEdgeAlpha).cgColor
        edge.lineWidth = Config.glassEdgeWidth
        return edge
    }

    /// Iris: the glass covers all but a circle; the circle shrinks to the centre on lock (the
    /// screen fills with glass) and grows from it on unlock.
    private func drawIris(_ glass: CAShapeLayer, on canvas: CALayer, size: CGSize, locking: Bool,
                          duration: TimeInterval) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let far = coverRadius(size)
        func circle(_ radius: CGFloat) -> CGPath {
            let r = max(radius, 0.5)
            return CGPath(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2), transform: nil)
        }
        func covered(_ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addRect(CGRect(origin: .zero, size: size))
            path.addPath(circle(radius))
            return path
        }
        let (start, end): (CGFloat, CGFloat) = locking ? (far, 0) : (0, far)
        animateGlass(glass, from: covered(start), to: covered(end), edge: edgeLayer(size: size),
                     edgeFrom: circle(start), edgeTo: circle(end), on: canvas, locking: locking, duration: duration)
    }

    /// Curtain: a glass sheet slides down from the top on lock, and back up on unlock.
    private func drawCurtain(_ glass: CAShapeLayer, on canvas: CALayer, size: CGSize, locking: Bool,
                             duration: TimeInterval) {
        func sheet(_ height: CGFloat) -> CGPath {
            CGPath(rect: CGRect(x: 0, y: size.height - height, width: size.width, height: height), transform: nil)
        }
        func line(_ height: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: size.height - height))
            path.addLine(to: CGPoint(x: size.width, y: size.height - height))
            return path
        }
        let (start, end): (CGFloat, CGFloat) = locking ? (0, size.height) : (size.height, 0)
        animateGlass(glass, from: sheet(start), to: sheet(end), edge: edgeLayer(size: size),
                     edgeFrom: line(start), edgeTo: line(end), on: canvas, locking: locking, duration: duration)
    }

    /// Pulse: one soft ring of light spreads from the centre, after a glow there.
    private func drawPulse(on canvas: CALayer, size: CGSize, duration: TimeInterval) {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        for layer in glowingDot(radius: Config.pulseRadius, centre: centre, alpha: 0.85) {
            canvas.addSublayer(layer)
            animateScale(layer, from: 0.3, to: 1.4, delay: 0, duration: duration * Config.pulseGlowShare,
                         timing: CAMediaTimingFunction(name: .easeOut), opacity: [0, 1, 0], keyTimes: [0, 0.3, 1])
        }
        for layer in ring(index: 0, of: 1, radius: coverRadius(size), centre: centre) {
            canvas.addSublayer(layer)
            let start = duration * Config.pulseRingStartShare
            animateScale(layer, from: 0.01, to: 1, delay: start, duration: duration - start,
                         timing: Self.spreading, opacity: [0, 1, 0.7, 0], keyTimes: [0, 0.08, 0.6, 1])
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

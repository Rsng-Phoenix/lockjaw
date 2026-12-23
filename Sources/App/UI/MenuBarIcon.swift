import AppKit

/// The menu bar icon: an open laptop, drawn in one colour (a template image, so macOS colours
/// it for light and dark menu bars).
/// - unlocked: outline · Mac kept awake: the screen lights up (filled)
/// - locked: a lock on the screen and the keyboard dark · paused: pause bars on the screen
/// - warning (another app's secure typing hides keys from the lock): "!" instead of the lock
/// Drawn on a 24-unit grid (y down) scaled to the menu bar size.
enum MenuBarIcon {
    private static let size = NSSize(width: 18, height: 18)
    private static var unit: CGFloat { size.width / 24 }

    static func image(_ look: IconLook, description: String) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            draw(look)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "\(Config.appName): \(description)"
        return image
    }

    // MARK: Drawing

    private static func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: x * unit, y: size.height - y * unit)
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x * unit, y: size.height - (y + h) * unit,
                                         width: w * unit, height: h * unit),
                     xRadius: r * unit, yRadius: r * unit)
    }

    /// Fills or strokes in the icon colour, or punches a hole (for marks on a filled shape).
    private static func paint(_ path: NSBezierPath, stroke width: CGFloat? = nil, cut: Bool = false, alpha: CGFloat = 1,
                              cap: NSBezierPath.LineCapStyle = .round) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = cut ? .destinationOut : .sourceOver
        NSColor.black.withAlphaComponent(alpha).set()
        if let width {
            path.lineWidth = width * unit
            path.lineCapStyle = cap
            path.lineJoinStyle = .round
            path.stroke()
        } else {
            path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func draw(_ look: IconLook) {
        // Screen.
        let screen = rect(5, 2.8, 14, 10.4, 1.3)
        // Lit: filled out to the outline's outer edge, so the screen keeps its size.
        if look.screenLit { paint(rect(4.35, 2.15, 15.3, 11.7, 1.95)) } else { paint(screen, stroke: 1.3) }

        // Keyboard deck in perspective, its keys and trackpad, and the front edge.
        let deck = NSBezierPath()
        deck.move(to: p(4.6, 14.4)); deck.line(to: p(19.4, 14.4)); deck.line(to: p(22, 19.6)); deck.line(to: p(2, 19.6)); deck.close()
        paint(deck, stroke: 1.3)
        let dark = CGFloat(look.keyboardDark)
        if dark > 0 { paint(deck, alpha: dark) }
        let keys = NSBezierPath()
        keys.move(to: p(5.6, 16.0)); keys.line(to: p(18.4, 16.0))
        // Square ends, so the gaps between the keys stay open.
        keys.setLineDash([1.1 * unit, 0.9 * unit], count: 2, phase: 0)
        let trackpad = rect(10.2, 17.4, 3.6, 0.8, 0.35)   // clear of the keys and the deck edge
        // Keys and trackpad: drawn on the open deck, cut out of the dark one, blended in
        // between so the animation has no jump.
        if dark < 1 {
            paint(keys, stroke: 1.0, alpha: 1 - dark, cap: .butt)
            paint(trackpad, stroke: 0.7, alpha: 1 - dark)
        }
        if dark > 0 {
            paint(keys, stroke: 1.0, cut: true, alpha: dark, cap: .butt)
            paint(trackpad, stroke: 0.7, cut: true, alpha: dark)
        }
        let front = NSBezierPath()
        front.move(to: p(2, 20.8)); front.line(to: p(22, 20.8))
        paint(front, stroke: 1.2)

        // A mark on the screen.
        switch look.mark {
        case .pause:
            paint(rect(9.4, 5.2, 1.8, 5.6, 0.5), cut: look.screenLit)
            paint(rect(12.8, 5.2, 1.8, 5.6, 0.5), cut: look.screenLit)
        case .warning:
            paint(rect(11.2, 4.6, 1.6, 4.6, 0.6), cut: look.screenLit)
            paint(NSBezierPath(ovalIn: NSRect(x: 11.15 * unit, y: size.height - 11.5 * unit,
                                              width: 1.7 * unit, height: 1.7 * unit)), cut: look.screenLit)
        case .none:
            break
        }

        // The lock (cut out of a lit screen so it still shows).
        if let pose = look.lock, look.mark != .warning {
            drawLock(pose, cut: look.screenLit)
        }
    }

    private static func drawLock(_ pose: LockPose, cut: Bool) {
        NSGraphicsContext.saveGraphicsState()
        // Squash around the lock's bottom centre, then move it by its offset.
        let anchor = p(12, 11.6)
        let transform = NSAffineTransform()
        transform.translateX(by: anchor.x, yBy: anchor.y - CGFloat(pose.offsetY) * unit)
        transform.scaleX(by: CGFloat(pose.scaleX), yBy: CGFloat(pose.scaleY))
        transform.translateX(by: -anchor.x, yBy: -anchor.y)
        transform.concat()
        let alpha = CGFloat(pose.alpha)
        let lift = CGFloat(pose.shackleOpen) * 1.3
        let shackle = NSBezierPath()
        shackle.move(to: p(10.3, 7.8 - lift))
        shackle.line(to: p(10.3, 6.4 - lift))
        shackle.appendArc(withCenter: p(12, 6.4 - lift), radius: 1.7 * unit, startAngle: 180, endAngle: 0, clockwise: true)
        shackle.line(to: p(13.7, 7.8 - lift))
        paint(shackle, stroke: 1.3, cut: cut, alpha: alpha)
        paint(rect(9, 7.4, 6, 4.2, 0.9), cut: cut, alpha: alpha)
        NSGraphicsContext.restoreGraphicsState()
    }
}

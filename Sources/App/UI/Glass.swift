import AppKit

/// Shared building blocks for Lockjaw's floating glass windows.
enum Glass {
    /// The light water blue of the lock and unlock animations and the corner lock.
    static let water = NSColor(calibratedRed: 0.78, green: 0.92, blue: 1.0, alpha: 1)

    /// A borderless floating window above everything, on every Space, that never
    /// activates Lockjaw (so the app you were in keeps focus).
    static func panel(size: NSSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary,
                                    .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    static func blur(cornerRadius: CGFloat) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        return view
    }

    static func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImageView {
        let view = NSImageView()
        setSymbol(view, name, size: size, color: color)
        return view
    }

    static func setSymbol(_ view: NSImageView, _ name: String, size: CGFloat, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        view.contentTintColor = color
    }

    static func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .medium,
                      color: NSColor = .white) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.alignment = .center
        return label
    }

    /// The screen the mouse pointer is on.
    static var activeScreen: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
    }

    /// AppKit measures from the bottom-left of the main screen; input events measure
    /// from its top-left. Converts a window frame for comparing with click positions.
    static func quartzRect(_ frame: NSRect) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: frame.minX, y: mainHeight - frame.maxY,
                      width: frame.width, height: frame.height)
    }

    static func fade(_ panel: NSPanel, to alpha: CGFloat, duration: TimeInterval,
                     then completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = alpha
        }, completionHandler: completion)
    }
}

/// A view that runs an action when clicked, even though Lockjaw is not the active app.
final class ClickView: NSView {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
}

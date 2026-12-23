import AppKit

/// "Cover the screen while locked": a blur (or black) over every screen so nobody can read
/// it, while agents keep running underneath. It sits just under the menu bar's level: above
/// apps and the Dock, below Lockjaw's own panels and macOS's Touch ID window, so unlocking
/// still works as usual. Not a security lock: the Mac stays signed in.
final class PrivacyCover {
    private var panels: [NSWindow] = []
    private var screenObserver: NSObjectProtocol?
    private var black = false
    /// Between show() and hide(): also when no screen existed then (the lid shut with no other
    /// display), so the cover is built as soon as one comes.
    private var wanted = false

    var isShown: Bool { !panels.isEmpty }
    /// The black cover is up (the blackout's condition).
    var isBlackShown: Bool { isShown && black }

    func show(black: Bool) {
        self.black = black
        wanted = true
        build()
        panels.forEach { panel in
            // Fully shown at once, faded in by Core Animation: the window's own fade pauses
            // while a menu is open (it can be, right after a right-click lock), which would
            // leave the screen uncovered.
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            if let layer = panel.contentView?.layer {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.duration = Config.coverFadeSeconds
                layer.add(fade, forKey: "fadeIn")
            }
        }
        if screenObserver == nil {
            // A display plugged in or out while covered: cover the new layout.
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.wanted else { return }
                self.build()
                self.panels.forEach { $0.orderFrontRegardless() }
            }
        }
        let style = black ? "black" : "blur"
        if isShown {
            log.notice("cover.shown style=\(style, privacy: .public)")
        } else {
            log.notice("cover.waiting style=\(style, privacy: .public) reason=no-screen")
        }
    }

    /// Quitting: gone right away (the run loop may not turn again for a fade).
    func hideAtOnce() {
        wanted = false
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    func hide() {
        wanted = false
        guard isShown else { return }
        let old = panels
        panels.removeAll()
        // Faded out by Core Animation too (the window's own fade pauses while a menu is open),
        // then taken away.
        old.forEach { panel in
            guard let view = panel.contentView else { return }
            // From where the fade-in is now (it may still be playing), down to nothing.
            let from = view.layer?.presentation()?.opacity ?? 1
            view.alphaValue = 0   // AppKit keeps the view's layer at this
            if let layer = view.layer {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = from
                fade.toValue = 0
                fade.duration = Config.coverFadeSeconds
                layer.add(fade, forKey: "fadeOut")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.coverFadeSeconds) {
            old.forEach { $0.orderOut(nil) }
        }
        log.notice("cover.hidden")
    }

    private func build() {
        panels.forEach { $0.orderOut(nil) }
        panels = NSScreen.screens.map { screen in
            let panel = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            panel.hasShadow = false
            panel.setFrame(screen.frame, display: false)
            panel.contentView = black ? blackView(screen.frame.size) : blurView(screen.frame.size)
            return panel
        }
    }

    private func blackView(_ size: NSSize) -> NSView {
        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        addLabel(to: view)
        return view
    }

    private func blurView(_ size: NSSize) -> NSView {
        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .fullScreenUI
        blur.wantsLayer = true   // for the fade-in
        blur.blendingMode = .behindWindow
        blur.state = .active
        let dim = NSView(frame: blur.bounds)
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(Config.coverDimAlpha).cgColor
        dim.autoresizingMask = [.width, .height]
        blur.addSubview(dim)
        addLabel(to: blur)
        return blur
    }

    private func addLabel(to view: NSView) {
        // The owner's words (Settings → Privacy); none when they emptied the box.
        guard let text = CoverText.shown(AppSettings.shared.coverText) else { return }
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: Config.coverTextSize, weight: .medium)
        label.textColor = NSColor.white.withAlphaComponent(Config.coverTextAlpha)
        label.sizeToFit()
        label.frame.origin = NSPoint(x: (view.bounds.width - label.frame.width) / 2,
                                     y: (view.bounds.height - label.frame.height) / 2)
        label.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        view.addSubview(label)
    }
}

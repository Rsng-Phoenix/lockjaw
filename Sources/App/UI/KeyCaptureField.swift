import AppKit
import Carbon
import SwiftUI

/// The box where a new KeyLock password is typed. It records physical keys + Shift
/// (the same way the lock reads them), shows only dots, and turns on macOS secure
/// typing while focused so no other app can read the keys.
struct KeyCaptureField: NSViewRepresentable {
    @Binding var tokens: [KeyToken]
    var placeholder: String
    var onSubmit: () -> Void = {}

    func makeNSView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onChange = { tokens = $0 }
        view.onSubmit = onSubmit
        return view
    }

    func updateNSView(_ view: KeyCaptureView, context: Context) {
        view.tokens = tokens
        view.placeholder = placeholder
        view.onChange = { tokens = $0 }
        view.onSubmit = onSubmit
    }
}

final class KeyCaptureView: NSView {
    var tokens: [KeyToken] = [] { didSet { needsDisplay = true } }
    var placeholder = "" { didSet { needsDisplay = true } }
    var onChange: (([KeyToken]) -> Void)?
    var onSubmit: (() -> Void)?

    private var secureTypingOn = false
    private var isFocused = false { didSet { needsDisplay = true } }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 30) }

    override func becomeFirstResponder() -> Bool {
        if !secureTypingOn {
            EnableSecureEventInput()
            secureTypingOn = true
        }
        isFocused = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        turnOffSecureTyping()
        isFocused = false
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { turnOffSecureTyping() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == KeyCodes.tab {
            window?.selectNextKeyView(self)
            return
        }
        let flags = event.modifierFlags
        let action = KeyEntry.action(keyCode: event.keyCode, shift: flags.contains(.shift),
                                     command: flags.contains(.command),
                                     control: flags.contains(.control),
                                     isRepeat: event.isARepeat)
        switch action {
        case .add(let token):
            guard tokens.count < Config.maximumPasswordLength else { NSSound.beep(); return }
            tokens.append(token)
            onChange?(tokens)
        case .removeLast:
            if !tokens.isEmpty { tokens.removeLast() }
            onChange?(tokens)
        case .submit:
            onSubmit?()
        case .cancel, .ignore:
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 1, dy: 1)
        let shape = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
        NSColor.textBackgroundColor.setFill()
        shape.fill()
        (isFocused ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        shape.lineWidth = isFocused ? 2 : 1
        shape.stroke()

        let text: String
        let color: NSColor
        if tokens.isEmpty {
            text = placeholder
            color = .placeholderTextColor
        } else {
            text = String(repeating: "●", count: tokens.count)
            color = .labelColor
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: color,
        ]
        let size = text.size(withAttributes: attributes)
        text.draw(at: NSPoint(x: 9, y: (bounds.height - size.height) / 2),
                  withAttributes: attributes)
    }

    private func turnOffSecureTyping() {
        if secureTypingOn {
            DisableSecureEventInput()
            secureTypingOn = false
        }
    }
}

// Draws the app icon (a dark glass tile with a white lock and a green ring) as a 1024 px PNG.
// Usage: swift tools/MakeIcon.swift <output.png>
import AppKit

let size = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let s = CGFloat(size)
let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
let shape = NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18)
NSGradient(starting: NSColor(red: 0.16, green: 0.18, blue: 0.24, alpha: 1),
           ending: NSColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 1))?
    .draw(in: shape, angle: -90)
NSColor.white.withAlphaComponent(0.12).setStroke()
shape.lineWidth = s * 0.006
shape.stroke()

let ringRect = tile.insetBy(dx: s * 0.14, dy: s * 0.14)
let ring = NSBezierPath(ovalIn: ringRect)
ring.lineWidth = s * 0.022
NSColor(red: 0.20, green: 0.85, blue: 0.45, alpha: 0.9).setStroke()
ring.stroke()

let config = NSImage.SymbolConfiguration(pointSize: s * 0.3, weight: .semibold)
if let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let tinted = NSImage(size: lock.size, flipped: false) { rect in
        lock.draw(in: rect)
        NSColor.white.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    let origin = NSPoint(x: tile.midX - lock.size.width / 2, y: tile.midY - lock.size.height / 2)
    tinted.draw(in: NSRect(origin: origin, size: lock.size))
}

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output))

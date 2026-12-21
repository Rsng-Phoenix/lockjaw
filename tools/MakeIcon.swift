// Draws the Lockjaw icon as a 1024 px PNG: a keyboard key holding a lock, on soft water rings.
//   swift tools/MakeIcon.swift <output.png> [dark|light]
// dark  = the app icon (default); light = the version shown inside the app in light mode.
import AppKit

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "icon.png"
let dark = arguments.count > 2 ? arguments[2] != "light" : true
let size = 1024

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else { exit(1) }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let s = CGFloat(size)
// Apple's icon grid: the tile fills about 80% of the canvas.
let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
let tileShape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
let groundTop = dark ? NSColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1)
                     : NSColor(red: 0.16, green: 0.55, blue: 0.72, alpha: 1)
let groundBottom = dark ? NSColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 1)
                        : NSColor(red: 0.04, green: 0.16, blue: 0.32, alpha: 1)
NSGradient(starting: groundTop, ending: groundBottom)?.draw(in: tileShape, angle: -90)
NSColor.white.withAlphaComponent(0.10).setStroke()
tileShape.lineWidth = s * 0.004
tileShape.stroke()

// Water rings, fainter towards the edge.
NSGraphicsContext.saveGraphicsState()
tileShape.addClip()
for index in 0..<4 {
    let inset = tile.width * (0.06 + CGFloat(index) * 0.085)
    let ring = NSBezierPath(ovalIn: tile.insetBy(dx: inset, dy: inset))
    let alpha = 0.07 + CGFloat(index) * 0.05
    (dark ? NSColor(red: 0.6, green: 0.88, blue: 1, alpha: alpha)
          : NSColor.white.withAlphaComponent(alpha + 0.03)).setStroke()
    ring.lineWidth = tile.width * 0.012 - CGFloat(index) * 1.5
    ring.stroke()
}
NSGraphicsContext.restoreGraphicsState()

// The key: a rounded square with a soft shadow below it.
let key = tile.insetBy(dx: tile.width * 0.30, dy: tile.width * 0.30)
let keyRadius = tile.width * 0.07
NSColor.black.withAlphaComponent(0.35).setFill()
NSBezierPath(roundedRect: key.offsetBy(dx: 0, dy: -tile.width * 0.025), xRadius: keyRadius,
             yRadius: keyRadius).fill()
let keyShape = NSBezierPath(roundedRect: key, xRadius: keyRadius, yRadius: keyRadius)
NSGradient(starting: dark ? NSColor(white: 0.32, alpha: 1) : .white,
           ending: dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.86, alpha: 1))?
    .draw(in: keyShape, angle: -90)
if dark {
    NSColor.white.withAlphaComponent(0.25).setStroke()
    keyShape.lineWidth = s * 0.003
    keyShape.stroke()
}

// The lock on the key.
let lockColor = dark ? NSColor.white : NSColor(red: 0.05, green: 0.22, blue: 0.36, alpha: 1)
let config = NSImage.SymbolConfiguration(pointSize: tile.width * 0.17, weight: .bold)
if let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let tinted = NSImage(size: lock.size, flipped: false) { rect in
        lock.draw(in: rect)
        lockColor.set()
        rect.fill(using: .sourceAtop)
        return true
    }
    tinted.draw(in: NSRect(x: key.midX - lock.size.width / 2, y: key.midY - lock.size.height / 2,
                           width: lock.size.width, height: lock.size.height))
}

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: output))

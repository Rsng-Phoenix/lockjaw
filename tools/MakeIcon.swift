// Draws the Lockjaw icon as a 1024 px PNG: an open MacBook (screen up, keyboard and trackpad
// visible) with a gold lock on its screen.
//   swift tools/MakeIcon.swift <output.png> [dark|light]
// dark  = the app icon (default); light = the version shown inside the app in light mode.
// Drawn on a 100-unit grid (y down, like the design drafts) mapped onto Apple's icon tile.
import AppKit

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "icon.png"
let mode = arguments.count > 2 ? arguments[2] : "dark"
guard mode == "dark" || mode == "light" else {
    FileHandle.standardError.write("MakeIcon: the style must be dark or light, not \(mode)\n".data(using: .utf8)!)
    exit(2)
}
let dark = mode == "dark"
let size = 1024

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else {
    FileHandle.standardError.write("MakeIcon: couldn't create the image\n".data(using: .utf8)!)
    exit(1)
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let s = CGFloat(size)
// Apple's icon grid: the tile fills about 80% of the canvas. Grid units 4...96 span the tile.
let unit = s * 0.8 / 92
func X(_ x: CGFloat) -> CGFloat { s * 0.1 + (x - 4) * unit }
func Y(_ y: CGFloat) -> CGFloat { s - (s * 0.1 + (y - 4) * unit) }
func P(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: X(x), y: Y(y)) }
func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat = 0) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: X(x), y: Y(y + h), width: w * unit, height: h * unit),
                 xRadius: radius * unit, yRadius: radius * unit)
}
func polygon(_ points: [(CGFloat, CGFloat)]) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: P(points[0].0, points[0].1))
    points.dropFirst().forEach { path.line(to: P($0.0, $0.1)) }
    path.close()
    return path
}
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

// Tile.
let tile = rect(4, 4, 92, 92, radius: 21)
NSGradient(starting: dark ? color(0x22304a) : color(0xf1f5f9),
           ending: dark ? color(0x0b1120) : color(0xcbd5e1))?.draw(in: tile, angle: -90)
(dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)).setStroke()
tile.lineWidth = s * 0.004
tile.stroke()

// Screen: bezel, then the display with a teal-to-indigo wallpaper.
let bezel = rect(19, 13, 62, 43, radius: 3.5)
color(0x1a1e27).setFill()
bezel.fill()
color(0xcfd6e1).setStroke()
bezel.lineWidth = 1.6 * unit
bezel.stroke()
NSGradient(starting: color(0x2dd4bf), ending: color(0x6366f1))?
    .draw(in: rect(22, 16, 56, 37, radius: 1.5), angle: -35)
color(0x4b5563).setFill()
NSBezierPath(ovalIn: NSRect(x: X(49.4), y: Y(15.2), width: 1.2 * unit, height: 1.2 * unit)).fill()

// Hinge, keyboard deck (in perspective), keys, trackpad, front edge.
color(0x9aa3af).setFill()
rect(17, 55.5, 66, 2.5, radius: 1).fill()
color(0xdfe3e9).setFill()
polygon([(17, 57.5), (83, 57.5), (92, 76), (8, 76)]).fill()
color(0x2b3038).setFill()
for (y, h, left, right) in [(59.6, 3.0, 22.5, 77.5), (63.5, 3.2, 21.0, 79.0), (67.5, 3.4, 19.6, 80.4)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
    let count = 12, gap: CGFloat = 0.9
    let width = (right - left - gap * CGFloat(count - 1)) / CGFloat(count)
    for index in 0..<count {
        rect(left + CGFloat(index) * (width + gap), y, width, h, radius: 0.7).fill()
    }
}
let trackpad = polygon([(41.5, 71.4), (58.5, 71.4), (59.4, 75.2), (40.6, 75.2)])
color(0xc6ccd5).setFill()
trackpad.fill()
color(0xaeb5bf).setStroke()
trackpad.lineWidth = 0.7 * unit
trackpad.stroke()
color(0xb8c0cb).setFill()
rect(8, 76, 84, 4.6, radius: 2).fill()
color(0x9aa3af).setFill()
rect(44, 76, 12, 1.1, radius: 0.5).fill()

// The gold lock on the screen.
let shackle = NSBezierPath()
shackle.move(to: P(44.5, 31.5))
shackle.line(to: P(44.5, 27))
shackle.appendArc(withCenter: P(50, 27), radius: 5.5 * unit, startAngle: 180, endAngle: 0, clockwise: true)
shackle.line(to: P(55.5, 31.5))
shackle.lineWidth = 3.4 * unit
shackle.lineCapStyle = .round
color(0xf5c542).setStroke()
shackle.stroke()
color(0xf5c542).setFill()
rect(40, 30, 20, 14, radius: 3.4).fill()
color(0x1a1e27).setFill()
NSBezierPath(ovalIn: NSRect(x: X(48), y: Y(38.1), width: 4 * unit, height: 4 * unit)).fill()
rect(49.1, 36.1, 1.8, 4.2, radius: 0.9).fill()

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("MakeIcon: couldn't encode the PNG\n".data(using: .utf8)!)
    exit(1)
}
do {
    try png.write(to: URL(fileURLWithPath: output))
} catch {
    FileHandle.standardError.write("MakeIcon: couldn't write \(output): \(error.localizedDescription)\n".data(using: .utf8)!)
    exit(1)
}

import AppKit

// Renders FleetBar's app icon: dark rounded square, three fleet-state dots
// (green working / orange waiting / gray idle). Writes /tmp/fleetbar-icon-1024.png.

let size = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { fatalError("bitmap alloc failed") }
rep.size = NSSize(width: size, height: size)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let s = CGFloat(size)
let margin: CGFloat = 90
let bodyRect = NSRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 200, yRadius: 200)

NSGradient(colors: [
    NSColor(calibratedRed: 0.09, green: 0.09, blue: 0.15, alpha: 1),
    NSColor(calibratedRed: 0.16, green: 0.12, blue: 0.24, alpha: 1),
])!.draw(in: bodyPath, angle: -90)

NSColor.white.withAlphaComponent(0.10).setStroke()
bodyPath.lineWidth = 6
bodyPath.stroke()

// Three dots: working (green), waiting (orange), idle (gray)
let dotColors = [
    NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.45, alpha: 1),
    NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.20, alpha: 1),
    NSColor(calibratedRed: 0.55, green: 0.57, blue: 0.62, alpha: 1),
]
let dotDiameter: CGFloat = 170
let spacing: CGFloat = 230
let centerY = s / 2 - dotDiameter / 2
for (i, color) in dotColors.enumerated() {
    let x = s / 2 - spacing + CGFloat(i) * spacing - dotDiameter / 2
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: x, y: centerY, width: dotDiameter, height: dotDiameter)).fill()
}

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("png encode failed")
}
try png.write(to: URL(fileURLWithPath: "/tmp/fleetbar-icon-1024.png"))
print("wrote /tmp/fleetbar-icon-1024.png")

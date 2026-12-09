// Renders the MouseKit app icon at 1024×1024. Usage: swift scripts/make-icon.swift out.png
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}
func shadowed(_ color: NSColor, blur: CGFloat, dy: CGFloat = 0, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowColor = color; s.shadowOffset = NSSize(width: 0, height: dy); s.shadowBlurRadius = blur
    s.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}
func star(_ c: NSPoint, _ r: CGFloat, _ color: NSColor) {
    let p = NSBezierPath()
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4, rad = i % 2 == 0 ? r : r * 0.22
        let pt = NSPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
        i == 0 ? p.move(to: pt) : p.line(to: pt)
    }
    p.close()
    shadowed(color.withAlphaComponent(0.9), blur: r * 0.6) { color.setFill(); p.fill() }
}

// Apple's macOS icon grid: 824pt body centred in 1024, corner radius ~185.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

shadowed(.black.withAlphaComponent(0.35), blur: 28, dy: -12) { NSColor.black.setFill(); shape.fill() }

// Background: deep violet → hot magenta → sunset orange, then everything else is clipped to the tile.
NSGraphicsContext.saveGraphicsState()
shape.addClip()
NSGradient(colors: [rgb(40, 10, 120), rgb(214, 36, 159), rgb(255, 150, 60)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: body, angle: -60)

// Radial glow behind the mouse.
NSGradient(colors: [.white.withAlphaComponent(0.35), .white.withAlphaComponent(0)])!
    .draw(fromCenter: NSPoint(x: 540, y: 520), radius: 0, toCenter: NSPoint(x: 540, y: 520), radius: 380, options: [])

// Speed arcs: the "zoom" of a fast mouse.
for (i, w) in [14, 10, 6].enumerated() {
    let arc = NSBezierPath()
    arc.appendArc(withCenter: NSPoint(x: 560, y: 470), radius: CGFloat(360 + i * 55), startAngle: 150, endAngle: 215)
    arc.lineWidth = CGFloat(w); arc.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.55 - CGFloat(i) * 0.15).setStroke(); arc.stroke()
}

// The mouse, tilted like it's mid-flick.
NSGraphicsContext.saveGraphicsState()
let tilt = NSAffineTransform()
tilt.translateX(by: 560, yBy: 500); tilt.rotate(byDegrees: -14); tilt.translateX(by: -560, yBy: -500)
tilt.concat()

let mouse = NSRect(x: 395, y: 215, width: 330, height: 570)
let mousePath = NSBezierPath(roundedRect: mouse, xRadius: 165, yRadius: 165)
shadowed(.black.withAlphaComponent(0.4), blur: 40, dy: -24) { NSColor.white.setFill(); mousePath.fill() }
NSGradient(colors: [rgb(255, 255, 255), rgb(222, 224, 245)])!.draw(in: mousePath, angle: -90)

// Left/right button split and gloss.
NSGraphicsContext.saveGraphicsState()
mousePath.addClip()
rgb(120, 110, 190, 0.45).setFill()
NSBezierPath(rect: NSRect(x: mouse.midX - 3, y: mouse.midY + 60, width: 6, height: mouse.height / 2)).fill()
NSBezierPath(rect: NSRect(x: mouse.minX, y: mouse.midY + 57, width: mouse.width, height: 6)).fill()
NSGradient(colors: [.white.withAlphaComponent(0.9), .white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: mouse.minX, y: mouse.midY + 120, width: mouse.width, height: mouse.height / 2 - 120), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Scroll wheel.
let wheel = NSBezierPath(roundedRect: NSRect(x: mouse.midX - 22, y: mouse.midY + 110, width: 44, height: 105), xRadius: 22, yRadius: 22)
shadowed(rgb(0, 220, 255, 0.9), blur: 24) {
    NSGradient(colors: [rgb(0, 235, 255), rgb(60, 110, 255)])!.draw(in: wheel, angle: -90)
}

// The stars of the show: two glowing side buttons.
for (y, c1, c2) in [(mouse.midY - 15, rgb(255, 236, 70), rgb(255, 170, 0)),
                    (mouse.midY - 125, rgb(120, 255, 140), rgb(0, 200, 120))] {
    let pill = NSBezierPath(roundedRect: NSRect(x: mouse.minX - 34, y: y, width: 66, height: 90), xRadius: 30, yRadius: 30)
    shadowed(c1.withAlphaComponent(0.95), blur: 36) { NSGradient(colors: [c1, c2])!.draw(in: pill, angle: -90) }
    rgb(255, 255, 255, 0.55).setFill()
    NSBezierPath(roundedRect: NSRect(x: mouse.minX - 22, y: y + 52, width: 30, height: 12), xRadius: 6, yRadius: 6).fill()
}
NSGraphicsContext.restoreGraphicsState()

// Sparkles.
star(NSPoint(x: 250, y: 740), 62, .white)
star(NSPoint(x: 800, y: 760), 44, rgb(255, 236, 120))
star(NSPoint(x: 785, y: 300), 36, .white)
star(NSPoint(x: 265, y: 275), 28, rgb(160, 255, 220))

// Top sheen.
NSGradient(colors: [.white.withAlphaComponent(0.2), .white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2), angle: -90)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))

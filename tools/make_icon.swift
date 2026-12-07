import AppKit

// Draws the 1024 px app icon: a white microphone on a warm gradient tile with macOS-style continuous corners.
let side: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func squircle(in rect: NSRect, exponent: CGFloat = 5) -> NSBezierPath {
    let path = NSBezierPath()
    let steps = 720
    for step in 0...steps {
        let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
        let cosine = cos(angle), sine = sin(angle)
        let x = pow(abs(cosine), 2 / exponent) * (cosine < 0 ? -1 : 1)
        let y = pow(abs(sine), 2 / exponent) * (sine < 0 ? -1 : 1)
        let point = NSPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
        step == 0 ? path.move(to: point) : path.line(to: point)
    }
    path.close()
    return path
}

let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tileShape = squircle(in: tile)

let tileShadow = NSShadow()
tileShadow.shadowColor = color(0x000000, 0.3)
tileShadow.shadowBlurRadius = 22
tileShadow.shadowOffset = NSSize(width: 0, height: -8)
NSGraphicsContext.saveGraphicsState()
tileShadow.set()
color(0xF0435A).setFill()
tileShape.fill()
NSGraphicsContext.restoreGraphicsState()

NSGradient(colors: [color(0xFF9466), color(0xFA5A5F), color(0xE42A5A)])!.draw(in: tileShape, angle: -90)

NSGraphicsContext.saveGraphicsState()
tileShape.addClip()
NSGradient(starting: color(0xFFFFFF, 0.22), ending: color(0xFFFFFF, 0))!
    .draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
NSGraphicsContext.restoreGraphicsState()

let rim = squircle(in: tile.insetBy(dx: 1.5, dy: 1.5))
rim.lineWidth = 3
color(0xFFFFFF, 0.25).setStroke()
rim.stroke()

let config = NSImage.SymbolConfiguration(pointSize: 470, weight: .medium)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let size = symbol.size
    let symbolShadow = NSShadow()
    symbolShadow.shadowColor = color(0x8A1030, 0.35)
    symbolShadow.shadowBlurRadius = 30
    symbolShadow.shadowOffset = NSSize(width: 0, height: -14)
    NSGraphicsContext.saveGraphicsState()
    symbolShadow.set()
    symbol.draw(in: NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
    NSGraphicsContext.restoreGraphicsState()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))

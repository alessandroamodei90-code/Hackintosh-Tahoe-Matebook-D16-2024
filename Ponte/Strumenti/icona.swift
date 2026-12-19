// Disegna l'icona dell'app: un telefono e una cartella del Mac, uniti dalle frecce di scambio.
import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = CGFloat(px) / 1024
    let t = NSAffineTransform(); t.scale(by: k); t.concat()

    // Riempie con sfumatura; l'ombra segue la forma (le ombre non scalano da sole).
    func fill(_ p: NSBezierPath, _ top: NSColor, _ bottom: NSColor, shadow: CGFloat = 0) {
        if shadow > 0 {
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.28)
            s.shadowBlurRadius = shadow * k; s.shadowOffset = NSSize(width: 0, height: -shadow * 0.45 * k)
            s.set(); bottom.setFill(); p.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGradient(starting: top, ending: bottom)!.draw(in: p, angle: -90)
    }

    let plate = box(100, 100, 824, 824, 186)
    fill(plate, rgb(0x6FE3A0), rgb(0x14A36B), shadow: 24)

    // Telefono
    fill(box(236, 236, 316, 572, 62), rgb(0x3A4450), rgb(0x1B222B), shadow: 34)
    fill(box(256, 256, 276, 532, 44), rgb(0xFFFFFF), rgb(0xDDF3F0))
    rgb(0x1B222B).setFill()
    NSBezierPath(ovalIn: NSRect(x: 381, y: 742, width: 26, height: 26)).fill()

    // Cartella del Mac, davanti al telefono
    let back = box(430, 250, 372, 300, 38)
    back.append(box(430, 470, 170, 122, 34))
    back.windingRule = .nonZero
    fill(back, rgb(0x3AA7F0), rgb(0x1E86DC), shadow: 34)
    fill(box(430, 250, 372, 256, 38), rgb(0x8AD6FF), rgb(0x3FA9F5))

    // Frecce di scambio sulla cartella
    NSColor.white.setStroke()
    func arrow(_ x: CGFloat, up: Bool) {
        let p = NSBezierPath(); p.lineWidth = 30; p.lineCapStyle = .round; p.lineJoinStyle = .round
        let tip: CGFloat = up ? 448 : 308, tail: CGFloat = up ? 308 : 448, wing: CGFloat = up ? -46 : 46
        p.move(to: NSPoint(x: x, y: tail)); p.line(to: NSPoint(x: x, y: tip))
        p.move(to: NSPoint(x: x - 46, y: tip + wing)); p.line(to: NSPoint(x: x, y: tip)); p.line(to: NSPoint(x: x + 46, y: tip + wing))
        p.stroke()
    }
    arrow(554, up: true)
    arrow(678, up: false)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: dir.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: dir.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}

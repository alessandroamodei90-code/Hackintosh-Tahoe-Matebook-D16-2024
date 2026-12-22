// Disegna l'icona di Sensori in stile macOS (squircle con gradiente e simbolo SF bianco)
// e crea Sensori.icns. Uso: swift crea-icona.swift <cartella di uscita>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = out.appendingPathComponent("Sensori.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let s = CGFloat(px) / 1024
    ctx.cgContext.scaleBy(x: s, y: s)

    // Griglia icone macOS: forma 824x824 centrata, raggio ~185, ombra morbida sotto
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.30)
    sh.shadowBlurRadius = 28
    sh.shadowOffset = NSSize(width: 0, height: -12)
    sh.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Sfondo: gradiente verticale blu-viola scuro, come le utility di sistema
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.12, blue: 0.24, alpha: 1),
                        NSColor(srgbRed: 0.20, green: 0.26, blue: 0.52, alpha: 1)])!
        .draw(in: body, angle: 90)
    // riflesso leggero nella metà alta
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Quadrante: arco colorato verde -> giallo -> rosso
    let c = NSPoint(x: 512, y: 470), r: CGFloat = 270
    let steps = 60
    for i in 0..<steps {
        let t0 = CGFloat(i) / CGFloat(steps), t1 = CGFloat(i + 1) / CGFloat(steps)
        let a0 = 210 - 240 * t0 + 0.5, a1 = 210 - 240 * t1 - 0.5
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: r, startAngle: a0, endAngle: a1, clockwise: true)
        p.lineWidth = 58
        p.lineCapStyle = (i == 0 || i == steps - 1) ? .round : .butt
        let hue = 0.33 * (1 - t0)  // verde -> rosso
        NSColor(hue: hue, saturation: 0.80, brightness: 0.98, alpha: 1).setStroke()
        p.stroke()
    }
    // Lancetta bianca verso ~70%
    let ang = (210 - 240 * 0.70) * .pi / 180
    let tip = NSPoint(x: c.x + cos(ang) * (r - 60), y: c.y + sin(ang) * (r - 60))
    NSGraphicsContext.saveGraphicsState()
    let ns = NSShadow(); ns.shadowColor = NSColor.black.withAlphaComponent(0.35)
    ns.shadowBlurRadius = 10; ns.shadowOffset = NSSize(width: 0, height: -4); ns.set()
    let needle = NSBezierPath(); needle.move(to: c); needle.line(to: tip)
    needle.lineWidth = 30; needle.lineCapStyle = .round
    NSColor.white.setStroke(); needle.stroke()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: c.x - 42, y: c.y - 42, width: 84, height: 84)).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Termometro sotto il centro, disegnato in vettoriale: il simbolo SF usciva sgranato alle misure grandi
    let tube = NSBezierPath(roundedRect: NSRect(x: 484, y: 215, width: 56, height: 172), xRadius: 28, yRadius: 28)
    let bulb = NSBezierPath(ovalIn: NSRect(x: 464, y: 168, width: 96, height: 96))
    NSColor.white.setFill(); tube.fill(); bulb.fill()
    NSColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 482, y: 186, width: 60, height: 60)).fill()
    NSBezierPath(roundedRect: NSRect(x: 500, y: 216, width: 24, height: 118), xRadius: 12, yRadius: 12).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (base, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for k in scales {
        let name = k == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(base * k).write(to: iconset.appendingPathComponent(name))
    }
}
try! draw(1024).write(to: out.appendingPathComponent("anteprima.png"))
print("Iconset creato in \(iconset.path)")

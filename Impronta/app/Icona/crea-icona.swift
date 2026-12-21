// Icona di Impronta in stile macOS (Tahoe): fondo verde acqua a tutto quadrato (la forma la mette il
// sistema) e impronta bianca con ombra e riflesso. Disegnata in vettoriale: va bene a qualsiasi risoluzione.
// Uso: swift crea-icona.swift <cartella>  ->  Impronta.iconset (16…1024), icona-1024.png, icona-2048.png
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = out.appendingPathComponent("Impronta.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    ctx.shouldAntialias = true
    let s = CGFloat(px) / 1024
    ctx.cgContext.scaleBy(x: s, y: s)
    // macOS 26 (Tahoe) ritaglia da solo l'icona nella sua forma: se l'immagine ha già angoli arrotondati e
    // bordi trasparenti la rimpicciolisce dentro un riquadro grigio. Quindi disegno a tutto quadrato
    // (pieno, opaco): ingrandisco il corpo 824x824 fino a coprire tutta la tela.
    ctx.cgContext.translateBy(x: 512, y: 512)
    ctx.cgContext.scaleBy(x: 1024 / 824, y: 1024 / 824)
    ctx.cgContext.translateBy(x: -512, y: -512)

    // Griglia icone macOS: corpo 824x824 centrato, angoli continui (raggio ~185)
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(rect: body)

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    // fondo: gradiente diagonale verde acqua (chiaro in alto a sinistra, profondo in basso a destra)
    NSGradient(colorsAndLocations: (rgb(54, 200, 178), 0), (rgb(18, 140, 136), 0.5),
               (rgb(6, 74, 84), 1))!.draw(in: body, angle: -70)
    // luce radiale dall'alto
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 400, y: 900), radius: 0, toCenter: NSPoint(x: 400, y: 900),
              radius: 520, options: [])
    // ombra interna in basso, per dare spessore
    NSGradient(colors: [NSColor.black.withAlphaComponent(0), NSColor.black.withAlphaComponent(0.22)])!
        .draw(in: NSRect(x: 100, y: 100, width: 824, height: 300), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // bordo di vetro: sottile linea chiara in alto che sfuma in basso
    let c = NSPoint(x: 512, y: 512)
    let piccola = px <= 64    // misure minime: tratto più spesso
    // tasto di accensione: disco in rilievo con anello luminoso (spesso, per leggersi nel Dock)
    let disc = NSBezierPath(ovalIn: NSRect(x: c.x - 290, y: c.y - 290, width: 580, height: 580))
    NSGraphicsContext.saveGraphicsState()
    let dsh = NSShadow(); dsh.shadowColor = NSColor.black.withAlphaComponent(0.30)
    dsh.shadowBlurRadius = 30; dsh.shadowOffset = NSSize(width: 0, height: -14); dsh.set()
    rgb(16, 112, 114).setFill(); disc.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    disc.addClip()
    NSGradient(colors: [rgb(32, 150, 146), rgb(12, 88, 96)])!.draw(in: disc.bounds, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    disc.lineWidth = piccola ? 34 : 18
    let glow = NSShadow(); glow.shadowColor = rgb(150, 255, 230, 0.9)
    glow.shadowBlurRadius = piccola ? 0 : 30; glow.shadowOffset = .zero
    if !piccola { glow.set() }
    rgb(175, 255, 238, 0.95).setStroke(); disc.stroke()
    NSGraphicsContext.restoreGraphicsState()
    // impronta: simbolo SF "touchid" bianco con gradiente perla e ombra
    let cfg = NSImage.SymbolConfiguration(pointSize: 340, weight: piccola ? .bold : .medium)
    if let sym = NSImage(systemSymbolName: "touchid", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let sz = sym.size
        let r = NSRect(x: c.x - sz.width / 2, y: c.y - sz.height / 2, width: sz.width, height: sz.height)
        // maschera del simbolo riempita con un gradiente (bianco -> menta chiaro)
        let mask = NSImage(size: sz, flipped: false) { rr in
            sym.draw(in: rr)
            NSGraphicsContext.current?.compositingOperation = .sourceIn
            (piccola ? NSGradient(colors: [NSColor.white, NSColor.white])!
                 : NSGradient(colors: [NSColor.white, rgb(205, 255, 240)])!).draw(in: rr, angle: -90)
            return true
        }
        NSGraphicsContext.saveGraphicsState()
        let ish = NSShadow(); ish.shadowColor = NSColor.black.withAlphaComponent(0.35)
        ish.shadowBlurRadius = piccola ? 0 : 18; ish.shadowOffset = NSSize(width: 0, height: piccola ? 0 : -10)
        if !piccola { ish.set() }
        mask.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }


    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (base, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for k in scales {
        let name = k == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(base * k).write(to: iconset.appendingPathComponent(name))
    }
}
try! draw(1024).write(to: out.appendingPathComponent("icona-1024.png"))
for px in [16, 32, 64, 128] { try! draw(px).write(to: out.appendingPathComponent("prova-\(px).png")) }
try! draw(2048).write(to: out.appendingPathComponent("icona-2048.png"))
print("Iconset creato in \(iconset.path)")

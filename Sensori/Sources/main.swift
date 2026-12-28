import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let mon = Monitor()
    var item: NSStatusItem!
    let pop = NSPopover()
    let bar = BarConfig()
    lazy var desktop = DesktopTemp(mon)
    var window: NSWindow?, settings: NSWindow?
    var interval = 0.0
    let d = UserDefaults.standard

    func applicationDidFinishLaunching(_ n: Notification) {
        d.register(defaults: ["interval": 2.0])
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        pop.behavior = .transient
        pop.delegate = self
        if !CommandLine.arguments.contains("--snapshot") { bar.splitFrequencyOnce() }
        bar.onChange = { [weak self] in self?.drawBar() }
        mon.onUpdate = { [weak self] in self?.drawBar(); self?.desktop.update() }
        desktop.openSensori = { [weak self] in self?.showWindow() }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyInterval(); self?.desktop.apply()
        }
        applyInterval()
        drawBar()
        desktop.apply()
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1])
        }
    }

    func applyInterval() {
        let v = min(max(d.double(forKey: "interval"), 1), 10)
        guard v != interval else { return }
        interval = v
        mon.start(every: v)
    }

    func drawBar() {
        let s = mon.now, items = bar.items
        let hang = GPUHang.visible(s, hidden: d.double(forKey: GPUHang.hiddenKey)) != nil
        item.button?.toolTip = hang ? "La grafica si è bloccata: apri per i dettagli" : nil
        guard !items.isEmpty else {
            item.button?.image = NSImage(systemSymbolName: hang ? "exclamationmark.triangle.fill" : "gauge.medium", accessibilityDescription: hang ? "Sensori: blocco della grafica" : "Sensori")
            return
        }
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 7.5, weight: .semibold)]
        let big: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)]
        let mid: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)]
        func width(_ t: String, _ a: [NSAttributedString.Key: Any]) -> CGFloat { (t as NSString).size(withAttributes: a).width }
        // larghezza minima fissa per colonna, così la barra non balla
        let gap: CGFloat = 6
        let widths = items.map { i in
            i.label.map { ceil(max(width($0, small), width(i == .gpuFreq ? "1200 MHz" : "100%", big), width(i.short(s), big))) } ?? 58
        }
        let sign = hang ? NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium).applying(.init(paletteColors: [.black, NSColor(Color.warn)]))) : nil
        let lead = sign.map { ceil($0.size.width) + gap } ?? 0
        let total = lead + widths.reduce(0, +) + CGFloat(items.count - 1) * gap
        let heats = items.map { i in s.heat(i.metrics[0]) }
        let colored = hang || heats.contains { $0 != .normal }
        let img = NSImage(size: NSSize(width: total, height: 22), flipped: true) { _ in
            sign?.draw(in: NSRect(x: 0, y: (22 - sign!.size.height) / 2, width: sign!.size.width, height: sign!.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            var x = lead
            // con una pastiglia colorata l'immagine non è più "template":
            // il testo prende da sé il colore adatto alla barra chiara o scura
            let ink = colored ? NSColor.labelColor : NSColor.black
            let small = small.merging([.foregroundColor: ink]) { $1 }, mid = mid.merging([.foregroundColor: ink]) { $1 }
            for ((i, w), heat) in zip(zip(items, widths), heats) {
                if let l = i.label {
                    let v = i.short(s)
                    (l as NSString).draw(at: NSPoint(x: x + (w - width(l, small)) / 2, y: 1), withAttributes: small)
                    var vInk = ink
                    if heat != .normal {
                        NSColor(heat.color).setFill()
                        NSBezierPath(roundedRect: NSRect(x: x - 1, y: 9.5, width: w + 2, height: 12.5), xRadius: 3, yRadius: 3).fill()
                        vInk = heat == .high ? .black : .white
                    }
                    (v as NSString).draw(at: NSPoint(x: x + (w - width(v, big)) / 2, y: 8.5), withAttributes: big.merging([.foregroundColor: vInk]) { $1 })
                } else {
                    for (k, m) in i.metrics.enumerated() {
                        let y = CGFloat(k) * 10.5, t = Fmt.rate(m.value(s) ?? 0)
                        (i.arrows[k] as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: mid)
                        (t as NSString).draw(at: NSPoint(x: x + w - width(t, mid), y: y), withAttributes: mid)
                    }
                }
                x += w + gap
            }
            return true
        }
        img.isTemplate = !colored
        item.button?.image = img
        item.button?.setAccessibilityLabel("Sensori: " + (hang ? "blocco della grafica, " : "") + items.map { "\($0.name) \($0.long(s))" }.joined(separator: ", "))
    }

    @objc func toggle() {
        if pop.isShown { pop.performClose(nil); return }
        guard let b = item.button else { return }
        let h = min(760, (b.window?.screen?.visibleFrame.height ?? 800) - 40)
        let vc = NSHostingController(rootView: Panel(
            mon: mon,
            openWindow: { [weak self] in self?.pop.performClose(nil); self?.showWindow() },
            openSettings: { [weak self] in self?.pop.performClose(nil); self?.showSettings() }
        ).frame(height: h))
        pop.contentViewController = vc
        mon.showProcesses(true)
        pop.contentSize = NSSize(width: 320, height: h)
        // il fondo segue il tema del sistema, non il colore della barra dei menu: altrimenti testo e fondo possono non andare d'accordo
        pop.appearance = NSAppearance(named: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua)
        pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        pop.contentViewController?.view.window?.makeKey()
    }
    // niente viste vive quando è chiuso: si risparmia CPU
    func popoverDidClose(_ n: Notification) { pop.contentViewController = nil; mon.showProcesses(false) }
    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        w.contentViewController = nil
        if w === window { window = nil } else if w === settings { settings = nil }
        if window == nil && settings == nil { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return false }

    func makeWindow(_ title: String, _ v: some View, _ size: NSSize) -> NSWindow {
        let w = NSWindow(contentViewController: NSHostingController(rootView: v))
        w.title = title
        w.setContentSize(size)
        w.isReleasedWhenClosed = false
        w.styleMask.insert(.fullSizeContentView)
        w.titlebarAppearsTransparent = true
        w.delegate = self
        w.center()
        return w
    }
    func front(_ w: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        w?.makeKeyAndOrderFront(nil)
    }
    func showWindow() {
        if window == nil {
            window = makeWindow("Sensori", Dashboard(mon: mon, openSettings: { [weak self] in self?.showSettings() }), NSSize(width: 940, height: 760))
        }
        front(window)
    }
    func showSettings() {
        if settings == nil { settings = makeWindow("Impostazioni", SettingsView(mon: mon, bar: bar), NSSize(width: 460, height: 620)) }
        front(settings)
    }

    /// Verifica visiva: disegna le viste su file senza catturare lo schermo.
    func snapshot(to dir: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (d.object(forKey: "wait") == nil ? 25 : d.double(forKey: "wait"))) { [self] in
            func shot(_ v: some View, _ size: NSSize, _ name: String, dark: Bool) {
                let host = NSHostingView(rootView: v)
                let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                w.contentView = host
                w.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1))
                if let r = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: r)
                    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name + ".png"))
                }
                w.close()
            }
            let panel = Panel(mon: mon)
            shot(panel.sections(mon.now).padding(8).frame(width: 320).background(Color.page), NSSize(width: 320, height: 1500), "panel", dark: true)
            shot(Dashboard(mon: mon).content.padding(12).frame(width: 940).background(Color.page), NSSize(width: 940, height: 1150), "dashboard", dark: false)
            shot(SettingsView(mon: mon, bar: bar).frame(width: 460, height: 620), NSSize(width: 460, height: 620), "settings", dark: false)
            if let i = item.button?.image, let t = i.tiffRepresentation, let r = NSBitmapImageRep(data: t) {
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/bar.png"))
            }
            try? mon.csv().write(toFile: dir + "/data.csv", atomically: true, encoding: .utf8)
            // finestre vere, con il vetro disegnato dal sistema
            for dark in [false, true] {
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let tag = dark ? "-scuro" : "-chiaro"
                desktop.apply(); showWindow(); showSettings(); toggle()
                RunLoop.main.run(until: Date().addingTimeInterval(2))
                for (w, n) in [(window, "finestra"), (settings, "impostazioni"), (pop.contentViewController?.view.window, "pannello"), (desktop.panel, "scrivania")] {
                    if let w { windowPhoto(w, to: URL(fileURLWithPath: dir + "/vero-" + n + tag + ".png")) }
                }
                pop.close(); window?.close(); settings?.close()
                RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            }
            print(mon.now)
            NSApp.terminate(nil)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

import AppKit
import SwiftUI

// Riquadro con le temperature sulla scrivania, sotto tutte le finestre. Non è un widget di sistema:
// quelli vengono aggiornati da macOS solo ogni tanto, questo segue ogni lettura.

/// Ciò che il riquadro mostra. Cambia solo mentre il riquadro è visibile, così coperto non costa nulla.
final class TempModel: ObservableObject {
    @Published var cpu: Double?
    @Published var ssd: Double?
    @Published var points: [Point] = []
    @Published var end = Date()
}

struct TempView: View {
    static let side: CGFloat = 164      // come un widget piccolo di macOS
    static let seconds = 600.0
    @ObservedObject var m: TempModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("CPU").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "thermometer.medium").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            }
            value(m.cpu, Heat.cpu).font(.system(size: 36, weight: .medium, design: .rounded)).padding(.top, 2)
            Canvas { ctx, s in
                let r = 30.0...100.0
                func at(_ p: Point) -> CGPoint {
                    CGPoint(x: s.width * (1 - m.end.timeIntervalSince(p.t) / Self.seconds),
                            y: 1 + (s.height - 2) * (1 - (min(max(p.v, r.lowerBound), r.upperBound) - r.lowerBound) / (r.upperBound - r.lowerBound)))
                }
                for run in Chart.runs(m.points, step: Self.seconds / Double(max(s.width, 1))) {
                    let line = Path { $0.addLines(run.map(at)) }
                    var area = line
                    area.addLine(to: .init(x: at(run.last!).x, y: s.height)); area.addLine(to: .init(x: at(run[0]).x, y: s.height)); area.closeSubpath()
                    ctx.fill(area, with: .color(.s1.opacity(0.15)))
                    ctx.stroke(line, with: .color(.s1), style: .init(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
            .accessibilityHidden(true).padding(.vertical, 6)
            HStack(spacing: 5) {
                Image(systemName: "internaldrive").foregroundStyle(.secondary)
                Text("SSD").foregroundStyle(.secondary)
                Spacer()
                value(m.ssd, Heat.ssd)
            }.font(.system(size: 13, weight: .medium))
        }
        .padding(14)
        .frame(width: Self.side, height: Self.side)
        .glass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func value(_ v: Double?, _ heat: (Double) -> Heat) -> some View {
        if let v { HeatText("\(Int(v.rounded()))°", heat(v)) } else { Text("–") }
    }
}

final class DesktopTemp: NSObject, NSWindowDelegate {
    static let key = "desktop.temp"
    private let mon: Monitor
    private let model = TempModel()
    private(set) var panel: NSPanel?
    var openSensori: (() -> Void)?

    init(_ mon: Monitor) { self.mon = mon }

    /// Mostra o nasconde secondo l'impostazione.
    func apply() {
        let on = UserDefaults.standard.bool(forKey: Self.key)
        if on, panel == nil { show() } else if !on, let p = panel { panel = nil; p.close() }
    }

    func update() {
        guard let p = panel, p.occlusionState.contains(.visible) else { return }
        model.end = mon.now.date
        model.points = mon.points(.cpuTemp, last: TempView.seconds)
        let c = mon.now.cpuTemp, s = mon.now.nvme?.tempC
        if model.cpu != c { model.cpu = c }
        if model.ssd != s { model.ssd = s }
    }

    private func show() {
        let side = TempView.side
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: side, height: side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(Self.widgetLevel + 1)     // sopra le icone e i widget di macOS, sotto le finestre
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.isMovableByWindowBackground = true
        p.title = "Temperature"
        let v = NSHostingView(rootView: TempView(m: model))
        let menu = NSMenu()
        menu.addItem(withTitle: "Apri Sensori", action: #selector(open), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Togli dalla scrivania", action: #selector(hide), keyEquivalent: "").target = self
        v.menu = menu
        p.contentView = v
        p.delegate = self
        // posizione scelta dall'utente; la prima volta, o se lo schermo non c'è più, il primo posto libero
        let saved = p.setFrameUsingName("Temperature")
        if !saved || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(p.frame) }), let s = NSScreen.screens.first {
            p.setFrameOrigin(Self.freeSpot(on: s))
        }
        p.setFrameAutosaveName("Temperature")
        panel = p
        p.orderFrontRegardless()
        update()
    }

    private static let widgetLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 2

    /// Il primo posto libero nella griglia dei widget di macOS (celle da 180 punti), dall'alto e da sinistra.
    private static func freeSpot(on s: NSScreen) -> NSPoint {
        let cell: CGFloat = 180, inset = (cell - TempView.side) / 2, v = s.visibleFrame
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let widgets = all.compactMap { w -> NSRect? in
            guard w[kCGWindowLayer as String] as? Int == widgetLevel, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return NSRect(x: r.minX, y: s.frame.maxY - r.maxY, width: r.width, height: r.height)     // da y in giù a y in su
        }
        for x in stride(from: v.minX + 8, through: v.maxX - cell, by: cell) {
            for y in stride(from: v.maxY - 8 - cell, through: v.minY, by: -cell) {
                let c = NSRect(x: x + inset, y: y + inset, width: TempView.side, height: TempView.side)
                if !widgets.contains(where: { $0.intersects(c) }) { return c.origin }
            }
        }
        return NSPoint(x: v.minX + 16, y: v.minY + 16)
    }

    func windowDidChangeOcclusionState(_ n: Notification) { update() }
    @objc private func open() { openSensori?() }
    @objc private func hide() { UserDefaults.standard.set(false, forKey: Self.key) }
}

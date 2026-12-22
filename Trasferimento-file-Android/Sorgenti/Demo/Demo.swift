import AppKit
import SwiftUI

/// Avvio con il telefono simulato. Con TRASFERIMENTO_IMMAGINI=cartella salva le schermate ed esce.
enum Demo {
    /// TRASFERIMENTO_TEMA=chiaro|scuro tiene lo stesso tema per tutte le schermate.
    private static let theme = ProcessInfo.processInfo.environment["TRASFERIMENTO_TEMA"]
    static func start(_ m: PhoneModel) {
        if let theme { NSApp.appearance = NSAppearance(named: theme == "scuro" ? .darkAqua : .aqua) }
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("trasferimento-demo")
        try? fm.removeItem(at: base)
        func file(_ path: String, _ size: Int, _ daysAgo: Double) {
            let u = base.appendingPathComponent(path)
            try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: u.path, contents: nil)
            truncate(u.path, off_t(size))
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-daysAgo * 86400)], ofItemAtPath: u.path)
        }
        for d in ["Alarms", "Android", "DCIM/Camera", "Documents", "Download", "Movies", "Music", "Pictures", "Ringtones"] {
            try? fm.createDirectory(at: base.appendingPathComponent("int/" + d), withIntermediateDirectories: true)
        }
        for i in 0..<14 { file("int/Download/IMG_202612\(10 + i % 9)_\(101500 + i * 137).jpg", 2_400_000 + i * 213_000, Double(i) * 1.3) }
        file("int/Download/Biglietto treno Roma–Milano.pdf", 184_000, 0.1)
        file("int/Download/Video compleanno.mp4", 380_000_000, 1.1)
        file("int/Download/Registrazione riunione.m4a", 18_300_000, 3)
        file("int/Download/ricette.txt", 4_200, 12)
        file("int/Download/Vacanze/a.jpg", 3_000_000, 40)
        file("sd/Musica/brano.mp3", 8_000_000, 100)
        let fake = FakePhone(internalFolder: base.appendingPathComponent("int").path, sdFolder: base.appendingPathComponent("sd").path)
        fake.bytesPerSecond = 35e6
        m.startDemo(fake, name: "Telefono di prova")
        if let out = ProcessInfo.processInfo.environment["TRASFERIMENTO_IMMAGINI"] { Task { @MainActor in await shoot(m, URL(fileURLWithPath: out), base) } }
    }

    @MainActor private static func shoot(_ m: PhoneModel, _ out: URL, _ base: URL) async {
        func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
        func snap(_ name: String) async {
            await pause(0.8)
            for (i, w) in NSApp.windows.filter({ $0.isVisible && $0.contentView != nil && $0.frame.width > 200 }).enumerated() {
                windowPhoto(w, to: out.appendingPathComponent(name + (i == 0 ? "" : "-\(i)") + ".png"))
            }
        }
        await pause(2)
        if theme == nil { NSApp.appearance = NSAppearance(named: .aqua) }
        m.viewMode = .list
        if let d = m.shortcuts.first(where: { $0.item.name == "Download" })?.item {
            m.open(Location(storage: d.storage, path: [Place(name: d.name, handle: d.handle)]))
        }
        await pause(1)
        m.selection = Set(m.visibleItems.prefix(3).map(\.handle))
        await snap("1-elenco")
        let dest = base.appendingPathComponent("mac"); try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        m.download(m.visibleItems.filter { $0.name.hasPrefix("Video") }, into: dest)
        await pause(2.5)
        if theme == nil { NSApp.appearance = NSAppearance(named: .darkAqua) }
        await snap("2-copia-scuro")
        m.transfers.cancelAll()
        await pause(1)
        m.viewMode = .icons
        await snap("3-icone-scuro")
        if theme == nil { NSApp.appearance = NSAppearance(named: .aqua) }
        m.transfers.jobs.forEach(m.transfers.dismiss)
        m.upload([base.appendingPathComponent("int/Download/ricette.txt")])
        await snap("4-nome-esistente")
        m.transfers.cancelAll()
        await pause(1)
        m.deleting = m.selectedItems
        await snap("5-elimina")
        m.deleting = []
        await pause(0.6)
        for (n, s) in [("6-nessuno", PhoneModel.State.none), ("7-ricarica", .needsMode), ("8-bloccato", .locked),
                       ("9-occupato", .busy(owner: "pid 1, Android File Transfer"))] {
            m.show(s, name: s == .none ? "" : "Pixel 9a")
            await snap(n)
        }
        func dump(_ menu: NSMenu, _ d: Int) -> String {
            menu.items.map { String(repeating: "  ", count: d) + $0.title + "\n" + ($0.submenu.map { dump($0, d + 1) } ?? "") }.joined()
        }
        try? dump(NSApp.mainMenu!, 0).write(to: out.appendingPathComponent("menu.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}

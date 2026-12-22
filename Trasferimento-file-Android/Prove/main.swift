// Prove del motore. Senza argomenti: telefono simulato. Con "telefono": telefono vero collegato via USB.
import Foundation
import CryptoKit

var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   " : "  ERRORE", what); if !ok { bad += 1 } }
func hash(_ u: URL) -> String {
    guard let f = try? FileHandle(forReadingFrom: u) else { return "manca" }
    var h = SHA256()
    while let d = try? f.read(upToCount: 1 << 20), !d.isEmpty { h.update(data: d) }
    return h.finalize().map { String(format: "%02x", $0) }.joined()
}
func random(_ n: Int, _ u: URL) throws {
    FileManager.default.createFile(atPath: u.path, contents: nil)
    let f = try FileHandle(forWritingTo: u)
    var left = n
    while left > 0 {
        var b = [UInt8](repeating: 0, count: min(left, 1 << 20)); arc4random_buf(&b, b.count)
        try f.write(contentsOf: b); left -= b.count
    }
    try f.close()
}
func expect(_ e: PhoneError, _ what: String, _ body: () throws -> Void) {
    do { try body(); check(false, what + " (nessun errore)") } catch { check(error as? PhoneError == e, "\(what) [\(error.localizedDescription)]") }
}
let fm = FileManager.default
let base = fm.temporaryDirectory.appendingPathComponent("trasferimento-prove-\(UUID().uuidString)")
let src = base.appendingPathComponent("Da Mac"), dst = base.appendingPathComponent("Ritorno")
try fm.createDirectory(at: src.appendingPathComponent("Sotto/Vuota"), withIntermediateDirectories: true)
try fm.createDirectory(at: dst, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: base) }

// Dimensioni scelte attorno ai punti delicati: pacchetto pieno, blocco da 1 MB, pezzo da 4 MB.
let mega = 1 << 20
var sizes = [0, 1, 499, 500, 501, 512, 1012, mega - 12, mega, mega + 1, 4 * mega - 12, 4 * mega, 4 * mega + 500]
let real = CommandLine.arguments.contains("telefono")
if real { sizes.append(60 * mega) }
for s in sizes { try random(s, src.appendingPathComponent("file \(s).bin")) }
try random(3000, src.appendingPathComponent("Sotto/Perché così è – 日本 📷.txt"))
let old = Date(timeIntervalSince1970: 1_600_000_000)
try fm.setAttributes([.modificationDate: old], ofItemAtPath: src.appendingPathComponent("file 512.bin").path)

func compareTrees(_ a: URL, _ b: URL) -> Bool {
    let list = (fm.enumerator(atPath: a.path)?.allObjects as? [String] ?? []).filter { !$0.hasSuffix(".DS_Store") }
    let other = (fm.enumerator(atPath: b.path)?.allObjects as? [String] ?? []).filter { !$0.hasSuffix(".DS_Store") }
    let norm: ([String]) -> Set<String> = { Set($0.map(\.precomposedStringWithCanonicalMapping)) }
    guard norm(list) == norm(other), !list.isEmpty else { print(norm(list).symmetricDifference(norm(other))); return false }
    return list.allSatisfy { p in
        var d: ObjCBool = false
        fm.fileExists(atPath: a.appendingPathComponent(p).path, isDirectory: &d)
        return d.boolValue || hash(a.appendingPathComponent(p)) == hash(b.appendingPathComponent(p))
    }
}

func roundTrip(_ s: MTPSession, storage: UInt32, folder: UInt32, _ label: String, fake: FakePhone? = nil) throws {
    let out = dst.appendingPathComponent(label)
    try fm.createDirectory(at: out, withIntermediateDirectories: true)
    let up = Copier(session: s)
    var t = Date()
    try up.copyToPhone([src], storage: storage, folder: folder)
    let mb = Double(up.progress.bytesTotal) / 1e6
    print(String(format: "  Mac → telefono: %.1f MB in %.1f s", mb, Date().timeIntervalSince(t)))
    check(up.failures.isEmpty, "invio senza errori \(up.failures.map { $0.name + ": " + $0.reason })")
    let there = try s.list(storage: storage, folder: folder).first { $0.name == "Da Mac" }
    check(there != nil, "la cartella è sul telefono")
    guard let there else { return }
    let down = Copier(session: s)
    t = Date()
    try down.copyToMac([there], into: out)
    print(String(format: "  telefono → Mac: %.1f MB in %.1f s", mb, Date().timeIntervalSince(t)))
    check(compareTrees(src, out.appendingPathComponent("Da Mac")), "contenuto identico (SHA-256) dopo andata e ritorno")
    let v = try fm.attributesOfItem(atPath: out.appendingPathComponent("Da Mac/file 512.bin").path)[.modificationDate] as! Date
    let sameDate = abs(v.timeIntervalSince(old)) < 2
    if real { print("  data originale mantenuta:", sameDate ? "sì" : "no (il telefono usa la data della copia)") } else { check(sameDate, "data mantenuta") }

    // Nomi già esistenti
    let inside = try s.list(storage: storage, folder: there.handle)
    let one = src.appendingPathComponent("file 501.bin")
    let before = inside.count
    let both = Copier(session: s); both.onConflict = { _ in .keepBoth }
    try both.copyToPhone([one], storage: storage, folder: there.handle)
    var now = try s.list(storage: storage, folder: there.handle)
    check(now.count == before + 1 && now.contains { $0.name == "file 501 2.bin" }, "mantieni entrambi")
    try random(700, one)
    let rep = Copier(session: s); rep.onConflict = { _ in .replace }
    try rep.copyToPhone([one], storage: storage, folder: there.handle)
    now = try s.list(storage: storage, folder: there.handle)
    check(now.count == before + 1 && now.first { $0.name == "file 501.bin" }?.size == 700, "sostituisci (nessun avanzo)")
    let skip = Copier(session: s)
    try skip.copyToPhone([one], storage: storage, folder: there.handle)
    check(skip.skipped == 1, "salta")

    // Annullamento a metà, nelle due direzioni
    let big = base.appendingPathComponent("grande \(label).bin")
    try random(30 * mega, big)
    fake?.bytesPerSecond = 60e6     // abbastanza lento da poter annullare a metà
    let c = Copier(session: s)
    c.onProgress = { if $0.bytesDone > UInt64(8 * mega) { c.cancel() } }
    expect(.cancelled, "annulla l'invio") { try c.copyToPhone([big], storage: storage, folder: there.handle) }
    check(!s.isBroken, "dopo l'annullamento il telefono risponde ancora")
    if s.isBroken { throw PhoneError.message("dialogo interrotto dopo l'annullamento") }
    now = try s.list(storage: storage, folder: there.handle)
    check(!now.contains { $0.name.hasPrefix("grande") }, "nessun pezzo di file rimasto sul telefono")
    let ok = Copier(session: s)
    try ok.copyToPhone([big], storage: storage, folder: there.handle)
    let bigItem = try s.list(storage: storage, folder: there.handle).first { $0.name.hasPrefix("grande") }!
    let dc = Copier(session: s)
    dc.onProgress = { if $0.bytesDone > UInt64(8 * mega) { dc.cancel() } }
    expect(.cancelled, "annulla la ricezione") { try dc.copyToMac([bigItem], into: out) }
    check(try fm.contentsOfDirectory(atPath: out.path) == ["Da Mac"], "nessun pezzo di file rimasto sul Mac")
    try Copier(session: s).copyToMac([bigItem], into: out)
    check(hash(big) == hash(out.appendingPathComponent(big.lastPathComponent)), "dopo gli annullamenti la copia è identica")

    // Cartelle, rinomina, eliminazione (solo su elementi creati da questa prova)
    let f = try s.createFolder("Nuova", storage: storage, parent: there.handle)
    try s.rename(f, to: "Rinominata è")
    now = try s.list(storage: storage, folder: there.handle)
    check(now.contains { $0.name == "Rinominata è" && $0.isFolder }, "crea e rinomina cartella")
    try s.delete(now.first { $0.name == "Rinominata è" }!.handle)
    check(try !s.list(storage: storage, folder: there.handle).contains { $0.name == "Rinominata è" }, "elimina cartella")
}

if real {
    let phones = USBPhone.scan()
    for p in phones { print(p) }
    guard let p = phones.first(where: \.offersFiles) else { print("Nessun telefono pronto."); exit(2) }
    var s = MTPSession(transport: try USBTransport(p))
    do { try s.open() } catch {
        print("Il telefono non risponde (\(error)): ripristino il collegamento…")
        s.close()
        print("  esito:", String(UInt32(bitPattern: ausb_replug(p.deviceID)), radix: 16))
        var again: USBPhone?
        for _ in 0..<20 where again == nil { Thread.sleep(forTimeInterval: 0.5); again = USBPhone.scan().first(where: \.offersFiles) }
        guard let again else { print("Il telefono non è ricomparso."); exit(4) }
        s = MTPSession(transport: try USBTransport(again))
        try s.open()
    }
    print(s.info.maker, s.info.model, "Android:", s.info.isAndroid, "operazioni:", s.info.operations.sorted().map { String($0, radix: 16) })
    let st = try s.storages()
    for x in st { print(x) }
    guard !st.isEmpty else { print("Memoria non accessibile: sblocca il telefono e scegli Trasferimento file."); s.close(); exit(3) }
    for x in st where !x.isReadOnly {
        print("\n== \(x.title)")
        let name = "Prova Trasferimento \(Int(Date().timeIntervalSince1970))"
        let h = try s.createFolder(name, storage: x.id, parent: MTPSession.root)
        print("  cartella di prova creata:", name)
        do { try roundTrip(s, storage: x.id, folder: h, "t\(x.id)") } catch { check(false, "\(error) \(error.localizedDescription)") }
        // Si elimina solo la cartella creata qui sopra, dopo averne ricontrollato il nome.
        if !s.isBroken, try s.item(h).name == name { try s.delete(h); print("  cartella di prova eliminata") }
    }
    s.close()
} else {
    for mode in ["android", "solo 32 bit", "file intero"] {
        print("\n== Telefono simulato (\(mode))")
        let a = base.appendingPathComponent("int-\(mode)"), b = base.appendingPathComponent("sd-\(mode)")
        for u in [a, b] { try fm.createDirectory(at: u.appendingPathComponent("DCIM"), withIntermediateDirectories: true) }
        let fake = FakePhone(internalFolder: a.path, sdFolder: b.path)
        fake.narrowOnly = mode == "solo 32 bit"; fake.noPartial = mode == "file intero"
        let s = MTPSession(transport: fake)
        try s.open()
        check(try s.storages().map(\.title) == ["Memoria interna", "Scheda SD"], "due memorie")
        try roundTrip(s, storage: 0x10001, folder: MTPSession.root, mode, fake: fake)
        check(fake.violations.isEmpty, "protocollo rispettato \(fake.violations)")
        fake.unplugAfter = 0
        expect(.disconnected, "cavo staccato") { _ = try s.storages() }
        check(s.isBroken, "segnala che serve ricollegarsi")
    }
    print("\n== Nomi")
    check(Names.forMac("../../x") == ".._.._x" && Names.forMac("..") == "Senza nome", "nomi pericolosi neutralizzati sul Mac")
    check(Names.forPhone("a:b?.txt") == "a_b_.txt", "nomi non ammessi da Android corretti")
    check(Names.unique("foto.jpg", isFolder: false) { $0 == "foto 2.jpg" } == "foto 3.jpg", "nome libero")
    check(MTPDate.parse("20240131T101112.0+0100") == MTPDate.parse("20240131T091112Z"), "date con fuso")
}
print(bad == 0 ? "\nTUTTO BENE" : "\n\(bad) PROVE NON RIUSCITE")
try? fm.removeItem(at: base)
exit(bad == 0 ? 0 : 1)

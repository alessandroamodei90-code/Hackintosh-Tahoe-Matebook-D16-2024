import Foundation

/// Telefono simulato: parla MTP ma i file stanno in una cartella del Mac. Serve solo per le prove.
/// È volutamente severo: segnala in `violations` ogni errore di protocollo del nostro programma.
final class FakePhone: Transport {
    let maxPacket = 512
    private(set) var violations: [String] = []
    var bytesPerSecond: Double = 0          // 0 = senza limite
    var locked = false
    var narrowOnly = false                  // telefono senza le estensioni di Android
    var noPartial = false
    var unplugAfter = Int.max               // byte ricevuti prima di "staccare il cavo"
    private(set) var sessionOpen = false

    private struct Node { var path: String; var parent: UInt32; var storage: UInt32 }
    private let roots: [UInt32: String]
    private var nodes: [UInt32: Node] = [:]
    private var byPath: [String: UInt32] = [:]
    private var next: UInt32 = 1

    private var outgoing: [[UInt8]] = []    // trasferimenti USB verso il Mac
    private var outPos = 0
    private var command: (op: UInt16, tx: UInt32, p: [UInt32])?
    private var dataHeader: Int?            // lunghezza totale attesa
    private var dataGot = 0
    private var small: [UInt8] = []
    private var pending: (handle: UInt32, size: UInt64, date: Date?)?
    private var sink: FileHandle?
    private var waitingZLP = false
    private var received = 0

    init(internalFolder: String, sdFolder: String?) {
        var r: [UInt32: String] = [0x10001: internalFolder]
        if let sdFolder { r[0x20001] = sdFolder }
        roots = r
    }

    private func fail(_ s: String) { violations.append(s) }
    private func pace(_ n: Int) { if bytesPerSecond > 0 { Thread.sleep(forTimeInterval: Double(n) / bytesPerSecond) } }

    // MARK: Cavo

    func read(_ buffer: UnsafeMutableRawPointer, _ length: Int, timeout: Int) throws -> Int {
        if received >= unplugAfter { throw PhoneError.disconnected }
        if length % maxPacket != 0 { fail("lettura non multipla del pacchetto") }
        guard let t = outgoing.first else { throw PhoneError.timeout }
        let n = min(length, t.count - outPos)
        t.withUnsafeBytes { if n > 0 { buffer.copyMemory(from: $0.baseAddress! + outPos, byteCount: n) } }
        outPos += n
        // Il trasferimento finisce con un pacchetto corto; se era pieno ne segue uno vuoto.
        if n < length || (outPos == t.count && n % maxPacket != 0) { outgoing.removeFirst(); outPos = 0 }
        pace(n)
        return n
    }

    func write(_ buffer: UnsafeRawPointer, _ length: Int, timeout: Int) throws {
        received += length
        if received >= unplugAfter { throw PhoneError.disconnected }
        pace(length)
        let b = UnsafeRawBufferPointer(start: buffer, count: length)
        if waitingZLP {
            if length != 0 { fail("manca il pacchetto vuoto finale") }
            waitingZLP = false
            finishData()
            return
        }
        if length == 0 {
            if dataHeader == 0xFFFF_FFFF { finishData() } else { fail("pacchetto vuoto inatteso") }
            return
        }
        if let total = dataHeader { take(b, total); return }
        var r = Reader(Array(b.prefix(32)))
        let len = Int(try r.u32()), type = try r.u16(), op = try r.u16(), tx = try r.u32()
        if type == 1 {
            if len != length { fail("lunghezza comando errata") }
            if command != nil { fail("comando dentro un altro comando") }
            var p: [UInt32] = []
            while p.count < (length - 12) / 4 { p.append(try r.u32()) }
            command = (op, tx, p)
            if ![0x100C, 0x100D, 0x9804].contains(op) { handle() }
        } else if type == 2, let c = command {
            if c.op != op || c.tx != tx { fail("dati che non corrispondono al comando") }
            small = []
            dataGot = 0
            if op == 0x100D {
                guard let p = pending else { fail("SendObject senza SendObjectInfo"); return }
                if p.size == 0xFFFF_FFFF ? len != 0xFFFF_FFFF : UInt64(len) != p.size + 12 { fail("dimensione dichiarata diversa") }
                let path = nodes[p.handle]!.path
                FileManager.default.createFile(atPath: path, contents: nil)
                sink = FileHandle(forWritingAtPath: path)
            }
            dataHeader = len
            take(b, len)
        } else { fail("pacchetto di tipo \(type)") }
    }

    private func take(_ b: UnsafeRawBufferPointer, _ total: Int) {
        let first = dataGot == 0
        dataGot += b.count
        let payload = UnsafeRawBufferPointer(rebasing: b[(first ? 12 : 0)...])
        if let sink { try? sink.write(contentsOf: payload) } else { small += payload }
        if dataGot > total { fail("troppi byte") }
        if dataGot >= total {
            if total % maxPacket == 0 { waitingZLP = true } else { finishData() }
        } else if b.count % maxPacket != 0, total == 0xFFFF_FFFF { finishData() }
        else if b.count % maxPacket != 0 { fail("pacchetto corto a metà dei dati") }
    }

    private func finishData() { dataHeader = nil; try? sink?.close(); sink = nil; handle() }

    func controlOut(_ request: UInt8, _ bytes: [UInt8]) throws {
        if request == 0x64 {        // annulla
            if bytes.count != 6 { fail("annullamento malformato") }
            try? sink?.close(); sink = nil
            if let p = pending { try? FileManager.default.removeItem(atPath: nodes[p.handle]!.path); forget(p.handle) }
            pending = nil; command = nil; dataHeader = nil; waitingZLP = false
        } else if request == 0x66 { command = nil; dataHeader = nil; outgoing = []; sessionOpen = false }
    }
    func controlIn(_ request: UInt8, _ length: Int) throws -> [UInt8] { [4, 0, 0x01, 0x20] }
    func clearHalts() {}
    func close() {}

    // MARK: Telefono

    private func respond(_ code: UInt16, _ p: [UInt32] = []) {
        var w = Writer()
        w.int(UInt32(12 + 4 * p.count)); w.int(UInt16(3)); w.int(code); w.int(command?.tx ?? 0)
        p.forEach { w.int($0) }
        outgoing.append(w.d)
        command = nil
    }
    private func send(_ d: [UInt8]) {
        var w = Writer()
        w.int(UInt32(12 + d.count)); w.int(UInt16(2)); w.int(command!.op); w.int(command!.tx)
        outgoing.append(w.d + d)
        respond(0x2001)
    }
    private func register(_ path: String, _ parent: UInt32, _ storage: UInt32) -> UInt32 {
        if let h = byPath[path] { return h }
        let h = next; next += 1
        nodes[h] = Node(path: path, parent: parent, storage: storage); byPath[path] = h
        return h
    }
    private func forget(_ h: UInt32) {
        guard let p = nodes[h]?.path else { return }
        for (k, n) in nodes where n.path == p || n.path.hasPrefix(p + "/") { nodes[k] = nil; byPath[n.path] = nil }
    }

    private func handle() {
        guard let c = command else { return }
        let fm = FileManager.default
        if c.op != 0x1001, c.op != 0x1002, !sessionOpen { return respond(0x2003) }
        switch c.op {
        case 0x1001:
            var w = Writer()
            w.int(UInt16(100)); w.int(UInt32(6)); w.int(UInt16(100)); w.string("microsoft.com: 1.0; android.com: 1.0;"); w.int(UInt16(0))
            var ops: [UInt16] = [0x1001, 0x1002, 0x1003, 0x1004, 0x1005, 0x1007, 0x1008, 0x1009, 0x100B, 0x100C, 0x100D, 0x9803, 0x9804]
            if !noPartial { ops.append(0x101B); if !narrowOnly { ops.append(0x95C1) } }
            w.int(UInt32(ops.count)); ops.forEach { w.int($0) }
            for _ in 0..<4 { w.int(UInt32(0)) }
            w.string("Simulato"); w.string("Telefono di prova"); w.string("1"); w.string("0")
            send(w.d)
        case 0x1002:
            if sessionOpen { return respond(0x201E) }
            sessionOpen = true; respond(0x2001)
        case 0x1003: sessionOpen = false; respond(0x2001)
        case 0x1004:
            var w = Writer()
            let ids = locked ? [] : roots.keys.sorted()
            w.int(UInt32(ids.count)); ids.forEach { w.int($0) }
            send(w.d)
        case 0x1005:
            let sd = c.p[0] == 0x20001
            var w = Writer()
            w.int(UInt16(sd ? 4 : 3)); w.int(UInt16(2)); w.int(UInt16(0))
            w.int(UInt64(sd ? 64_000_000_000 : 128_000_000_000)); w.int(UInt64(sd ? 41_300_000_000 : 52_700_000_000))
            w.int(UInt32.max); w.string(sd ? "Scheda SD" : "Memoria condivisa interna"); w.string("")
            send(w.d)
        case 0x1007:
            let parent = c.p[2]
            guard let dir = parent == MTPSession.root ? roots[c.p[0]] : nodes[parent]?.path else { return respond(0x201A) }
            let hs = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).map { register(dir + "/" + $0, parent, c.p[0]) }
            var w = Writer()
            w.int(UInt32(hs.count)); hs.forEach { w.int($0) }
            send(w.d)
        case 0x1008:
            guard let n = nodes[c.p[0]], let a = try? fm.attributesOfItem(atPath: n.path) else { return respond(0x2009) }
            let dir = a[.type] as? FileAttributeType == .typeDirectory
            var w = Writer()
            w.int(n.storage); w.int(UInt16(dir ? 0x3001 : 0x3000)); w.int(UInt16(0))
            w.int(UInt32(dir ? 0 : min((a[.size] as! NSNumber).uint64Value, 0xFFFF_FFFF)))
            w.int(UInt16(0)); for _ in 0..<6 { w.int(UInt32(0)) }
            w.int(n.parent == MTPSession.root ? 0 : n.parent); w.int(UInt16(dir ? 1 : 0)); w.int(UInt32(0)); w.int(UInt32(0))
            w.string((n.path as NSString).lastPathComponent.precomposedStringWithCanonicalMapping); w.string("")
            w.string(MTPDate.string(a[.modificationDate] as! Date)); w.string("")
            send(w.d)
        case 0x9803:
            guard let n = nodes[c.p[0]], let a = try? fm.attributesOfItem(atPath: n.path) else { return respond(0x2009) }
            var w = Writer(); w.int((a[.size] as! NSNumber).uint64Value); send(w.d)
        case 0x1009, 0x101B, 0x95C1:
            guard let n = nodes[c.p[0]], let f = FileHandle(forReadingAtPath: n.path) else { return respond(0x2009) }
            defer { try? f.close() }
            if c.op == 0x1009 { return send([UInt8](f.readDataToEndOfFile())) }
            let off = c.op == 0x95C1 ? UInt64(c.p[1]) | UInt64(c.p[2]) << 32 : UInt64(c.p[1])
            try? f.seek(toOffset: off)
            send([UInt8](f.readData(ofLength: Int(c.op == 0x95C1 ? c.p[3] : c.p[2]))))
        case 0x100B:
            guard let n = nodes[c.p[0]] else { return respond(0x2009) }
            try? fm.removeItem(atPath: n.path); forget(c.p[0]); respond(0x2001)
        case 0x100C:
            var r = Reader(small)
            do {
                _ = try r.u32(); let format = try r.u16(); _ = try r.u16(); let size = try r.u32(); _ = try r.u16()
                for _ in 0..<6 { _ = try r.u32() }
                _ = try r.u32(); _ = try r.u16(); _ = try r.u32(); _ = try r.u32()
                let name = try r.string()
                _ = try r.string()
                let date = MTPDate.parse(try r.string())
                guard let dir = c.p[1] == MTPSession.root ? roots[c.p[0]] : nodes[c.p[1]]?.path else { return respond(0x201A) }
                let path = dir + "/" + name
                if fm.fileExists(atPath: path) { fail("sovrascrittura di \(name)"); return respond(0x2002) }
                let h = register(path, c.p[1], c.p[0])
                if format == 0x3001 { try fm.createDirectory(atPath: path, withIntermediateDirectories: false) }
                else { pending = (h, UInt64(size), date) }
                respond(0x2001, [c.p[0], c.p[1], h])
            } catch { fail("ObjectInfo illeggibile"); respond(0x2002) }
        case 0x100D:
            if let p = pending, let d = p.date, let path = nodes[p.handle]?.path {
                try? fm.setAttributes([.modificationDate: d], ofItemAtPath: path)
            }
            pending = nil; respond(0x2001)
        case 0x9804:
            var r = Reader(small)
            guard let name = try? r.string(), let n = nodes[c.p[0]] else { return respond(0x2009) }
            let new = (n.path as NSString).deletingLastPathComponent + "/" + name
            do { try fm.moveItem(atPath: n.path, toPath: new) } catch { return respond(0x2002) }
            forget(c.p[0])
            nodes[c.p[0]] = Node(path: new, parent: n.parent, storage: n.storage); byPath[new] = c.p[0]
            respond(0x2001)
        default: respond(0x2005)
        }
    }
}

import Foundation

/// Conversazione MTP con un telefono. I metodi sono bloccanti: vanno chiamati fuori dal thread principale.
/// Le richieste passano una alla volta e in ordine di arrivo, così si può sfogliare mentre si copia.
final class MTPSession {
    static let root: UInt32 = 0xFFFF_FFFF
    private static let unknownLength: UInt32 = 0xFFFF_FFFF
    private static let bufferSize = 1 << 20
    private static let chunk: UInt64 = 4 << 20

    private let transport: Transport
    private let line = DispatchQueue(label: "mtp.linea")
    private let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 4096)
    private var transaction: UInt32 = 0
    private(set) var info = PhoneInfo(maker: "", model: "", isAndroid: false, operations: [])
    /// Diventa vero se il dialogo si è interrotto a metà e serve ricollegarsi.
    private(set) var isBroken = false

    init(transport: Transport) { self.transport = transport }
    deinit { transport.close(); buffer.deallocate() }

    // MARK: Apertura

    func open() throws {
        try line.sync {
            do {
                try openSession()
            } catch PhoneError.disconnected {
                throw PhoneError.disconnected
            } catch {
                // Il programma precedente può aver lasciato il dialogo a metà: si riparte da zero.
                try? transport.controlOut(0x66, [])
                transport.clearHalts()
                Thread.sleep(forTimeInterval: 0.3)
                isBroken = false
                try openSession()
            }
            info = try readInfo()
        }
    }

    private func openSession() throws {
        transaction = 0
        do {
            _ = try run(0x1002, [1], timeout: 5000)
        } catch PhoneError.response(0x201E) {
            transaction = 1
            _ = try? run(0x1003, [], timeout: 5000)
            transaction = 0
            _ = try run(0x1002, [1], timeout: 5000)
        }
    }

    func close() {
        line.sync {
            if !isBroken { _ = try? run(0x1003, [], timeout: 1000) }
            isBroken = true
            transport.close()
        }
    }

    private func readInfo() throws -> PhoneInfo {
        var r = Reader(try fetch(0x1001, []))
        _ = try r.u16(); _ = try r.u32(); _ = try r.u16()
        let ext = try r.string()
        _ = try r.u16()
        let ops = try r.array(UInt16.self)
        for _ in 0..<4 { _ = try r.array(UInt16.self) }
        let maker = try r.string(), model = try r.string()
        return PhoneInfo(maker: maker, model: model,
                         isAndroid: ext.contains("android") || ext.contains("microsoft.com"),
                         operations: Set(ops))
    }

    // MARK: Lettura

    func storages() throws -> [RemoteStorage] {
        try line.sync {
            var r = Reader(try fetch(0x1004, []))
            // Una memoria "logica" uguale a zero è uno slot vuoto.
            return try r.array(UInt32.self).filter { $0 & 0xFFFF != 0 }.compactMap { id in
                guard let data = try skipRefused({ try fetch(0x1005, [id]) }) else { return nil }
                var s = Reader(data)
                let type = try s.u16()
                _ = try s.u16()
                let access = try s.u16(), capacity = try s.u64(), free = try s.u64()
                _ = try s.u32()
                let label = try s.string()
                return RemoteStorage(id: id, label: label, isRemovable: type == 4 || type == 2,
                                     isReadOnly: access != 0, capacity: capacity, free: free)
            }
        }
    }

    /// Elenca una cartella. `partial` riceve gli elementi man mano e restituisce false per fermarsi.
    func list(storage: UInt32, folder: UInt32, partial: (([RemoteItem]) -> Bool)? = nil) throws -> [RemoteItem] {
        let handles: [UInt32] = try line.sync {
            var r = Reader(try fetch(0x1007, [storage, 0, folder], timeout: 60_000))
            return try r.array(UInt32.self)
        }
        var items: [RemoteItem] = []
        var last = Date()
        for h in handles {
            if let item = try skipRefused({ try item(h) }) { items.append(item) }
            if let partial, Date().timeIntervalSince(last) > 0.25 {
                last = Date()
                if !partial(items) { throw PhoneError.cancelled }
            }
        }
        return items
    }

    func item(_ handle: UInt32) throws -> RemoteItem {
        try line.sync {
            var r = Reader(try fetch(0x1008, [handle]))
            let storage = try r.u32(), format = try r.u16()
            _ = try r.u16()
            var size = UInt64(try r.u32())
            _ = try r.u16()
            for _ in 0..<6 { _ = try r.u32() }
            _ = try r.u32()                         // cartella che lo contiene
            let association = try r.u16()
            _ = try r.u32(); _ = try r.u32()
            let name = try r.string()
            let captured = try r.string(), modified = try r.string()
            let isFolder = format == 0x3001 && association <= 1
            if size == UInt64(Self.unknownLength), !isFolder {   // oltre 4 GB
                var p = Reader(try fetch(0x9803, [handle, 0xDC04]))
                size = try p.u64()
            }
            return RemoteItem(handle: handle, storage: storage, name: name, isFolder: isFolder,
                              size: isFolder ? 0 : size,
                              date: MTPDate.parse(modified) ?? MTPDate.parse(captured))
        }
    }

    /// Scarica un file a pezzi, così si può annullare in qualsiasi momento senza confondere il telefono.
    func download(_ item: RemoteItem, cancelled: @escaping () -> Bool, sink: @escaping (UnsafeRawBufferPointer) throws -> Void) throws {
        guard item.size > 0 else { return }
        let wide = info.operations.contains(0x95C1)
        let narrow = info.operations.contains(0x101B) && item.size < UInt64(UInt32.max)
        guard wide || narrow else {
            var got: UInt64 = 0
            try line.sync {
                _ = try run(0x1009, [item.handle], sink: { got += UInt64($0.count); if !cancelled() { try sink($0) } })
            }
            if cancelled() { throw PhoneError.cancelled }
            if got != item.size { throw PhoneError.message("Il file è arrivato incompleto.") }
            return
        }
        var offset: UInt64 = 0
        while offset < item.size {
            if cancelled() { throw PhoneError.cancelled }
            let want = UInt32(min(Self.chunk, item.size - offset))
            let params = wide
                ? [item.handle, UInt32(truncatingIfNeeded: offset), UInt32(offset >> 32), want]
                : [item.handle, UInt32(offset), want]
            var got: UInt64 = 0
            try line.sync {
                _ = try run(wide ? 0x95C1 : 0x101B, params, sink: { got += UInt64($0.count); try sink($0) })
            }
            if got == 0 || got > UInt64(want) { throw PhoneError.message("Il file è arrivato incompleto.") }
            offset += got
        }
    }

    // MARK: Modifica

    func createFolder(_ name: String, storage: UInt32, parent: UInt32) throws -> UInt32 {
        try line.sync {
            try sendInfo(name: name, storage: storage, parent: parent, size: 0, folder: true, date: nil)
        }
    }

    /// Invia un file. `source` deve riempire il buffer e restituire quanti byte ha scritto.
    func upload(name: String, size: UInt64, date: Date?, storage: UInt32, parent: UInt32, cancelled: () -> Bool,
                source: @escaping (UnsafeMutableRawPointer, Int) throws -> Int) throws -> UInt32 {
        let handle: UInt32 = try line.sync {
            // Ai telefoni Android i file grandi si mandano "senza dimensione dichiarata": così un invio si può
            // chiudere in anticipo. La richiesta standard di annullamento, invece, blocca alcuni telefoni (Pixel).
            var open = info.operations.contains(0x95C1) && size > Self.chunk
            var h: UInt32
            do {
                h = try sendInfo(name: name, storage: storage, parent: parent, size: open ? UInt64.max : size, folder: false, date: date)
            } catch PhoneError.response where open {
                open = false
                h = try sendInfo(name: name, storage: storage, parent: parent, size: size, folder: false, date: date)
            }
            do {
                _ = try run(0x100D, [], send: (size, source), open: open, cancelled: cancelled, timeout: 60_000)
            } catch {
                // Toglie solo il pezzo di file appena creato da noi.
                if !isBroken { _ = try? run(0x100B, [h, 0]) }
                throw error
            }
            return h
        }
        if let check = try skipRefused({ try item(handle) }), check.size != size {
            try? delete(handle)
            throw PhoneError.message("Il file copiato sul telefono è incompleto.")
        }
        return handle
    }

    func rename(_ handle: UInt32, to name: String) throws {
        guard info.operations.contains(0x9804) else {
            throw PhoneError.message("Questo telefono non permette di rinominare dal computer.")
        }
        var w = Writer()
        w.string(name)
        _ = try line.sync { try run(0x9804, [handle, 0xDC07], data: w.d) }
    }

    func delete(_ handle: UInt32) throws {
        _ = try line.sync { try run(0x100B, [handle, 0], timeout: 120_000) }
    }

    private func sendInfo(name: String, storage: UInt32, parent: UInt32, size: UInt64, folder: Bool, date: Date?) throws -> UInt32 {
        var w = Writer()
        w.int(storage)
        w.int(UInt16(folder ? 0x3001 : 0x3000))
        w.int(UInt16(0))
        w.int(UInt32(min(size, UInt64(Self.unknownLength))))
        w.int(UInt16(0))
        for _ in 0..<6 { w.int(UInt32(0)) }
        w.int(parent)
        w.int(UInt16(folder ? 1 : 0))
        w.int(UInt32(0)); w.int(UInt32(0))
        w.string(name)
        w.string("")
        w.string(date.map(MTPDate.string) ?? "")
        w.string("")
        let p = try run(0x100C, [storage, parent], data: w.d)
        guard p.count >= 3, p[2] != 0 else { throw PhoneError.badData("manca il nuovo file") }
        return p[2]
    }

    // MARK: Scambio dei pacchetti (sempre dentro `line`)

    private func skipRefused<T>(_ body: () throws -> T) throws -> T? {
        do { return try body() } catch PhoneError.response { return nil }
    }

    private func fetch(_ op: UInt16, _ params: [UInt32], timeout: Int = 20_000) throws -> [UInt8] {
        var all: [UInt8] = []
        _ = try run(op, params, sink: { all.append(contentsOf: $0) }, timeout: timeout)
        return all
    }

    private func run(_ op: UInt16, _ params: [UInt32], data: [UInt8], timeout: Int = 20_000) throws -> [UInt32] {
        var i = 0
        return try run(op, params, send: (UInt64(data.count), { p, n in
            data.withUnsafeBytes { p.copyMemory(from: $0.baseAddress! + i, byteCount: n) }
            i += n
            return n
        }), timeout: timeout)
    }

    private func run(_ op: UInt16, _ params: [UInt32],
                     send: (size: UInt64, source: (UnsafeMutableRawPointer, Int) throws -> Int)? = nil,
                     open: Bool = false,
                     cancelled: () -> Bool = { false },
                     sink: ((UnsafeRawBufferPointer) throws -> Void)? = nil,
                     timeout: Int = 20_000) throws -> [UInt32] {
        if isBroken { throw PhoneError.disconnected }
        let tx = transaction
        transaction = transaction >= 0xFFFF_FFFE ? 1 : transaction + 1
        do {
            var w = Writer()
            w.int(UInt32(12 + 4 * params.count)); w.int(UInt16(1)); w.int(op); w.int(tx)
            params.forEach { w.int($0) }
            try w.d.withUnsafeBytes { try transport.write($0.baseAddress!, $0.count, timeout: 5000) }
            let stopped = try send.flatMap { try sendData(op, tx, $0.size, $0.source, open, cancelled) }
            let reply = Result { try receive(tx, sink: sink, timeout: timeout) }
            if let stopped {
                if case .failure(let e as PhoneError) = reply, e.stopsEverything { isBroken = true }
                throw stopped
            }
            return try reply.get()
        } catch let e as PhoneError {
            switch e {
            case .disconnected, .timeout, .badData: isBroken = true
            default: break
            }
            throw e
        }
    }

    /// Manda i dati. Se ci si ferma prima della fine restituisce il motivo, dopo aver chiuso l'invio in modo regolare.
    private func sendData(_ op: UInt16, _ tx: UInt32, _ size: UInt64, _ source: (UnsafeMutableRawPointer, Int) throws -> Int,
                          _ open: Bool, _ cancelled: () -> Bool) throws -> Error? {
        let total = size + 12
        var header = Writer()
        header.int(open ? Self.unknownLength : UInt32(min(total, UInt64(Self.unknownLength))))
        header.int(UInt16(2)); header.int(op); header.int(tx)
        header.d.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress!, byteCount: 12) }
        var filled = 12
        var left = size
        var stopped: Error?
        let short = size <= Self.chunk      // pochi istanti: si fa prima a finire che a interrompere
        repeat {
            do {
                if !short, cancelled() { throw PhoneError.cancelled }
                while stopped == nil, left > 0, filled < Self.bufferSize {
                    let n = try source(buffer + filled, Int(min(left, UInt64(Self.bufferSize - filled))))
                    if n <= 0 { throw PhoneError.message("Il file è cambiato durante la copia.") }
                    filled += n
                    left -= UInt64(n)
                }
            } catch {
                stopped = error
                if open {
                    // Un pacchetto corto chiude l'invio; quello che è già nel buffer non serve più.
                    try transport.write(buffer, left == size ? 12 : 0, timeout: 5000)
                    return error
                }
                if !short { try abort(tx); throw error }
            }
            if stopped != nil {             // file piccolo: si completa con zeri e poi si elimina
                let n = Int(min(left, UInt64(Self.bufferSize - filled)))
                memset(buffer + filled, 0, n)
                filled += n
                left -= UInt64(n)
            }
            try transport.write(buffer, filled, timeout: 30_000)
            filled = 0
        } while left > 0
        // Se l'ultimo pacchetto era pieno, un pacchetto vuoto segnala la fine.
        if total % UInt64(transport.maxPacket) == 0 { try transport.write(buffer, 0, timeout: 5000) }
        return stopped
    }

    /// Interrompe un invio a metà e rimette il telefono in ascolto.
    private func abort(_ tx: UInt32) throws {
        var w = Writer()
        w.int(UInt16(0x4001)); w.int(tx)
        do {
            try transport.controlOut(0x64, w.d)
            for _ in 0..<40 {
                Thread.sleep(forTimeInterval: 0.05)
                guard let s = try? transport.controlIn(0x67, 32), s.count >= 4 else { continue }
                if UInt16(s[2]) | UInt16(s[3]) << 8 == 0x2001 { break }
            }
            // Android ferma apposta i due canali per confermare l'annullamento: prima si sbloccano...
            transport.clearHalts()
            // ...poi si buttano via eventuali risposte rimaste in coda.
            for _ in 0..<8 {
                do { _ = try transport.read(buffer, transport.maxPacket, timeout: 300) } catch { break }
            }
            transport.clearHalts()
            _ = try fetch(0x1004, [], timeout: 5000)
        } catch {
            isBroken = true
        }
    }

    private func receive(_ tx: UInt32, sink: ((UnsafeRawBufferPointer) throws -> Void)?, timeout: Int) throws -> [UInt32] {
        var sinkError: Error?
        func deliver(_ from: Int, _ count: Int) {
            guard count > 0, sinkError == nil, let sink else { return }
            do { try sink(UnsafeRawBufferPointer(start: buffer + from, count: count)) } catch { sinkError = error }
        }
        func header(_ n: Int) throws -> (length: UInt32, type: UInt16, code: UInt16, tx: UInt32) {
            var r = Reader(Array(UnsafeRawBufferPointer(start: buffer, count: min(n, 12))))
            return (try r.u32(), try r.u16(), try r.u16(), try r.u32())
        }
        func finish(_ code: UInt16, _ n: Int) throws -> [UInt32] {
            if let sinkError { throw sinkError }
            guard code == 0x2001 else { throw PhoneError.response(code) }
            var r = Reader(Array(UnsafeRawBufferPointer(start: buffer + 12, count: min(n - 12, 20))))
            return try (0..<((min(n, 32) - 12) / 4)).map { _ in try r.u32() }
        }

        var stray = 0
        while stray < 16 {
            let n = try transport.read(buffer, transport.maxPacket, timeout: timeout)
            if n == 0 { stray += 1; continue }
            let h = try header(n)
            if h.type == 3 {
                // Una risposta con un altro numero è un residuo di una richiesta precedente.
                if h.tx != tx { stray += 1; continue }
                return try finish(h.code, n)
            }
            guard h.type == 2, h.length >= 12, h.length != Self.unknownLength else { throw PhoneError.badData("pacchetto inatteso") }
            let mine = h.tx == tx
            var left = Int(h.length) - n
            if left < 0 { throw PhoneError.badData("lunghezza errata") }
            if mine { deliver(12, n - 12) }
            var endedEarly = n < transport.maxPacket && n > 12
            while left > 0 {
                // Mai chiedere più del dovuto: la risposta finale non deve finire in mezzo ai dati.
                let packets = (left + transport.maxPacket - 1) / transport.maxPacket * transport.maxPacket
                let m = try transport.read(buffer, min(packets, Self.bufferSize), timeout: timeout)
                if endedEarly, m >= 12, m <= 32, let r = try? header(m), r.type == 3, r.tx == tx, Int(r.length) == m {
                    _ = try finish(r.code, m)
                    throw PhoneError.message("Il telefono ha interrotto l'invio.")
                }
                if m > left { throw PhoneError.badData("troppi dati") }
                if mine { deliver(0, m) }
                left -= m
                endedEarly = m % transport.maxPacket != 0 || m == 0
                if m == 0 { stray += 1; if stray > 16 { throw PhoneError.badData("invio interrotto") } }
            }
        }
        throw PhoneError.badData("nessuna risposta")
    }
}

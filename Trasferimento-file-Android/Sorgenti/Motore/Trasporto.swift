import Foundation

enum PhoneError: LocalizedError, Equatable {
    case disconnected
    case busy(owner: String)
    case timeout
    case cancelled
    case response(UInt16)
    case badData(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .disconnected: return "Il telefono è stato scollegato."
        case .busy: return "Un'altra app sta usando il telefono."
        case .timeout: return "Il telefono non risponde. Controlla che sia sbloccato."
        case .cancelled: return "Operazione annullata."
        case .badData(let what): return "Il telefono ha inviato una risposta non valida (\(what))."
        case .message(let m): return m
        case .response(let code):
            switch code {
            case 0x2005: return "Il telefono non permette questa operazione."
            case 0x2009: return "Il file non è più sul telefono. Aggiorna l'elenco."
            case 0x200C: return "Non c'è abbastanza spazio sul telefono."
            case 0x200D, 0x200E, 0x200F: return "Il telefono non permette di modificare questo elemento."
            case 0x2012: return "Alcuni elementi non sono stati eliminati."
            case 0x2013, 0x2008: return "La memoria del telefono non è disponibile. Sblocca il telefono."
            case 0x2019: return "Il telefono è occupato. Riprova tra poco."
            case 0x201A: return "La cartella non esiste più sul telefono. Aggiorna l'elenco."
            case 0xA80A: return "Il telefono non accetta questo tipo di file."
            default: return String(format: "Il telefono ha rifiutato l'operazione (codice %04X).", code)
            }
        }
    }

    /// Errori dopo i quali non ha senso passare al file successivo.
    var stopsEverything: Bool {
        switch self {
        case .disconnected, .busy, .timeout, .cancelled, .badData: return true
        case .response(let c): return c == 0x200C || c == 0x2013 || c == 0x2003
        case .message: return false
        }
    }
}

/// Il canale su cui viaggiano i dati: il cavo USB vero, oppure il telefono simulato delle prove.
protocol Transport: AnyObject {
    var maxPacket: Int { get }
    func read(_ buffer: UnsafeMutableRawPointer, _ length: Int, timeout: Int) throws -> Int
    func write(_ buffer: UnsafeRawPointer, _ length: Int, timeout: Int) throws
    func controlOut(_ request: UInt8, _ bytes: [UInt8]) throws
    func controlIn(_ request: UInt8, _ length: Int) throws -> [UInt8]
    func clearHalts()
    func close()
}

struct USBPhone: Equatable {
    var interfaceID: UInt64
    var deviceID: UInt64
    var vendor: UInt16
    var product: UInt16
    var name: String
    var owner: String
    var offersFiles: Bool { interfaceID != 0 }

    static func scan() -> [USBPhone] {
        var raw = [ausb_device](repeating: ausb_device(), count: 16)
        let n = Int(ausb_scan(&raw, 16))
        return raw.prefix(n).map { d in
            let product = cString(d.productName), vendor = cString(d.vendorName)
            let name = product.isEmpty || product.uppercased() == "ANDROID"
                ? (vendor.isEmpty ? "Telefono" : vendor) : product
            return USBPhone(interfaceID: d.interfaceID, deviceID: d.deviceID, vendor: d.vendor, product: d.product,
                            name: name, owner: cString(d.owner))
        }
    }

    private static func cString<T>(_ tuple: T) -> String {
        withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            .trimmingCharacters(in: .whitespaces)
    }
}

final class USBTransport: Transport {
    private var handle: OpaquePointer?
    let maxPacket: Int

    init(_ phone: USBPhone) throws {
        var h: OpaquePointer?
        let err = ausb_open(phone.interfaceID, &h)
        guard err == 0, let h else {
            if ausb_is_busy(err) {
                let owner = USBPhone.scan().first { $0.interfaceID == phone.interfaceID }?.owner ?? ""
                throw PhoneError.busy(owner: owner)
            }
            throw Self.error(err)
        }
        handle = h
        maxPacket = Int(ausb_max_packet(h))
    }

    deinit { close() }

    private static func error(_ code: Int32) -> PhoneError {
        if ausb_is_gone(code) { return .disconnected }
        if ausb_is_timeout(code) { return .timeout }
        return .badData(String(format: "USB %08X", UInt32(bitPattern: code)))
    }

    private func open() throws -> OpaquePointer {
        guard let handle else { throw PhoneError.disconnected }
        return handle
    }

    func read(_ buffer: UnsafeMutableRawPointer, _ length: Int, timeout: Int) throws -> Int {
        var n: UInt32 = 0
        let err = ausb_read(try open(), buffer, UInt32(length), UInt32(timeout), &n)
        trace("IN \(length) -> \(n) err \(String(UInt32(bitPattern: err), radix: 16)) \(n <= 64 ? Array(UnsafeRawBufferPointer(start: buffer, count: Int(n))).description : "")")
        if err != 0 { throw Self.error(err) }
        return Int(n)
    }

    func write(_ buffer: UnsafeRawPointer, _ length: Int, timeout: Int) throws {
        let err = ausb_write(try open(), buffer, UInt32(length), UInt32(timeout))
        trace("OUT \(length) err \(String(UInt32(bitPattern: err), radix: 16))")
        if err != 0 { throw Self.error(err) }
    }

    func controlOut(_ request: UInt8, _ bytes: [UInt8]) throws {
        var b = bytes
        let err = ausb_control(try open(), 0x21, request, &b, UInt16(b.count), nil)
        trace("CTL-OUT \(request) err \(String(UInt32(bitPattern: err), radix: 16))")
        if err != 0 { throw Self.error(err) }
    }

    func controlIn(_ request: UInt8, _ length: Int) throws -> [UInt8] {
        var b = [UInt8](repeating: 0, count: length)
        var n: UInt16 = 0
        let err = ausb_control(try open(), 0xA1, request, &b, UInt16(length), &n)
        trace("CTL-IN \(request) err \(String(UInt32(bitPattern: err), radix: 16)) \(b.prefix(Int(n)))")
        if err != 0 { throw Self.error(err) }
        return Array(b.prefix(Int(n)))
    }

    func clearHalts() { if let handle { ausb_clear_halts(handle) } }

    func close() {
        if let h = handle { handle = nil; ausb_close(h) }
    }
}

private let tracing = ProcessInfo.processInfo.environment["TRASFERIMENTO_TRACCIA"] != nil
private func trace(_ s: @autoclosure () -> String) { if tracing { FileHandle.standardError.write(Data((s() + "\n").utf8)) } }

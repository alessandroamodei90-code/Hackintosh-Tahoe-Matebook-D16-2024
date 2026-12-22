import Foundation

/// Legge i dati del telefono controllando sempre i limiti: non ci si fida di ciò che arriva dal cavo.
struct Reader {
    let d: [UInt8]
    var i = 0
    init(_ d: [UInt8]) { self.d = d }

    mutating func int<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let n = MemoryLayout<T>.size
        guard i + n <= d.count else { throw PhoneError.badData("dati troncati") }
        var v: T = 0
        for k in 0..<n { v |= T(truncatingIfNeeded: UInt64(d[i + k]) << (8 * UInt64(k))) }
        i += n
        return v
    }
    mutating func u8() throws -> UInt8 { try int(UInt8.self) }
    mutating func u16() throws -> UInt16 { try int(UInt16.self) }
    mutating func u32() throws -> UInt32 { try int(UInt32.self) }
    mutating func u64() throws -> UInt64 { try int(UInt64.self) }

    mutating func string() throws -> String {
        let n = Int(try u8())
        var units: [UInt16] = []
        for _ in 0..<n { units.append(try u16()) }
        if let end = units.firstIndex(of: 0) { units.removeSubrange(end...) }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func array<T: FixedWidthInteger>(_: T.Type) throws -> [T] {
        let n = Int(try u32())
        guard n <= (d.count - i) / MemoryLayout<T>.size else { throw PhoneError.badData("elenco troncato") }
        return try (0..<n).map { _ in try int(T.self) }
    }
}

struct Writer {
    var d: [UInt8] = []
    mutating func int<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    mutating func string(_ s: String) {
        if s.isEmpty { d.append(0); return }
        let units = Array(s.utf16.prefix(254))
        d.append(UInt8(units.count + 1))
        units.forEach { int($0) }
        int(UInt16(0))
    }
}

enum MTPDate {
    private static func formatter(_ format: String, utc: Bool) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = utc ? TimeZone(identifier: "UTC") : .current
        f.dateFormat = format
        return f
    }
    static func parse(_ s: String) -> Date? {
        guard s.count >= 15 else { return nil }
        let base = String(s.prefix(15)), tail = s.dropFirst(15).drop { $0 == "." || $0.isNumber }
        if tail.hasPrefix("+") || tail.hasPrefix("-") {
            return formatter("yyyyMMdd'T'HHmmssZ", utc: true).date(from: base + tail)
        }
        return formatter("yyyyMMdd'T'HHmmss", utc: tail == "Z").date(from: base)
    }
    static func string(_ d: Date) -> String { formatter("yyyyMMdd'T'HHmmss", utc: false).string(from: d) }
}

struct RemoteItem: Identifiable, Hashable {
    var handle: UInt32
    var storage: UInt32
    var name: String
    var isFolder: Bool
    var size: UInt64
    var date: Date?
    var id: UInt32 { handle }
}

struct RemoteStorage: Identifiable, Hashable {
    var id: UInt32
    var label: String
    var isRemovable: Bool
    var isReadOnly: Bool
    var capacity: UInt64
    var free: UInt64
    var title: String { isRemovable ? "Scheda SD" : "Memoria interna" }
}

struct PhoneInfo {
    var maker: String
    var model: String
    var isAndroid: Bool
    var operations: Set<UInt16>
}

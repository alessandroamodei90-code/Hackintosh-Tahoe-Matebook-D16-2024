import AppKit
import UniformTypeIdentifiers

enum Format {
    private static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter(); f.countStyle = .file; f.allowsNonnumericFormatting = false; return f
    }()
    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT")
        f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true; return f
    }()
    private static var kinds: [String: String] = [:]
    private static var icons: [String: NSImage] = [:]

    static func size(_ n: UInt64) -> String { bytes.string(fromByteCount: Int64(clamping: n)) }
    static func date(_ d: Date?) -> String { d.map(day.string) ?? "--" }
    static func duration(_ s: Double) -> String {
        if s < 60 { return "circa \(max(5, Int(s / 5) * 5)) secondi" }
        let m = Int((s / 60).rounded())
        if m < 60 { return m == 1 ? "circa 1 minuto" : "circa \(m) minuti" }
        let h = Int((s / 3600).rounded())
        return h == 1 ? "circa 1 ora" : "circa \(h) ore"
    }
    static func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
    static func type(_ item: RemoteItem) -> UTType {
        if item.isFolder { return .folder }
        let e = ext(item.name)
        return (e.isEmpty ? nil : UTType(filenameExtension: e, conformingTo: .data)) ?? .data
    }
    static func kind(_ item: RemoteItem) -> String {
        if item.isFolder { return "Cartella" }
        let e = ext(item.name)
        if let k = kinds[e] { return k }
        let k = type(item).localizedDescription ?? (e.isEmpty ? "Documento" : "Documento \(e.uppercased())")
        kinds[e] = k
        return k
    }
    static func icon(_ item: RemoteItem) -> NSImage {
        let key = item.isFolder ? "/" : ext(item.name)
        if let i = icons[key] { return i }
        let i = NSWorkspace.shared.icon(for: type(item))
        icons[key] = i
        return i
    }
}

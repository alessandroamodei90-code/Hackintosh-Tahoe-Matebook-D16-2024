import Foundation

enum ConflictChoice { case replace, keepBoth, skip }   // per le cartelle "replace" significa unire

struct Conflict {
    var name: String
    var isFolder: Bool          // entrambi sono cartelle: si possono unire
    var canReplace: Bool        // falso se uno è un file e l'altro una cartella
    var onPhone: Bool
}

struct CopyProgress {
    var currentName = ""
    var filesDone = 0
    var filesTotal = 0
    var bytesDone: UInt64 = 0
    var bytesTotal: UInt64 = 0
    var counting = true
}

struct CopyFailure: Identifiable {
    let id = UUID()
    var name: String
    var reason: String
}

enum Names {
    /// Nome accettato da Android e dalle schede SD.
    static func forPhone(_ s: String) -> String {
        var out = s.precomposedStringWithCanonicalMapping
            .map { "\\/:*?\"<>|".contains($0) || $0.unicodeScalars.contains { $0.value < 32 } ? "_" : String($0) }.joined()
        while out.hasSuffix(" ") || out.hasSuffix(".") { out.removeLast() }
        return out.isEmpty ? "Senza nome" : out
    }
    /// Nome sicuro sul Mac: non può mai uscire dalla cartella scelta.
    static func forMac(_ s: String) -> String {
        let out = s.map { $0 == "/" || $0 == ":" || $0 == "\0" ? "_" : $0 }
        let name = String(out)
        return name.isEmpty || name == "." || name == ".." ? "Senza nome" : name
    }
    static func key(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }

    static func unique(_ name: String, isFolder: Bool, taken: (String) -> Bool) -> String {
        let ext = isFolder ? "" : (name as NSString).pathExtension
        let base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = "\(base) \(n)" + (ext.isEmpty ? "" : ".\(ext)")
            if !taken(candidate) { return candidate }
            n += 1
        }
    }
    static func isJunk(_ name: String) -> Bool { name == ".DS_Store" || name.hasPrefix("._") }
}

/// Esegue una copia intera, in una direzione. Lavora fuori dal thread principale.
final class Copier {
    let session: MTPSession
    private let lock = NSLock()
    private var _cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }

    var onProgress: (CopyProgress) -> Void = { _ in }
    /// Chiamata quando un nome esiste già: si ferma finché non arriva la scelta; nil = annulla tutto.
    var onConflict: (Conflict) -> ConflictChoice? = { _ in .skip }

    private(set) var progress = CopyProgress()
    private(set) var failures: [CopyFailure] = []
    private(set) var skipped = 0
    private(set) var resultURLs: [URL] = []
    private var lastReport = Date.distantPast

    init(session: MTPSession) { self.session = session }

    private func report(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastReport) > 0.1 else { return }
        lastReport = Date()
        onProgress(progress)
    }
    private func checkCancel() throws { if isCancelled { throw PhoneError.cancelled } }

    private func attempt(_ name: String, _ body: () throws -> Void) throws {
        do { try body() } catch let e as PhoneError where e.stopsEverything { throw e } catch {
            let ns = error as NSError
            if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC)
                || ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError {
                throw PhoneError.message("Non c'è abbastanza spazio sul Mac.")
            }
            failures.append(CopyFailure(name: name, reason: error.localizedDescription))
        }
    }
    private func ask(_ c: Conflict) throws -> ConflictChoice {
        try checkCancel()
        guard let choice = onConflict(c) else { cancel(); throw PhoneError.cancelled }
        try checkCancel()
        return choice
    }

    // MARK: Dal telefono al Mac

    private struct RemoteNode { var item: RemoteItem; var children: [RemoteNode] }

    private func scan(_ item: RemoteItem, depth: Int = 0) throws -> RemoteNode {
        try checkCancel()
        var node = RemoteNode(item: item, children: [])
        if item.isFolder, depth < 64 {
            for child in try session.list(storage: item.storage, folder: item.handle, partial: { _ in !self.isCancelled }) {
                node.children.append(try scan(child, depth: depth + 1))
            }
        } else {
            progress.filesTotal += 1
            progress.bytesTotal += item.size
        }
        report()
        return node
    }

    func copyToMac(_ items: [RemoteItem], into folder: URL) throws {
        let nodes = try items.map { try scan($0) }
        try checkSpace(on: folder)
        for n in nodes { try pull(n, into: folder, top: true) }
        report(force: true)
    }

    /// Per il trascinamento: Finder ha già scelto il nome esatto di destinazione.
    func copyToMac(_ item: RemoteItem, exactly url: URL) throws {
        let before = failures.count
        let node = try scan(item)
        try checkSpace(on: url.deletingLastPathComponent())
        try attempt(item.name) {
            if item.isFolder { try pullFolder(node, to: url) } else { try pullFile(item, to: url, replacing: true) }
        }
        report(force: true)
        if failures.count > before, let f = failures.last { throw PhoneError.message("\(f.name): \(f.reason)") }
    }

    private func checkSpace(on folder: URL) throws {
        progress.counting = false
        report(force: true)
        let v = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let free = max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? 0))
        if free > 0, progress.bytesTotal - progress.bytesDone > UInt64(free) {
            throw PhoneError.message("Non c'è abbastanza spazio sul Mac.")
        }
    }

    private func pull(_ node: RemoteNode, into folder: URL, top: Bool) throws {
        try checkCancel()
        let item = node.item
        var name = Names.forMac(item.name)
        var target = folder.appendingPathComponent(name, isDirectory: item.isFolder)
        var replacing = false
        let fm = FileManager.default
        var dir: ObjCBool = false
        if fm.fileExists(atPath: target.path, isDirectory: &dir) {
            switch try ask(Conflict(name: item.name, isFolder: item.isFolder && dir.boolValue,
                                    canReplace: item.isFolder == dir.boolValue, onPhone: false)) {
            case .skip:
                skip(node)
                return
            case .keepBoth:
                name = Names.unique(name, isFolder: item.isFolder) { fm.fileExists(atPath: folder.appendingPathComponent($0).path) }
                target = folder.appendingPathComponent(name, isDirectory: item.isFolder)
            case .replace:
                replacing = true
            }
        }
        try attempt(item.name) {
            if item.isFolder { try pullFolder(node, to: target) } else { try pullFile(item, to: target, replacing: replacing) }
            if top { resultURLs.append(target) }
        }
    }

    private func skip(_ node: RemoteNode) {
        if node.item.isFolder { node.children.forEach(skip) } else {
            skipped += 1
            progress.filesTotal -= 1
            progress.bytesTotal -= node.item.size
        }
    }

    private func pullFolder(_ node: RemoteNode, to url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for c in node.children { try pull(c, into: url, top: false) }
    }

    private func pullFile(_ item: RemoteItem, to url: URL, replacing: Bool) throws {
        progress.currentName = item.name
        report()
        let start = progress.bytesDone
        let fm = FileManager.default
        // Si scrive su un file provvisorio: quello definitivo compare solo quando è completo.
        let temp = url.deletingLastPathComponent().appendingPathComponent(".trasferimento-\(UUID().uuidString)")
        guard fm.createFile(atPath: temp.path, contents: nil) else {
            throw PhoneError.message("Non posso scrivere in questa cartella del Mac.")
        }
        do {
            let file = try FileHandle(forWritingTo: temp)
            defer { try? file.close() }
            try session.download(item, cancelled: { self.isCancelled }) { bytes in
                try file.write(contentsOf: bytes)
                self.progress.bytesDone += UInt64(bytes.count)
                self.report()
            }
            try file.close()
            if let d = item.date { try? fm.setAttributes([.modificationDate: d], ofItemAtPath: temp.path) }
            if replacing, fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: temp)
            } else {
                try fm.moveItem(at: temp, to: url)
            }
        } catch {
            try? fm.removeItem(at: temp)
            progress.bytesDone = start + item.size
            throw error
        }
        progress.bytesDone = start + item.size
        progress.filesDone += 1
        report()
    }

    // MARK: Dal Mac al telefono

    private struct LocalNode { var url: URL; var isFolder: Bool; var size: UInt64; var date: Date?; var children: [LocalNode] }

    private func scan(_ url: URL) throws -> LocalNode? {
        try checkCancel()
        if Names.isJunk(url.lastPathComponent) { return nil }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        var url = url
        url.removeAllCachedResourceValues()     // altrimenti macOS può ricordare una dimensione vecchia
        let v = try url.resourceValues(forKeys: keys)
        if v.isDirectory == true {
            let kids = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys))
            return LocalNode(url: url, isFolder: true, size: 0, date: nil,
                             children: try kids.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { try scan($0) })
        }
        guard v.isRegularFile == true else {
            failures.append(CopyFailure(name: url.lastPathComponent, reason: "I collegamenti non si possono copiare sul telefono."))
            return nil
        }
        progress.filesTotal += 1
        progress.bytesTotal += UInt64(v.fileSize ?? 0)
        report()
        return LocalNode(url: url, isFolder: false, size: UInt64(v.fileSize ?? 0), date: v.contentModificationDate, children: [])
    }

    func copyToPhone(_ urls: [URL], storage: UInt32, folder: UInt32) throws {
        var nodes: [LocalNode] = []
        for u in urls { try attempt(u.lastPathComponent) { if let n = try scan(u) { nodes.append(n) } } }
        progress.counting = false
        report(force: true)
        if let s = try session.storages().first(where: { $0.id == storage }) {
            if s.isReadOnly { throw PhoneError.message("Questa memoria del telefono è di sola lettura.") }
            if progress.bytesTotal > s.free { throw PhoneError.message("Non c'è abbastanza spazio sul telefono.") }
        }
        try push(nodes, storage: storage, folder: folder, existing: try session.list(storage: storage, folder: folder))
        report(force: true)
    }

    private func push(_ nodes: [LocalNode], storage: UInt32, folder: UInt32, existing: [RemoteItem]) throws {
        var here = Dictionary(existing.map { (Names.key($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        for node in nodes {
            try checkCancel()
            var name = Names.forPhone(node.url.lastPathComponent)
            var old = here[Names.key(name)]
            if let o = old {
                switch try ask(Conflict(name: name, isFolder: node.isFolder && o.isFolder,
                                        canReplace: node.isFolder == o.isFolder, onPhone: true)) {
                case .skip: skip(node); continue
                case .keepBoth:
                    name = Names.unique(name, isFolder: node.isFolder) { here[Names.key($0)] != nil }
                    old = nil
                case .replace: break
                }
            }
            try attempt(name) {
                let handle: UInt32
                if node.isFolder {
                    var inside: [RemoteItem] = []
                    if let old {
                        handle = old.handle
                        inside = try session.list(storage: storage, folder: handle)
                    } else {
                        handle = try session.createFolder(name, storage: storage, parent: folder)
                    }
                    try push(node.children, storage: storage, folder: handle, existing: inside)
                } else if let old {
                    handle = try replaceOnPhone(old, with: node, name: name, storage: storage, folder: folder,
                                                taken: { here[Names.key($0)] != nil })
                } else {
                    handle = try pushFile(node, name: name, storage: storage, folder: folder)
                }
                here[Names.key(name)] = RemoteItem(handle: handle, storage: storage, name: name,
                                                   isFolder: node.isFolder, size: node.size, date: node.date)
            }
        }
    }

    private func skip(_ node: LocalNode) {
        if node.isFolder { node.children.forEach(skip) } else {
            skipped += 1
            progress.filesTotal -= 1
            progress.bytesTotal -= node.size
        }
    }

    /// Il file vecchio viene messo da parte e tolto solo quando quello nuovo è arrivato intero.
    private func replaceOnPhone(_ old: RemoteItem, with node: LocalNode, name: String, storage: UInt32, folder: UInt32,
                                taken: (String) -> Bool) throws -> UInt32 {
        let aside = Names.unique("\(old.name).vecchio", isFolder: true, taken: taken)
        try session.rename(old.handle, to: aside)
        let h: UInt32
        do {
            h = try pushFile(node, name: name, storage: storage, folder: folder)
        } catch {
            if !session.isBroken { try? session.rename(old.handle, to: old.name) }
            throw error
        }
        do { try session.delete(old.handle) } catch {
            failures.append(CopyFailure(name: aside, reason: "Il file nuovo è a posto, ma quello vecchio è rimasto sul telefono."))
        }
        return h
    }

    private func pushFile(_ node: LocalNode, name: String, storage: UInt32, folder: UInt32) throws -> UInt32 {
        progress.currentName = node.url.lastPathComponent
        report()
        let start = progress.bytesDone
        defer { progress.bytesDone = start + node.size }
        let file = try FileHandle(forReadingFrom: node.url)
        defer { try? file.close() }
        let h = try session.upload(name: name, size: node.size, date: node.date, storage: storage, parent: folder,
                                   cancelled: { self.isCancelled }) { p, n in
            let got = Darwin.read(file.fileDescriptor, p, n)
            if got < 0 { throw PhoneError.message("Non riesco a leggere il file sul Mac.") }
            self.progress.bytesDone += UInt64(got)
            self.report()
            return got
        }
        progress.filesDone += 1
        report()
        return h
    }
}

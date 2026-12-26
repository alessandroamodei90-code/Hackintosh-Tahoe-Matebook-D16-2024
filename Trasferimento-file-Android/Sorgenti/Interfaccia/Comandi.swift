import AppIntents
import AppKit

// Azioni per Comandi Rapidi, Siri e Spotlight. Non sovrascrivono e non eliminano mai nulla.

struct ErroreTelefono: Error, CustomLocalizedStringResourceConvertible {
    let testo: String
    var localizedStringResource: LocalizedStringResource { "\(testo)" }
}

enum CartellaTelefono: String, AppEnum {
    case download = "Download", immagini = "Pictures", documenti = "Documents", musica = "Music", filmati = "Movies"
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cartella del telefono"
    static let caseDisplayRepresentations: [CartellaTelefono: DisplayRepresentation] = [
        .download: "Download", .immagini: "Immagini", .documenti: "Documenti", .musica: "Musica", .filmati: "Filmati",
    ]
}

extension PhoneModel {
    private var problema: String {
        switch state {
        case .none: "Nessun telefono collegato."
        case .needsMode: "Sul telefono scegli “Trasferimento file” nelle opzioni USB."
        case .connecting: "Il telefono non ha ancora risposto."
        case .locked: "Sblocca il telefono e riprova."
        case .busy(let o): "Il telefono è occupato da \(Self.friendlyOwner(o))."
        case .failed(let m): m
        case .ready: ""
        }
    }

    /// Aspetta che il telefono sia pronto: 3 secondi se non c'è, 15 se si sta collegando.
    @MainActor func pronto() async throws -> MTPSession {
        for i in 0..<150 where state != .ready {
            if i >= 30, state != .connecting { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard state == .ready, let session else { throw ErroreTelefono(testo: problema) }
        return session
    }
}

/// Lavoro con il telefono fuori dal thread principale.
private func fuori<T>(_ body: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { c in
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result(catching: body)
            c.resume(with: r.mapError { ErroreTelefono(testo: $0.localizedDescription) })
        }
    }
}

/// Aspetta la fine della copia e restituisce quanti file sono arrivati. I file non copiati sono un errore.
@MainActor private func esito(_ job: TransferJob) async throws -> Int {
    while job.isActive { try await Task.sleep(for: .milliseconds(100)) }
    guard job.state == .done, job.failures.isEmpty else { throw ErroreTelefono(testo: job.detail) }
    return job.progress.filesDone
}

@MainActor func copiaSulTelefono(_ urls: [URL], _ cartella: CartellaTelefono, _ m: PhoneModel) async throws -> Int {
    let s = try await m.pronto()
    guard let storage = m.storages.first else { throw ErroreTelefono(testo: "Memoria del telefono non disponibile.") }
    guard !storage.isReadOnly else { throw ErroreTelefono(testo: "La memoria del telefono è di sola lettura.") }
    let folder = try await fuori { () -> UInt32 in
        let nome = cartella.rawValue
        if let f = try s.list(storage: storage.id, folder: MTPSession.root).first(where: { $0.isFolder && Names.key($0.name) == Names.key(nome) }) { return f.handle }
        return try s.createFolder(nome, storage: storage.id, parent: MTPSession.root)
    }
    return try await esito(m.transfers.toPhone(s, urls, storage: storage.id, folder: folder, place: cartella.rawValue, conflicts: .keepBoth))
}

/// Foto e video della fotocamera modificati negli ultimi giorni. Quelli già presenti sul Mac vengono saltati.
@MainActor func copiaFotoRecenti(giorni: Int, in cartella: URL, _ m: PhoneModel) async throws -> Int {
    let s = try await m.pronto()
    guard let storage = m.storages.first else { throw ErroreTelefono(testo: "Memoria del telefono non disponibile.") }
    let limite = Date().addingTimeInterval(-Double(giorni) * 86400)
    let foto = try await fuori { () -> [RemoteItem] in
        guard let dcim = try s.list(storage: storage.id, folder: MTPSession.root).first(where: { $0.isFolder && $0.name == "DCIM" }) else { return [] }
        return try s.list(storage: storage.id, folder: dcim.handle).filter { $0.isFolder && !$0.name.hasPrefix(".") }
            .flatMap { try s.list(storage: storage.id, folder: $0.handle) }
            .filter { !$0.isFolder && !$0.name.hasPrefix(".") && ($0.date ?? .distantPast) >= limite }
    }
    guard !foto.isEmpty else { return 0 }
    try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
    return try await esito(m.transfers.toMac(s, foto, into: cartella, conflicts: .skip))
}

struct StatoTelefono: AppIntent {
    static let title: LocalizedStringResource = "Stato del telefono"
    static let description = IntentDescription("Dice quale telefono Android è collegato e quanto spazio libero ha.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let m = AppDelegate.model
        _ = try await m.pronto()
        let t = "\(m.phoneName): " + m.storages.map { "\($0.title), \(Format.size($0.free)) liberi" }.joined(separator: "; ")
        return .result(value: t, dialog: "\(t)")
    }
}

struct CopiaSulTelefono: AppIntent {
    static let title: LocalizedStringResource = "Copia sul telefono"
    static let description = IntentDescription("Copia file dal Mac a una cartella del telefono Android. Se un nome esiste già, tiene entrambi i file.")
    static let openAppWhenRun = true

    @Parameter(title: "File") var file: [IntentFile]
    @Parameter(title: "Cartella", default: .download) var cartella: CartellaTelefono
    static var parameterSummary: some ParameterSummary { Summary("Copia \(\.$file) in \(\.$cartella) sul telefono") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        // I contenuti senza un file sul disco passano da una cartella provvisoria, tolta alla fine.
        let fm = FileManager.default
        let provvisoria = fm.temporaryDirectory.appendingPathComponent("comando-" + UUID().uuidString)
        defer { try? fm.removeItem(at: provvisoria) }
        var urls: [URL] = [], aperti: [URL] = []
        defer { aperti.forEach { $0.stopAccessingSecurityScopedResource() } }
        for (i, f) in file.enumerated() {
            if let u = f.fileURL {
                if u.startAccessingSecurityScopedResource() { aperti.append(u) }
                urls.append(u)
            } else {
                let d = provvisoria.appendingPathComponent("\(i)")
                try fm.createDirectory(at: d, withIntermediateDirectories: true)
                let u = d.appendingPathComponent(Names.forMac(f.filename))
                try f.data.write(to: u)
                urls.append(u)
            }
        }
        guard !urls.isEmpty else { throw ErroreTelefono(testo: "Nessun file da copiare.") }
        let n = try await copiaSulTelefono(urls, cartella, AppDelegate.model)
        return .result(value: n, dialog: "\(n == 1 ? "1 file copiato" : "\(n) file copiati") sul telefono.")
    }
}

struct CopiaFotoRecenti: AppIntent {
    static let title: LocalizedStringResource = "Copia foto recenti sul Mac"
    static let description = IntentDescription("Copia le foto e i video recenti della fotocamera in Download, cartella “Foto dal telefono”. Salta quelli già copiati.")
    static let openAppWhenRun = true

    @Parameter(title: "Giorni", default: 7, inclusiveRange: (1, 365)) var giorni: Int
    static var parameterSummary: some ParameterSummary { Summary("Copia sul Mac le foto degli ultimi \(\.$giorni) giorni") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard (1...365).contains(giorni) else { throw ErroreTelefono(testo: "I giorni devono essere tra 1 e 365.") }
        let base = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        let n = try await copiaFotoRecenti(giorni: giorni, in: base.appendingPathComponent("Foto dal telefono"), AppDelegate.model)
        return .result(value: n, dialog: "\(n == 0 ? "Nessuna foto nuova da copiare." : n == 1 ? "1 elemento copiato in Download." : "\(n) elementi copiati in Download.")")
    }
}

struct ComandiTelefono: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CopiaFotoRecenti(), phrases: ["Copia le foto recenti con \(.applicationName)"],
                    shortTitle: "Copia foto recenti", systemImageName: "photo.on.rectangle.angled")
        AppShortcut(intent: StatoTelefono(), phrases: ["Stato del telefono con \(.applicationName)"],
                    shortTitle: "Stato del telefono", systemImageName: "smartphone")
    }
}

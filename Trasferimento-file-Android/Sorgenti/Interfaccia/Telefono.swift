import AppKit
import SwiftUI

struct Place: Equatable {
    var name: String
    var handle: UInt32
}

struct Location: Equatable {
    var storage: UInt32
    var path: [Place]               // vuoto = livello più alto della memoria
    var folder: UInt32 { path.last?.handle ?? MTPSession.root }
}

struct Shortcut: Identifiable, Hashable {
    var title: String
    var icon: String
    var item: RemoteItem
    var id: UInt32 { item.handle }
}

enum SortKey: String { case name, date, size, kind }
enum ViewMode: String { case list, icons }

/// Stato del telefono e della cartella mostrata. Si usa solo dal thread principale.
final class PhoneModel: ObservableObject {
    enum State: Equatable {
        case none
        case needsMode                      // collegato, ma offre solo la ricarica
        case connecting
        case locked                         // risponde, ma non mostra le memorie
        case busy(owner: String)
        case failed(String)
        case ready
    }
    struct Notice: Identifiable { let id = UUID(); var title: String; var text: String }

    @Published private(set) var state: State = .none
    @Published private(set) var phoneName = ""
    @Published private(set) var storages: [RemoteStorage] = []
    @Published private(set) var shortcuts: [Shortcut] = []
    @Published private(set) var location: Location?
    @Published private(set) var items: [RemoteItem] = [] { didSet { sorted = nil } }
    @Published private(set) var isLoading = false
    @Published var selection: Set<UInt32> = []
    @Published var filter = "" { didSet { sorted = nil } }
    @Published var sortKey: SortKey = .name { didSet { sorted = nil } }
    @Published var ascending = true { didSet { sorted = nil } }
    @Published var showHidden = UserDefaults.standard.bool(forKey: "mostraNascosti") {
        didSet { sorted = nil; UserDefaults.standard.set(showHidden, forKey: "mostraNascosti") }
    }
    @Published var viewMode = ViewMode(rawValue: UserDefaults.standard.string(forKey: "vista") ?? "") ?? .list {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "vista") }
    }
    @Published var notice: Notice?
    @Published var renaming: RemoteItem?
    @Published var creatingFolder = false
    @Published var deleting: [RemoteItem] = []

    let transfers = TransferCenter()
    private(set) var session: MTPSession?
    private var phone: USBPhone?
    private var back: [Location] = [], forward: [Location] = []
    private var restore: (storage: UInt32, names: [String])?
    private let control = DispatchQueue(label: "trasferimento.collegamento")
    private let browsing = DispatchQueue(label: "trasferimento.sfoglia", qos: .userInitiated)
    private let ticket = Ticket()
    private var pendingRefresh: DispatchWorkItem?
    private var retry: Timer?
    private var replugged: Set<String> = []     // telefoni già ripristinati dopo un blocco

    /// Numero dell'ultima richiesta di elenco: le precedenti si fermano da sole.
    private final class Ticket {
        private let lock = NSLock(); private var n = 0
        func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
        func isCurrent(_ k: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return k == n }
    }

    private static weak var watcher: PhoneModel?

    init() {
        transfers.onFinish = { [weak self] job in self?.transferFinished(job) }
    }

    func start() {
        Self.watcher = self
        ausb_watch { PhoneModel.watcher?.usbChanged() }
        usbChanged()
    }

    #if DEMO
    func startDemo(_ transport: Transport, name: String) {
        phoneName = name
        connect(name: name) { transport }
    }
    func show(_ s: State, name: String) { phoneName = name; state = s }
    #endif

    // MARK: Collegamento

    private func usbChanged() {
        pendingRefresh?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.rescan() }
        pendingRefresh = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func rescan() {
        let phones = USBPhone.scan()
        if let phone, session != nil || state == .connecting, phones.contains(where: { $0.interfaceID == phone.interfaceID }) { return }
        if session != nil { drop() }
        guard let next = phones.first else {
            phone = nil; phoneName = ""; state = .none; stopRetry()
            return
        }
        phone = next
        phoneName = next.name
        guard next.offersFiles else { state = .needsMode; return }
        connect(name: next.name) { try USBTransport(next) }
    }

    func tryAgain() { phone = nil; session = nil; rescan() }

    private func connect(name: String, _ transport: @escaping () throws -> Transport) {
        if case .busy = state {} else { state = .connecting }
        let target = phone
        control.async { [weak self] in
            let result = Result { () -> (MTPSession, [RemoteStorage]) in
                let s = MTPSession(transport: try transport())
                do {
                    try s.open()
                    guard s.info.isAndroid else {
                        throw PhoneError.message("Questo dispositivo sembra una fotocamera o un lettore, non un telefono Android.")
                    }
                    return (s, try s.storages())
                } catch { s.close(); throw error }
            }
            DispatchQueue.main.async { self?.connected(result, to: target) }
        }
    }

    private func connected(_ result: Result<(MTPSession, [RemoteStorage]), Error>, to target: USBPhone?) {
        guard phone == target else {        // nel frattempo il telefono è cambiato
            if case .success(let (s, _)) = result { control.async { s.close() } }
            rescan()
            return
        }
        switch result {
        case .success(let (s, storages)):
            session = s
            if !s.info.model.isEmpty { phoneName = s.info.model }
            if let target { replugged.remove(target.name) }
            storagesArrived(storages)
        case .failure(PhoneError.busy(let owner)):
            state = .busy(owner: owner)
            retryLater { $0.tryAgain() }
        case .failure(PhoneError.disconnected):
            state = .connecting
            phone = nil
            retryLater(1) { $0.rescan() }
        case .failure(let error):
            var explained = false           // errore già chiaro, che un ripristino non risolverebbe
            if case PhoneError.message = error { explained = true }
            if let target, !explained, !replugged.contains(target.name) {
                // Dialogo bloccato: si ripristina il collegamento una volta, come staccando il cavo.
                replugged.insert(target.name)
                phone = nil
                control.async { _ = ausb_replug(target.deviceID) }
                retryLater(4) { $0.rescan() }
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func storagesArrived(_ list: [RemoteStorage]) {
        storages = list.sorted { !$0.isRemovable && $1.isRemovable }
        guard let first = storages.first else {
            state = .locked
            retryLater(2) { $0.pollLocked() }
            return
        }
        stopRetry()
        state = .ready
        back = []; forward = []
        if let r = restore, storages.contains(where: { $0.id == r.storage }) { reopen(r.storage, r.names) } else {
            load(Location(storage: first.id, path: []))
        }
        restore = nil
        loadShortcuts(first.id)
    }

    private func pollLocked() {
        guard let s = session, state == .locked else { return }
        control.async { [weak self] in
            let r = Result { try s.storages() }
            DispatchQueue.main.async {
                guard let self, self.session === s, self.state == .locked else { return }
                switch r {
                case .success(let l): self.storagesArrived(l)
                case .failure: self.reconnect()
                }
            }
        }
    }

    private func retryLater(_ seconds: Double = 3, _ body: @escaping (PhoneModel) -> Void) {
        stopRetry()
        retry = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in if let self { body(self) } }
    }
    private func stopRetry() { retry?.invalidate(); retry = nil }

    /// Dimentica il telefono corrente, ricordando dove si era per tornarci.
    private func drop() {
        if let l = location { restore = (l.storage, l.path.map(\.name)) }
        _ = ticket.next()
        transfers.cancelAll()
        let old = session
        control.async { old?.close() }
        session = nil; phone = nil
        storages = []; shortcuts = []; items = []; selection = []; location = nil
        isLoading = false; renaming = nil; creatingFolder = false; deleting = []
        stopRetry()
    }

    /// Il dialogo si è interrotto: ricomincia da capo.
    private func reconnect() {
        let old = phone
        drop()
        state = .connecting
        if let old { control.async { _ = ausb_replug(old.deviceID) } }
        retryLater(4) { $0.rescan() }
    }

    func shutdown() { transfers.cancelAll(); transfers.waitUntilIdle(); session?.close() }

    /// App che occupano spesso il telefono e che possiamo chiudere su richiesta dell'utente.
    static func friendlyOwner(_ owner: String) -> String {
        if owner.contains("Android File Transfer") { return "l'app di Google Android File Transfer" }
        if owner.contains("ptpcamera") { return "il servizio foto di macOS" }
        let name = owner.components(separatedBy: ", ").dropFirst().joined(separator: ", ")
        return name.isEmpty ? "un'altra app" : name
    }

    func freePhone(owner: String) {
        let viewers = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.android.mtpviewer")
        if owner.contains("ptpcamera") {
            let digits = owner.drop { !$0.isNumber }.prefix { $0.isNumber }
            if let pid = pid_t(digits), pid > 1 { kill(pid, SIGTERM) }
        } else if owner.contains("Android File Transfer") || owner.isEmpty {
            viewers.forEach { $0.terminate() }
        }
        retryLater(0.5) { $0.tryAgain() }
    }

    // MARK: Sfogliare

    var currentStorage: RemoteStorage? { storages.first { $0.id == location?.storage } }
    var canEdit: Bool { state == .ready && currentStorage?.isReadOnly == false }
    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }
    var selectedItems: [RemoteItem] { visibleItems.filter { selection.contains($0.handle) } }

    /// Elenco filtrato e ordinato, ricalcolato solo quando cambia qualcosa.
    var visibleItems: [RemoteItem] {
        if let sorted { return sorted }
        let list = items.filter {
            (showHidden || !$0.name.hasPrefix(".")) && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter))
        }
        func byName(_ a: RemoteItem, _ b: RemoteItem) -> ComparisonResult { a.name.localizedStandardCompare(b.name) }
        let result = list.sorted { a, b in
            var r: ComparisonResult
            switch sortKey {
            case .name: r = byName(a, b)
            case .date:
                let x = a.date ?? .distantPast, y = b.date ?? .distantPast
                r = x == y ? .orderedSame : x < y ? .orderedAscending : .orderedDescending
            case .size: r = a.size == b.size ? .orderedSame : a.size < b.size ? .orderedAscending : .orderedDescending
            case .kind: r = Format.kind(a).localizedStandardCompare(Format.kind(b))
            }
            if r == .orderedSame { return byName(a, b) == .orderedAscending }
            return (r == .orderedAscending) == ascending
        }
        sorted = result
        return result
    }
    private var sorted: [RemoteItem]?

    func open(_ l: Location) {
        guard l != location else { return }
        if let location { back.append(location) }
        forward = []
        load(l)
    }
    func open(_ item: RemoteItem) {
        guard item.isFolder, var l = location else { return }
        l.path.append(Place(name: item.name, handle: item.handle))
        open(l)
    }
    func goBack() { if let l = back.popLast() { if let location { forward.append(location) }; load(l) } }
    func goForward() { if let l = forward.popLast() { if let location { back.append(location) }; load(l) } }
    func goUp() { if var l = location, !l.path.isEmpty { l.path.removeLast(); open(l) } }

    private func load(_ l: Location) {
        if l != location { items = []; selection = []; filter = "" }
        location = l
        reload()
    }

    func reload() {
        guard let s = session, let l = location else { return }
        let n = ticket.next()
        let quiet = !items.isEmpty          // aggiornando, non si svuota ciò che si vede già
        isLoading = true
        browsing.async { [weak self] in
            guard let self, self.ticket.isCurrent(n) else { return }
            let r = Result {
                try s.list(storage: l.storage, folder: l.folder) { some in
                    if !quiet { DispatchQueue.main.async { if self.ticket.isCurrent(n) { self.items = some } } }
                    return self.ticket.isCurrent(n)
                }
            }
            let space = try? s.storages()
            DispatchQueue.main.async {
                guard self.ticket.isCurrent(n) else { return }
                self.isLoading = false
                switch r {
                case .success(let list):
                    self.items = list
                    self.selection.formIntersection(list.map(\.handle))
                    if let space, !space.isEmpty { self.storages = space.sorted { !$0.isRemovable && $1.isRemovable } }
                case .failure(let e): self.failed("Non riesco a leggere la cartella", e)
                }
            }
        }
    }

    private func reopen(_ storage: UInt32, _ names: [String]) {
        guard let s = session else { return }
        isLoading = true
        browsing.async { [weak self] in
            var l = Location(storage: storage, path: [])
            for n in names {
                guard let f = try? s.list(storage: storage, folder: l.folder).first(where: { $0.isFolder && $0.name == n }) else { break }
                l.path.append(Place(name: n, handle: f.handle))
            }
            DispatchQueue.main.async { if let self, self.session === s { self.load(l) } }
        }
    }

    private func loadShortcuts(_ storage: UInt32) {
        guard let s = session else { return }
        let known = [("DCIM", "Fotocamera", "camera"), ("Pictures", "Immagini", "photo"), ("Movies", "Filmati", "film"),
                     ("Music", "Musica", "music.note"), ("Documents", "Documenti", "doc"), ("Download", "Download", "arrow.down.circle")]
        browsing.async { [weak self] in
            guard let list = try? s.list(storage: storage, folder: MTPSession.root) else { return }
            let found = known.compactMap { k in
                list.first { $0.isFolder && $0.name == k.0 }.map { Shortcut(title: k.1, icon: k.2, item: $0) }
            }
            DispatchQueue.main.async { if let self, self.session === s { self.shortcuts = found } }
        }
    }

    // MARK: Modificare

    private func failed(_ title: String, _ error: Error) {
        if session?.isBroken == true {
            reconnect()
            return
        }
        if error as? PhoneError != .cancelled { notice = Notice(title: title, text: error.localizedDescription) }
    }

    private func edit(_ title: String, _ body: @escaping (MTPSession) throws -> Void) {
        guard let s = session else { return }
        isLoading = true
        browsing.async { [weak self] in
            let r = Result { try body(s) }
            DispatchQueue.main.async {
                guard let self, self.session === s else { return }
                if case .failure(let e) = r { self.failed(title, e) }
                if self.session === s { self.reload() }
            }
        }
    }

    private func nameIsFree(_ name: String, except: UInt32? = nil) -> Bool {
        if items.contains(where: { Names.key($0.name) == Names.key(name) && $0.handle != except }) {
            notice = Notice(title: "Il nome “\(name)” è già in uso", text: "Scegli un nome diverso.")
            return false
        }
        return true
    }

    func createFolder(_ raw: String) {
        guard let l = location, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let name = Names.forPhone(raw.trimmingCharacters(in: .whitespaces))
        guard nameIsFree(name) else { return }
        edit("Non riesco a creare la cartella") { _ = try $0.createFolder(name, storage: l.storage, parent: l.folder) }
    }

    func rename(_ item: RemoteItem, to raw: String) {
        let name = Names.forPhone(raw.trimmingCharacters(in: .whitespaces))
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty, name != item.name, nameIsFree(name, except: item.handle) else { return }
        edit("Non riesco a rinominare “\(item.name)”") { try $0.rename(item.handle, to: name) }
    }

    func delete(_ list: [RemoteItem]) {
        edit("Non riesco a eliminare tutto") { s in for i in list { try s.delete(i.handle) } }
    }

    // MARK: Copiare

    func upload(_ urls: [URL], to folder: RemoteItem? = nil) {
        guard let s = session, let l = location, canEdit, !urls.isEmpty else { return }
        transfers.toPhone(s, urls, storage: l.storage, folder: folder?.handle ?? l.folder, place: folder?.name ?? placeName)
    }

    func download(_ list: [RemoteItem], into url: URL) {
        guard let s = session, !list.isEmpty else { return }
        transfers.toMac(s, list, into: url)
    }

    var placeName: String { location?.path.last?.name ?? currentStorage?.title ?? phoneName }

    func chooseAndUpload() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.allowsMultipleSelection = true
        p.prompt = "Copia"; p.message = "Scegli cosa copiare in “\(placeName)” sul telefono."
        if p.runModal() == .OK { upload(p.urls) }
    }

    func chooseAndDownload(_ list: [RemoteItem]) {
        guard !list.isEmpty else { return }
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = "Copia qui"
        p.message = list.count == 1 ? "Scegli dove copiare “\(list[0].name)”." : "Scegli dove copiare \(list.count) elementi."
        if p.runModal() == .OK, let u = p.url { download(list, into: u) }
    }

    private func transferFinished(_ job: TransferJob) {
        guard let s = session, s === job.session else { return }
        if s.isBroken { reconnect(); return }
        if job.direction == .toPhone { reload() }
    }
}

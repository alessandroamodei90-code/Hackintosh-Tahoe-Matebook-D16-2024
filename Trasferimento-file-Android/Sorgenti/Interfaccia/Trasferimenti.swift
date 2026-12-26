import AppKit
import SwiftUI

final class TransferJob: ObservableObject, Identifiable {
    enum Direction { case toMac, toPhone }
    enum State: Equatable { case waiting, running, done, cancelled, failed(String) }

    let id = UUID()
    let direction: Direction
    let title: String
    let session: MTPSession
    let copier: Copier
    @Published var state: State = .waiting
    @Published var progress = CopyProgress()
    @Published var speed: Double = 0
    @Published var failures: [CopyFailure] = []
    @Published var skipped = 0
    var results: [URL] = []
    fileprivate var samples: [(t: Date, b: UInt64)] = []
    fileprivate var rememberedFile: ConflictChoice?
    fileprivate var rememberedFolder: ConflictChoice?

    init(_ direction: Direction, _ title: String, _ session: MTPSession) {
        self.direction = direction; self.title = title; self.session = session
        copier = Copier(session: session)
    }

    var isActive: Bool { state == .waiting || state == .running }

    fileprivate func update(_ p: CopyProgress) {
        progress = p
        guard !p.counting else { return }
        let now = Date()
        samples.append((now, p.bytesDone))
        samples.removeAll { now.timeIntervalSince($0.t) > 3 }
        if let f = samples.first, now.timeIntervalSince(f.t) > 0.5, p.bytesDone >= f.b {
            speed = Double(p.bytesDone - f.b) / now.timeIntervalSince(f.t)
        }
    }

    var fraction: Double? {
        guard state == .running, !progress.counting else { return nil }
        if progress.bytesTotal > 0 { return min(1, Double(progress.bytesDone) / Double(progress.bytesTotal)) }
        return progress.filesTotal > 0 ? Double(progress.filesDone) / Double(progress.filesTotal) : 1
    }

    var detail: String {
        let count = progress.filesDone == 1 ? "1 file copiato" : "\(progress.filesDone) file copiati"
        switch state {
        case .waiting: return "In attesa"
        case .running:
            if progress.counting { return "Conto i file… \(progress.filesTotal)" }
            var parts = ["\(Format.size(progress.bytesDone)) di \(Format.size(progress.bytesTotal))"]
            if progress.filesTotal > 1 { parts.insert("\(min(progress.filesDone + 1, progress.filesTotal)) di \(progress.filesTotal) file", at: 0) }
            if speed > 0 {
                parts.append("\(Format.size(UInt64(speed)))/s")
                let left = Double(progress.bytesTotal - min(progress.bytesDone, progress.bytesTotal)) / speed
                if left > 1 { parts.append(Format.duration(left)) }
            }
            return parts.joined(separator: " · ")
        case .done:
            var parts = [count]
            if skipped > 0 { parts.append(skipped == 1 ? "1 saltato" : "\(skipped) saltati") }
            if !failures.isEmpty { parts.append(failures.count == 1 ? "1 non copiato" : "\(failures.count) non copiati") }
            return parts.joined(separator: " · ")
        case .cancelled: return "Annullato · \(count)"
        case .failed(let m): return "\(m) \(count)."
        }
    }
}

/// Coda delle copie: una alla volta, perché il telefono ne gestisce una sola.
final class TransferCenter: ObservableObject {
    struct Question: Identifiable {
        let id = UUID()
        var conflict: Conflict
        var answer: (ConflictChoice?, Bool) -> Void     // nil = annulla; Bool = vale per tutti
    }

    @Published private(set) var jobs: [TransferJob] = []
    @Published var question: Question?
    var onFinish: (TransferJob) -> Void = { _ in }
    private let queue = DispatchQueue(label: "trasferimento.copie", qos: .userInitiated)

    var isActive: Bool { jobs.contains(where: \.isActive) }

    /// `conflicts`: risposta ai nomi già esistenti decisa in partenza, senza chiedere nulla.
    @discardableResult
    func toMac(_ s: MTPSession, _ items: [RemoteItem], into folder: URL, conflicts: ConflictChoice? = nil) -> TransferJob {
        let what = items.count == 1 ? "“\(items[0].name)”" : "\(items.count) elementi"
        return run(TransferJob(.toMac, "Copia di \(what) in “\(FileManager.default.displayName(atPath: folder.path))”", s), conflicts) {
            try $0.copier.copyToMac(items, into: folder)
        }
    }

    @discardableResult
    func toPhone(_ s: MTPSession, _ urls: [URL], storage: UInt32, folder: UInt32, place: String, conflicts: ConflictChoice? = nil) -> TransferJob {
        let what = urls.count == 1 ? "“\(FileManager.default.displayName(atPath: urls[0].path))”" : "\(urls.count) elementi"
        return run(TransferJob(.toPhone, "Copia di \(what) in “\(place)” sul telefono", s), conflicts) {
            try $0.copier.copyToPhone(urls, storage: storage, folder: folder)
        }
    }

    /// Copie chieste da Finder durante un trascinamento: arrivano una alla volta e formano un'unica voce.
    func dragged(_ s: MTPSession, _ batch: DragBatch) {
        let what = batch.expected == 1 ? "“\(batch.firstName)”" : "\(batch.expected) elementi"
        run(TransferJob(.toMac, "Copia di \(what) sul Mac", s)) { job in
            var stop: Error?
            while let next = batch.next() {
                if stop == nil, job.copier.isCancelled { stop = PhoneError.cancelled }
                if let stop { next.done(stop); continue }
                do {
                    try job.copier.copyToMac(next.item, exactly: next.url)
                    DispatchQueue.main.async { job.results.append(next.url) }
                    next.done(nil)
                } catch {
                    next.done(error)
                    if (error as? PhoneError)?.stopsEverything == true || job.session.isBroken { stop = error }
                }
            }
            if let stop { throw stop }
        }
    }

    @discardableResult
    private func run(_ job: TransferJob, _ conflicts: ConflictChoice? = nil, _ body: @escaping (TransferJob) throws -> Void) -> TransferJob {
        job.rememberedFile = conflicts; job.rememberedFolder = conflicts
        jobs.removeAll { $0.state == .done && $0.failures.isEmpty || $0.state == .cancelled }
        jobs.append(job)
        job.copier.onProgress = { p in DispatchQueue.main.async { job.update(p) } }
        job.copier.onConflict = { [weak self, weak job] c in
            guard let self, let job else { return nil }
            return self.ask(c, job)
        }
        queue.async {
            let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Copia con il telefono")
            defer { ProcessInfo.processInfo.endActivity(awake) }
            DispatchQueue.main.async { job.state = .running; self.objectWillChange.send() }
            let r = Result {
                if job.copier.isCancelled { throw PhoneError.cancelled }
                try body(job)
            }
            let failures = job.copier.failures, skipped = job.copier.skipped, urls = job.copier.resultURLs
            DispatchQueue.main.async {
                job.failures = failures
                job.skipped = skipped
                if !urls.isEmpty { job.results = urls }
                switch r {
                case .success: job.state = .done
                case .failure(PhoneError.cancelled): job.state = .cancelled
                case .failure(let e): job.state = .failed(e.localizedDescription)
                }
                self.objectWillChange.send()
                self.onFinish(job)
            }
        }
        return job
    }

    private func ask(_ c: Conflict, _ job: TransferJob) -> ConflictChoice? {
        if let r = c.isFolder ? job.rememberedFolder : job.rememberedFile, r != .replace || c.canReplace { return r }
        let wait = DispatchSemaphore(value: 0)
        var choice: ConflictChoice?
        DispatchQueue.main.async {
            if job.copier.isCancelled { wait.signal(); return }
            self.question = Question(conflict: c) { picked, all in
                self.question = nil
                choice = picked
                if all { if c.isFolder { job.rememberedFolder = picked } else { job.rememberedFile = picked } }
                wait.signal()
            }
        }
        wait.wait()
        return choice
    }

    func cancel(_ job: TransferJob) {
        job.copier.cancel()
        if job.state == .running { question?.answer(nil, false) }
    }
    /// All'uscita: lascia il tempo di togliere i file provvisori.
    func waitUntilIdle() {
        let idle = DispatchSemaphore(value: 0)
        queue.async { idle.signal() }
        _ = idle.wait(timeout: .now() + 3)
    }
    func cancelAll() { jobs.filter(\.isActive).forEach(cancel) }
    func dismiss(_ job: TransferJob) { jobs.removeAll { $0.id == job.id } }
}

/// Raccoglie i file che Finder chiede durante un singolo trascinamento.
final class DragBatch {
    struct Entry { var item: RemoteItem; var url: URL; var done: (Error?) -> Void }
    let expected: Int
    let firstName: String
    private var entries: [Entry] = []
    private var taken = 0
    private var started = false, closed = false
    private let lock = NSCondition()

    init(expected: Int, firstName: String) { self.expected = expected; self.firstName = firstName }

    /// Restituisce nil se il gruppo è già chiuso, altrimenti se è il primo elemento.
    func add(_ e: Entry) -> Bool? {
        lock.lock(); defer { lock.unlock() }
        if closed { return nil }
        entries.append(e)
        lock.signal()
        defer { started = true }
        return !started
    }

    /// Aspetta il prossimo elemento; nil quando sono arrivati tutti o Finder non ne chiede altri.
    func next() -> Entry? {
        lock.lock(); defer { lock.unlock() }
        let limit = Date().addingTimeInterval(5)
        while entries.isEmpty, taken < expected { if !lock.wait(until: limit) { break } }
        if entries.isEmpty { closed = true; return nil }
        taken += 1
        return entries.removeFirst()
    }
}

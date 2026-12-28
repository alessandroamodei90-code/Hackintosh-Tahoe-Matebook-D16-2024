import SwiftUI

enum Fmt {
    static let it = Locale(identifier: "it_IT")
    static func n(_ v: Double, _ d: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(d)).locale(it)) }
    static func pct(_ v: Double) -> String { n(v) + "%" }
    static func temp(_ v: Double) -> String { n(v) + " °C" }
    static func watt(_ v: Double) -> String { n(v, 1) + " W" }
    static func ghz(_ v: Double) -> String { n(v, 2) + " GHz" }
    static func gb(_ v: Double) -> String { n(v / 1_073_741_824, 1) + " GB" }      // RAM: base 1024
    static func disk(_ v: Double) -> String { n(v / 1e9) + " GB" }
    static func rate(_ v: Double) -> String {
        v >= 1e9 ? n(v / 1e9, 1) + " GB/s" : v >= 1e6 ? n(v / 1e6, 1) + " MB/s" : n(v / 1e3) + " KB/s"
    }
    static func duration(_ t: TimeInterval) -> String {
        let m = Int(t) / 60, d = m / 1440, h = m / 60 % 24
        return d > 0 ? "\(d) g \(h) h" : h > 0 ? "\(h) h \(m % 60) min" : "\(m) min"
    }
}

enum Metric: String, CaseIterable, Identifiable, Sendable {
    case cpu, cpuGHzP, cpuGHzE, cpuGHz, cpuGHzMax, cpuTemp, cpuWatt, cpuVolt, gpu, gpuMHz, gpuWatt, mem, rx, tx, rssi, diskRead, diskWrite, ssdTemp, battery
    var id: String { rawValue }
    var name: String {
        switch self {
        case .cpu: "Uso CPU"; case .cpuGHzP: "Frequenza core P"; case .cpuGHzE: "Frequenza core E"; case .cpuGHz: "Frequenza media CPU"; case .cpuGHzMax: "Frequenza core più veloce"; case .cpuTemp: "Temperatura CPU"; case .cpuWatt: "Potenza CPU"; case .cpuVolt: "Tensione CPU"
        case .gpu: "Uso GPU"; case .gpuMHz: "Frequenza GPU"; case .gpuWatt: "Potenza GPU"; case .mem: "Uso memoria"
        case .rx: "Download"; case .tx: "Upload"; case .rssi: "Segnale Wi-Fi"
        case .diskRead: "Lettura disco"; case .diskWrite: "Scrittura disco"; case .ssdTemp: "Temperatura SSD"; case .battery: "Carica batteria"
        }
    }
    func value(_ s: Snapshot) -> Double? {
        switch self {
        case .cpu: s.cpu; case .cpuGHzP: s.ghz(CPUSpec.current.pThreads); case .cpuGHzE: s.ghz(CPUSpec.current.eThreads); case .cpuGHz: s.cpuGHz; case .cpuGHzMax: s.cpuGHzMax; case .cpuTemp: s.cpuTemp; case .cpuWatt: s.cpuWatt; case .cpuVolt: s.cpuVolt
        case .gpu: s.gpu; case .gpuMHz: s.gpuMHz; case .gpuWatt: s.gpuWatt; case .mem: s.memPct
        case .rx: s.rx; case .tx: s.tx; case .rssi: s.rssi
        case .diskRead: s.diskRead; case .diskWrite: s.diskWrite; case .ssdTemp: s.nvme?.tempC; case .battery: s.batPct
        }
    }
    func text(_ v: Double) -> String {
        switch self {
        case .cpu, .gpu, .mem, .battery: Fmt.pct(v)
        case .cpuTemp, .ssdTemp: Fmt.temp(v)
        case .cpuWatt, .gpuWatt: Fmt.watt(v)
        case .cpuVolt: Fmt.n(v, 2) + " V"
        case .gpuMHz: v > 0 ? Fmt.n(v) + " MHz" : "a riposo"
        case .cpuGHz, .cpuGHzMax, .cpuGHzP, .cpuGHzE: Fmt.ghz(v)
        case .rssi: Fmt.n(v) + " dBm"
        case .rx, .tx, .diskRead, .diskWrite: Fmt.rate(v)
        }
    }
    /// Limiti fissi dell'asse; nil = adatta al massimo visibile.
    var range: ClosedRange<Double>? {
        switch self {
        case .cpu, .gpu, .mem, .battery: 0...100
        case .cpuTemp: 20...CPUSpec.current.tempMax
        case .ssdTemp: 20...100
        case .cpuWatt: CPUSpec.current.wattMax.map { 0...$0 }
        case .rssi: -100...(-20)
        case .cpuGHz, .cpuGHzMax, .cpuGHzP: 0...CPUSpec.current.pMax
        case .cpuGHzE: 0...CPUSpec.current.eMax
        default: nil
        }
    }
    /// Valore base di fabbrica, segnato sul grafico con una linea tratteggiata.
    var reference: Double? {
        switch self {
        case .cpuGHzE: CPUSpec.current.eBase.isFinite ? CPUSpec.current.eBase : nil
        case .cpuGHz, .cpuGHzMax, .cpuGHzP: CPUSpec.current.pBase.isFinite ? CPUSpec.current.pBase : nil
        case .cpuWatt: CPUSpec.current.wattBase
        default: nil
        }
    }
    /// Minimo fondo scala, per non ingigantire il rumore.
    var floor: Double {
        switch self { case .cpuWatt: 15; case .gpuWatt: 5; case .gpuMHz: 1200; case .cpuVolt: 1.5; default: 100_000 }
    }
}

/// Limiti di fabbrica della CPU, usati per scale e colori.
struct CPUSpec {
    var pMax: Double, eMax: Double          // turbo massimo, GHz
    var pBase: Double, eBase: Double        // frequenza base, GHz
    var pThreads: Range<Int>, eThreads: Range<Int>
    var tempMax: Double                     // Tjunction, °C
    var wattBase: Double?, wattMax: Double? // Processor Base Power e Maximum Turbo Power

    func base(_ thread: Int) -> Double { eThreads.contains(thread) ? eBase : pBase }
    func max(_ thread: Int) -> Double { eThreads.contains(thread) ? eMax : pMax }

    static let current: CPUSpec = {
        var n = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &n, nil, 0)
        var b = [CChar](repeating: 0, count: n + 1)
        sysctlbyname("machdep.cpu.brand_string", &b, &n, nil, 0)
        if String(cString: b).hasSuffix("i5-12450H") {
            // Scheda Intel (SKU 132222). Le frequenze base non vi compaiono: 2,0 e 1,5 GHz da database di terzi.
            return CPUSpec(pMax: 4.4, eMax: 3.3, pBase: 2.0, eBase: 1.5, pThreads: 0..<8, eThreads: 8..<12,
                           tempMax: 100, wattBase: 45, wattMax: 95)
        }
        // altro processore: frequenza nominale dichiarata dal sistema, limiti generici
        var hz: UInt64 = 0; n = MemoryLayout<UInt64>.size
        let ok = sysctlbyname("machdep.tsc.frequency", &hz, &n, nil, 0) == 0 && hz > 0
        let base = ok ? Double(hz) / 1e9 : .infinity
        return CPUSpec(pMax: 5, eMax: 5, pBase: base, eBase: base, pThreads: 0..<0, eThreads: 0..<0, tempMax: 100)
    }()
}

/// Colore di un valore: temperatura alta o troppo alta, oppure turbo attivo.
enum Heat {
    case normal, high, critical, turbo
    /// Sopra la frequenza base (con 50 MHz di tolleranza sulla misura) è turbo.
    static func ghz(_ f: Double, thread: Int = 0) -> Heat { f > CPUSpec.current.base(thread) + 0.05 ? .turbo : .normal }
    static func cpu(_ t: Double) -> Heat {
        let m = CPUSpec.current.tempMax
        return t >= m ? .critical : t >= m - 10 ? .high : .normal
    }
    /// L'SSD rallenta e si usura a temperature più basse della CPU.
    static func ssd(_ t: Double) -> Heat { t >= 70 ? .critical : t >= 60 ? .high : .normal }
}
extension Metric {
    func heat(_ v: Double?) -> Heat {
        guard let v else { return .normal }
        switch self {
        case .cpuTemp: return .cpu(v)
        case .ssdTemp: return .ssd(v)
        case .cpuGHz, .cpuGHzMax, .cpuGHzP: return .ghz(v)
        case .cpuGHzE: return .ghz(v, thread: CPUSpec.current.eThreads.lowerBound)
        default: return .normal
        }
    }
}
extension Snapshot {
    func heat(_ m: Metric) -> Heat { m.heat(m.value(self)) }
    /// Frequenza media dei thread indicati, pesata sul tempo in cui hanno lavorato.
    func ghz(_ threads: Range<Int>) -> Double? {
        let i = threads.filter { $0 < coreGHz.count && coreGHz[$0] > 0 }
        let w = i.reduce(0) { $0 + coreActive[$1] }
        return w > 0 ? i.reduce(0) { $0 + coreGHz[$1] * coreActive[$1] } / w : nil
    }
}

struct Point { let t: Date; let v: Double }
struct Stat { var min: Double, max: Double, sum: Double, n: Int; var avg: Double { sum / Double(n) } }

final class Monitor: ObservableObject {
    @Published var now = Snapshot()
    private(set) var history: [Metric: [Point]] = [:]
    private(set) var stats: [Metric: Stat] = [:]
    private let queue = DispatchQueue(label: "sensori.sampler", qos: .utility)
    private let sampler = Sampler()
    private var timer: DispatchSourceTimer?
    var onUpdate: (() -> Void)?

    func start(every seconds: Double) {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: seconds, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let s = self.sampler.sample()
            DispatchQueue.main.async { self.add(s) }
        }
        t.resume()
        timer = t
    }

    private func add(_ s: Snapshot) {
        let cutoff = s.date.addingTimeInterval(-3600)
        for m in Metric.allCases {
            guard let v = m.value(s) else { continue }
            history[m, default: []].append(Point(t: s.date, v: v))
            if let i = history[m]!.firstIndex(where: { $0.t >= cutoff }), i > 60 { history[m]!.removeFirst(i) }
            if m == .gpuMHz, v == 0 { continue }   // minimo e media solo da sveglia
            var x = stats[m] ?? Stat(min: v, max: v, sum: 0, n: 0)
            x.min = min(x.min, v); x.max = max(x.max, v); x.sum += v; x.n += 1
            stats[m] = x
        }
        now = s
        onUpdate?()
    }

    /// Va chiamato quando si apre o si chiude il pannello, l'unica vista con l'elenco dei programmi.
    func showProcesses(_ on: Bool) {
        queue.async { [self] in
            guard let l = sampler.setWantsProcesses(on) else { return }
            DispatchQueue.main.async { self.now.topCPU = l.cpu; self.now.topMem = l.mem }
        }
    }

    func resetStats() { stats = [:]; objectWillChange.send() }

    func points(_ m: Metric, last seconds: Double) -> [Point] {
        let from = now.date.addingTimeInterval(-seconds)
        return (history[m] ?? []).filter { $0.t >= from }
    }

    func csv() -> String {
        let used = Metric.allCases.filter { history[$0] != nil }
        var rows: [Date: [Metric: Double]] = [:]
        for m in used { for p in history[m]! { rows[p.t, default: [:]][m] = p.v } }
        let iso = ISO8601DateFormatter()
        let unit: (Metric) -> String = {
            switch $0 {
            case .cpu, .gpu, .mem, .battery: "%"; case .cpuTemp, .ssdTemp: "°C"; case .cpuWatt, .gpuWatt: "W"
            case .cpuVolt: "V"; case .gpuMHz: "MHz"; case .cpuGHz, .cpuGHzMax, .cpuGHzP, .cpuGHzE: "GHz"; case .rssi: "dBm"; default: "byte/s"
            }
        }
        var out = "Ora," + used.map { "\($0.name) (\(unit($0)))" }.joined(separator: ",") + "\n"
        for (t, r) in rows.sorted(by: { $0.key < $1.key }) {
            out += iso.string(from: t) + "," + used.map { m in r[m].map { String(format: "%.3f", $0) } ?? "" }.joined(separator: ",") + "\n"
        }
        return out
    }
}

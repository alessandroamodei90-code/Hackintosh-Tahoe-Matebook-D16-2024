import SwiftUI
import ServiceManagement

/// Un sensore che può stare nella barra dei menu.
enum BarItem: String, CaseIterable, Identifiable {
    case cpu, ghzP, ghzE, ghz, ghzMax, temp, watt, volt, gpu, gpuFreq, gpuWatt, mem, net, disk, ssdTemp, rssi, battery
    var id: String { rawValue }

    var metrics: [Metric] {
        switch self {
        case .cpu: [.cpu]; case .ghzP: [.cpuGHzP]; case .ghzE: [.cpuGHzE]; case .ghz: [.cpuGHz]; case .ghzMax: [.cpuGHzMax]; case .temp: [.cpuTemp]
        case .watt: [.cpuWatt]; case .volt: [.cpuVolt]; case .gpu: [.gpu]; case .gpuFreq: [.gpuMHz]; case .gpuWatt: [.gpuWatt]
        case .mem: [.mem]; case .net: [.tx, .rx]; case .disk: [.diskRead, .diskWrite]
        case .ssdTemp: [.ssdTemp]; case .rssi: [.rssi]; case .battery: [.battery]
        }
    }
    var name: String {
        switch self {
        case .net: "Rete (upload e download)"; case .disk: "Disco (lettura e scrittura)"
        default: metrics[0].name
        }
    }
    /// Etichetta piccola sopra il valore; nil per le coppie su due righe.
    var label: String? {
        switch self {
        case .cpu: "CPU"; case .ghzP: "P FREQ"; case .ghzE: "E FREQ"; case .ghz: "CPU FREQ"; case .ghzMax: "GHZ MAX"; case .temp: "TEMP"; case .watt: "CPU W"; case .volt: "VOLT"
        case .gpu: "GPU"; case .gpuFreq: "GPU FREQ"; case .gpuWatt: "GPU W"; case .mem: "RAM"; case .ssdTemp: "SSD"; case .rssi: "WI-FI"; case .battery: "BATT"
        case .net, .disk: nil
        }
    }
    var arrows: [String] { self == .net ? ["↑", "↓"] : ["L", "S"] }

    func short(_ s: Snapshot) -> String {
        guard let v = metrics[0].value(s) else { return "–" }
        switch self {
        case .cpu, .gpu, .mem, .battery: return Fmt.pct(v)
        case .temp, .ssdTemp: return Fmt.n(v) + "°"
        case .ghz, .ghzMax, .ghzP, .ghzE: return Fmt.n(v, 1) + " GHz"
        case .watt, .gpuWatt: return Fmt.watt(v)
        case .volt: return Fmt.n(v, 2)
        case .gpuFreq: return v > 0 ? Fmt.n(v) + " MHz" : "riposo"
        default: return Fmt.n(v)
        }
    }
    func long(_ s: Snapshot) -> String {
        metrics.map { m in m.value(s).map(m.text) ?? "–" }.joined(separator: " / ")
    }
}

/// Sensori scelti e loro ordine, salvati nelle preferenze.
final class BarConfig: ObservableObject {
    private static let key = "bar.items"
    private let d = UserDefaults.standard
    @Published private(set) var items: [BarItem]
    var onChange: (() -> Void)?

    init() {
        if let saved = d.string(forKey: Self.key) {
            var seen = Set<BarItem>()
            items = saved.split(separator: ",").compactMap { BarItem(rawValue: String($0)) }.filter { seen.insert($0).inserted }
        } else {
            // riprende gli interruttori della versione precedente
            let old: [(String, BarItem, Bool)] = [("cpu", .cpu, true), ("freq", .ghz, true), ("temp", .temp, true),
                                                  ("watt", .watt, false), ("mem", .mem, true), ("net", .net, true)]
            items = old.filter { UserDefaults.standard.object(forKey: "bar." + $0.0) as? Bool ?? $0.2 }.map { $0.1 }
        }
    }
    /// Una volta sola: la frequenza unica già in barra diventa la coppia P + E.
    func splitFrequencyOnce() {
        guard !d.bool(forKey: "bar.splitPE"), !CPUSpec.current.eThreads.isEmpty else { return }
        d.set(true, forKey: "bar.splitPE")
        guard items.contains(.ghz) else { return }
        set(items.filter { $0 != .ghzP && $0 != .ghzE }.flatMap { $0 == .ghz ? [.ghzP, .ghzE] : [$0] })
    }
    private func set(_ new: [BarItem]) {
        items = new
        d.set(new.map(\.rawValue).joined(separator: ","), forKey: Self.key)
        onChange?()
    }
    func add(_ i: BarItem) { if !items.contains(i) { set(items + [i]) } }
    func remove(_ i: BarItem) { set(items.filter { $0 != i }) }
    func move(from: IndexSet, to: Int) { var n = items; n.move(fromOffsets: from, toOffset: to); set(n) }
    func shift(_ i: BarItem, by k: Int) {
        guard let a = items.firstIndex(of: i), items.indices.contains(a + k) else { return }
        var n = items; n.swapAt(a, a + k); set(n)
    }
}

struct SettingsView: View {
    @ObservedObject var mon: Monitor
    @ObservedObject var bar: BarConfig
    @AppStorage("interval") var interval = 2.0
    @AppStorage(DesktopTemp.key) var desktopTemp = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        // solo i sensori che su questo Mac hanno dato almeno una lettura
        let free = BarItem.allCases.filter { i in !bar.items.contains(i) && i.metrics.contains { mon.history[$0] != nil } }
        VStack(alignment: .leading, spacing: 10) {
            List {
                SwiftUI.Section {
                    if bar.items.isEmpty { Text("Nessun sensore: nella barra resta solo l'icona.").foregroundStyle(.secondary) }
                    ForEach(bar.items) { i in
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                            label(i)
                            button("chevron.up", "Sposta prima: \(i.name)") { bar.shift(i, by: -1) }.disabled(i == bar.items.first)
                            button("chevron.down", "Sposta dopo: \(i.name)") { bar.shift(i, by: 1) }.disabled(i == bar.items.last)
                            button("minus.circle", "Togli: \(i.name)") { bar.remove(i) }
                        }
                    }.onMove(perform: bar.move)
                } header: { Text("Nella barra, da sinistra a destra") }
                SwiftUI.Section {
                    if free.isEmpty { Text("Hai già aggiunto tutti i sensori.").foregroundStyle(.secondary) }
                    ForEach(free) { i in
                        HStack(spacing: 8) { label(i); button("plus.circle", "Aggiungi: \(i.name)") { bar.add(i) } }
                    }
                } header: { Text("Da aggiungere") }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .glassCard()
            Toggle("Temperature sulla scrivania", isOn: $desktopTemp)
                .help("Un riquadro sotto le finestre: si sposta trascinandolo")
            HStack {
                Picker("Aggiorna ogni", selection: $interval) { Text("1 s").tag(1.0); Text("2 s").tag(2.0); Text("5 s").tag(5.0) }.fixedSize()
                Spacer()
                Toggle("Apri al login", isOn: Binding(get: { login }, set: { on in
                    do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister(); loginError = nil }
                    catch { loginError = error.localizedDescription }
                    login = SMAppService.mainApp.status == .enabled
                }))
            }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(14)
        .frame(minWidth: 400, minHeight: 420)
        .background(WindowGlass().ignoresSafeArea())
    }

    private func label(_ i: BarItem) -> some View {
        HStack {
            Text(i.name).lineLimit(1)
            Spacer(minLength: 8)
            Text(i.long(mon.now)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
    }
    private func button(_ icon: String, _ help: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).frame(width: 18, height: 18).contentShape(Rectangle()) }
            .buttonStyle(.borderless).help(help).accessibilityLabel(help)
    }
}

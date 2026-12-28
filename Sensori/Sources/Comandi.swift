import AppIntents
import AppKit

// Azioni per Comandi Rapidi, Siri e Spotlight. Leggono soltanto: usano le misure che l'app sta già facendo.

extension Metric: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sensore"
    static let caseDisplayRepresentations: [Metric: DisplayRepresentation] = [
        .cpu: "Uso CPU", .cpuTemp: "Temperatura CPU", .cpuWatt: "Potenza CPU", .cpuVolt: "Tensione CPU",
        .cpuGHzP: "Frequenza core P", .cpuGHzE: "Frequenza core E", .cpuGHz: "Frequenza media CPU",
        .cpuGHzMax: "Frequenza core più veloce", .gpu: "Uso GPU", .gpuMHz: "Frequenza GPU", .gpuWatt: "Potenza GPU", .mem: "Uso memoria",
        .rx: "Download", .tx: "Upload", .rssi: "Segnale Wi-Fi", .diskRead: "Lettura disco", .diskWrite: "Scrittura disco",
        .ssdTemp: "Temperatura SSD", .battery: "Carica batteria",
    ]
}

struct ErroreSensori: Error, CustomLocalizedStringResourceConvertible {
    let testo: String
    var localizedStringResource: LocalizedStringResource { "\(testo)" }
}

@MainActor private func sensori() throws -> AppDelegate {
    guard let d = NSApp.delegate as? AppDelegate else { throw ErroreSensori(testo: "Sensori non è pronta.") }
    return d
}

/// Appena aperta l'app non ha ancora misure (alcune ne richiedono due): aspetta fino a 6 secondi.
@MainActor private func misura(_ pronta: (Snapshot) -> Bool) async throws -> Snapshot {
    let m = try sensori().mon
    for _ in 0..<60 where !pronta(m.now) { try await Task.sleep(nanoseconds: 100_000_000) }
    return m.now
}

struct LeggiSensore: AppIntent {
    static let title: LocalizedStringResource = "Leggi sensore"
    static let description = IntentDescription("Restituisce il valore attuale di un sensore: temperatura, consumo, frequenza, uso e altro.")
    static let openAppWhenRun = false

    @Parameter(title: "Sensore", default: .cpuTemp) var sensore: Metric
    static var parameterSummary: some ParameterSummary { Summary("Leggi \(\.$sensore)") }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        let s = try await misura { sensore.value($0) != nil }
        guard let v = sensore.value(s) else { throw ErroreSensori(testo: "\(sensore.name): il sensore non risponde.") }
        return .result(value: v, dialog: "\(sensore.name): \(sensore.text(v))")
    }
}

struct RiepilogoSensori: AppIntent {
    static let title: LocalizedStringResource = "Riepilogo sensori"
    static let description = IntentDescription("Restituisce in una riga CPU, GPU, memoria, temperature, consumo e batteria.")
    static let openAppWhenRun = false

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let s = try await misura { $0.cpu != nil && $0.cpuWatt != nil }
        let t = [Metric.cpu, .cpuTemp, .cpuWatt, .gpu, .mem, .ssdTemp, .battery]
            .compactMap { m in m.value(s).map { "\(m.name) \(m.text($0))" } }.joined(separator: ", ")
        guard !t.isEmpty else { throw ErroreSensori(testo: "Nessun sensore risponde.") }
        return .result(value: t, dialog: "\(t)")
    }
}

struct MostraSensori: AppIntent {
    static let title: LocalizedStringResource = "Mostra finestra Sensori"
    static let description = IntentDescription("Apre la finestra con tutti i grafici.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult { try sensori().showWindow(); return .result() }
}

struct ComandiSensori: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LeggiSensore(), phrases: ["Leggi \(\.$sensore) con \(.applicationName)", "Leggi \(.applicationName)"],
                    shortTitle: "Leggi sensore", systemImageName: "thermometer.medium")
        AppShortcut(intent: RiepilogoSensori(), phrases: ["Riepilogo di \(.applicationName)"],
                    shortTitle: "Riepilogo", systemImageName: "gauge.medium")
        AppShortcut(intent: MostraSensori(), phrases: ["Mostra \(.applicationName)"],
                    shortTitle: "Mostra finestra", systemImageName: "chart.xyaxis.line")
    }
}

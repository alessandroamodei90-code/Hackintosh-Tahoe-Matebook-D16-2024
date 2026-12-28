import SwiftUI
import UniformTypeIdentifiers

extension Color {
    init(light: UInt32, dark: UInt32) {
        func c(_ h: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
        }
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(dark) : c(light) })
    }
    static let s1 = Color(light: 0x257de0, dark: 0x338ced)
    static let s2 = Color(light: 0xf47230, dark: 0xe76624)
    static let page = Color(light: 0xf1f2f4, dark: 0x0e0e0f)
    static let turbo = Color(light: 0x257de0, dark: 0x257de0)
    static let warn = Color(light: 0xfbb315, dark: 0xfbb315)
    static let crit = Color(light: 0xdc3c3d, dark: 0xdc3c3d)
}

extension Heat {
    var color: Color {
        switch self { case .critical: .crit; case .high: .warn; case .turbo: .turbo; case .normal: .clear }
    }
    var label: String {
        switch self { case .critical: "Temperatura troppo alta"; case .high: "Temperatura alta"; case .turbo: "Turbo attivo"; case .normal: "" }
    }
}

struct Series { let metric: Metric; let color: Color }

/// Linea nel tempo con mirino al passaggio del mouse. Un solo asse per grafico.
struct Chart: View {
    @ObservedObject var mon: Monitor
    let series: [Series]
    var seconds: Double = 120
    var height: CGFloat = 44
    var axis = false
    @State private var hover: CGFloat?

    var body: some View {
        let data = series.map { mon.points($0.metric, last: seconds) }
        let end = mon.now.date, m0 = series[0].metric
        let hi = m0.range?.upperBound ?? max(m0.floor, (data.joined().map(\.v).max() ?? 0) * 1.15)
        let lo = m0.range?.lowerBound ?? 0
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let x = { (t: Date) in w * (1 - end.timeIntervalSince(t) / seconds) }
            let y = { (v: Double) in h - 1 - (h - 2) * (min(max(v, lo), hi) - lo) / (hi - lo) }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for f in [0.0, 0.5, 1.0] {
                        let yy = min(max(h * f, 0.5), h - 0.5)
                        ctx.stroke(Path { $0.move(to: .init(x: 0, y: yy)); $0.addLine(to: .init(x: w, y: yy)) }, with: .color(.primary.opacity(0.08)), lineWidth: 1)
                    }
                    if axis, let r = m0.reference {
                        ctx.stroke(Path { $0.move(to: .init(x: 0, y: y(r))); $0.addLine(to: .init(x: w, y: y(r))) },
                                   with: .color(.primary.opacity(0.3)), style: .init(lineWidth: 1, dash: [3, 3]))
                    }
                    for (s, pts) in zip(series, data) {
                        for run in Self.runs(pts, step: seconds / Double(max(w, 1))) {
                            let line = Path { p in
                                p.addLines(run.map { CGPoint(x: x($0.t), y: y($0.v)) })
                            }
                            if series.count == 1, let a = run.first, let b = run.last {
                                var area = line
                                area.addLine(to: .init(x: x(b.t), y: h)); area.addLine(to: .init(x: x(a.t), y: h)); area.closeSubpath()
                                ctx.fill(area, with: .color(s.color.opacity(0.12)))
                            }
                            ctx.stroke(line, with: .color(s.color), style: .init(lineWidth: axis ? 2 : 1.5, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                if axis {
                    Text(m0.text(hi)).font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 2).offset(y: 2)
                }
                if axis, let r = m0.reference {
                    Text("base " + m0.text(r)).font(.system(size: 10)).foregroundStyle(.secondary).padding(.leading, 2).offset(y: y(r) - 14)
                }
                if let hx = hover {
                    let t = end.addingTimeInterval(-seconds * (1 - hx / max(w, 1)))
                    let near = zip(series, data).compactMap { s, pts in
                        pts.min { abs($0.t.timeIntervalSince(t)) < abs($1.t.timeIntervalSince(t)) }.map { (s, $0) }
                    }
                    if let first = near.first {
                        Rectangle().fill(.primary.opacity(0.35)).frame(width: 1).offset(x: x(first.1.t))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(first.1.t, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary)
                            ForEach(near, id: \.0.metric) { s, p in
                                HStack(spacing: 4) {
                                    Circle().fill(s.color).frame(width: 6, height: 6)
                                    Text(s.metric.text(p.v)).monospacedDigit()
                                }
                            }
                        }
                        .font(.system(size: 10)).padding(5).fixedSize()
                        .glass(in: RoundedRectangle(cornerRadius: 8))
                        .offset(x: hx > w / 2 ? hx - 100 : hx + 8)
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { if case .active(let p) = $0 { hover = min(max(p.x, 0), w) } else { hover = nil } }
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grafico: " + series.map { $0.metric.name }.joined(separator: ", "))
    }

    /// Spezza la linea dove mancano dati (es. Mac in stop) e tiene il massimo per ogni pixel.
    static func runs(_ pts: [Point], step: Double) -> [[Point]] {
        var out: [[Point]] = [], cur: [Point] = [], last: Date?
        for p in pts {
            if let l = last, p.t.timeIntervalSince(l) > 20 { out.append(cur); cur = [] }
            last = p.t
            if let c = cur.last, cur.count > 1, p.t.timeIntervalSince(c.t) < step {
                if p.v > c.v { cur[cur.count - 1] = Point(t: c.t, v: p.v) }
            } else { cur.append(p) }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }
}

struct Row: View {
    let k: String, v: String
    var dot: Color?
    var heat = Heat.normal
    var body: some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(k).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            HeatText(v, heat).lineLimit(1)
        }.font(.system(size: 12))
    }
}

struct Meter: View {
    let pct: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.s1.opacity(0.18))
                Capsule().fill(Color.s1).frame(width: g.size.width * min(max(pct, 0), 100) / 100)
            }
        }.frame(height: 6)
    }
}

/// Valore con pastiglia: gialla (alta), rossa (troppo alta) o blu (turbo).
struct HeatText: View {
    let text: String
    let heat: Heat
    init(_ text: String, _ heat: Heat) { self.text = text; self.heat = heat }
    var body: some View {
        if heat == .normal { Text(text).monospacedDigit() } else {
            Text(text).monospacedDigit().fontWeight(.semibold)
                .foregroundStyle(heat == .high ? .black : .white)
                .padding(.horizontal, 5)
                .background(heat.color, in: RoundedRectangle(cornerRadius: 4))
                .help(heat.label).accessibilityLabel(text + ", " + heat.label)
        }
    }
}

struct CoreBars: View {
    let cores: [Double]
    var ghz: [Double] = []
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(cores.enumerated()), id: \.offset) { i, v in
                GeometryReader { g in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.07))
                        RoundedRectangle(cornerRadius: 2).fill(Color.s1).frame(height: max(1, g.size.height * v / 100))
                    }
                }.help("Thread \(i + 1): \(Fmt.pct(v))" + (i < ghz.count && ghz[i] > 0 ? ", \(Fmt.ghz(ghz[i])) su \(Fmt.ghz(CPUSpec.current.max(i)))" : ""))
            }
        }.frame(height: 26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Uso per thread: " + cores.map { Fmt.pct($0) }.joined(separator: ", "))
    }
}

struct Section<Main: View, Detail: View>: View {
    let id: String, title: String, icon: String, value: String
    @ViewBuilder var main: Main
    @ViewBuilder var detail: Detail
    @AppStorage var open: Bool
    init(_ id: String, _ title: String, _ icon: String, _ value: String, @ViewBuilder main: () -> Main, @ViewBuilder detail: () -> Detail) {
        self.id = id; self.title = title; self.icon = icon; self.value = value
        self.main = main(); self.detail = detail()
        _open = AppStorage(wrappedValue: false, "open." + id)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: icon).frame(width: 16).foregroundStyle(.secondary)
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(value).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint(open ? "Nascondi dettagli" : "Mostra dettagli")
            main
            if open { Divider(); detail }
        }
        .padding(10)
        .glassCard()
    }
}

/// Dopo un blocco la grafica riparte da sola, ma può restare lenta fino al riavvio.
struct HangBanner: View {
    let s: Snapshot
    @AppStorage(GPUHang.hiddenKey) private var hidden = 0.0
    static func title(_ t: Date) -> String {
        let f = DateFormatter(); f.locale = Fmt.it
        f.dateFormat = Calendar.current.isDateInToday(t) ? "'alle' HH:mm" : "'il' d MMMM 'alle' HH:mm"
        return "La grafica si è bloccata " + f.string(from: t)
    }
    var body: some View {
        if let t = GPUHang.visible(s, hidden: hidden) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.warn).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.title(t)).font(.system(size: 12, weight: .semibold))
                    Text("È ripartita da sola, ma può restare lenta. Se il Mac va a scatti, riavvialo.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { hidden = t.timeIntervalSince1970 } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 18).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Nascondi fino al prossimo blocco").accessibilityLabel("Nascondi avviso")
            }
            .padding(10).glassCard()
        }
    }
}

struct Panel: View {
    @ObservedObject var mon: Monitor
    var openWindow: () -> Void = {}
    var openSettings: () -> Void = {}
    var body: some View {
        let s = mon.now
        ScrollView { sections(s).padding(10) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 6) {
                Text("Acceso da " + Fmt.duration(s.uptime)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                Spacer()
                Button("Grafici", action: openWindow).help("Grafici e tutti i sensori")
                Button(action: openSettings) { Image(systemName: "gearshape") }.help("Impostazioni").accessibilityLabel("Impostazioni")
                Button("Esci") { NSApp.terminate(nil) }
            }
            .font(.system(size: 11)).controlSize(.small).glassButton()
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 7)
            .glass(in: Capsule())
            .padding(8)
        }
        .frame(width: 320)
        .background(WindowGlass().ignoresSafeArea())
    }

    @ViewBuilder func sections(_ s: Snapshot) -> some View {
        VStack(spacing: 8) {
            HangBanner(s: s)
            Section("cpu", "CPU", "cpu", s.cpu.map(Fmt.pct) ?? "–") {
                Chart(mon: mon, series: [.init(metric: .cpu, color: .s1)])
                CoreBars(cores: s.cores, ghz: s.coreGHz)
                let p = Metric.cpuGHzP.value(s), e = Metric.cpuGHzE.value(s)
                if p != nil || e != nil {
                    HStack {
                        Text("Core P").foregroundStyle(.secondary)
                        HeatText(p.map(Fmt.ghz) ?? "–", s.heat(.cpuGHzP))
                        Spacer()
                        Text("Core E").foregroundStyle(.secondary)
                        HeatText(e.map(Fmt.ghz) ?? "–", s.heat(.cpuGHzE))
                    }.font(.system(size: 12))
                }
                HStack {
                    if p == nil, e == nil, let f = s.cpuGHz { HeatText(Fmt.ghz(f), s.heat(.cpuGHz)); Spacer() }
                    if let t = s.cpuTemp { HeatText(Fmt.temp(t), .cpu(t)) }
                    Spacer()
                    if let w = s.cpuWatt { Text(Fmt.watt(w)) }
                    if let v = s.cpuVolt { Spacer(); Text(Fmt.n(v, 2) + " V") }
                }.font(.system(size: 12)).monospacedDigit()
            } detail: {
                if let f = s.cpuGHzMax {
                    let split = mon.history[.cpuGHzE] != nil
                    Chart(mon: mon, series: split ? [.init(metric: .cpuGHzP, color: .s1), .init(metric: .cpuGHzE, color: .s2)] : [.init(metric: .cpuGHz, color: .s1)])
                    if split {
                        Row(k: "Core P, base \(Fmt.n(CPUSpec.current.pBase, 1)) e max \(Fmt.ghz(CPUSpec.current.pMax))", v: "", dot: .s1)
                        Row(k: "Core E, base \(Fmt.n(CPUSpec.current.eBase, 1)) e max \(Fmt.ghz(CPUSpec.current.eMax))", v: "", dot: .s2)
                    }
                    Row(k: "Core più veloce", v: Fmt.ghz(f), heat: s.heat(.cpuGHzMax))
                }
                if let u = s.user, let y = s.system { Row(k: "Utente", v: Fmt.pct(u)); Row(k: "Sistema", v: Fmt.pct(y)) }
                if s.load.count == 3 { Row(k: "Carico 1, 5, 15 min", v: s.load.map { Fmt.n($0, 2) }.joined(separator: "  ")) }
                ForEach(Array(s.coreTemps.enumerated()), id: \.offset) { i, t in Row(k: "Core \(i + 1)", v: Fmt.temp(t), heat: .cpu(t)) }
                if let w = s.coreWatt { Row(k: "Potenza dei core", v: Fmt.watt(w)) }
                if !s.topCPU.isEmpty { Divider() }
                ForEach(s.topCPU) { Row(k: $0.name, v: Fmt.n($0.cpu, 1) + "%") }
            }
            Section("mem", "Memoria", "memorychip", Fmt.pct(s.memPct)) {
                Meter(pct: s.memPct)
                Row(k: "\(Fmt.gb(s.memUsed)) di \(Fmt.gb(s.memTotal))", v: "Pressione " + (s.pressure >= 4 ? "critica" : s.pressure >= 2 ? "alta" : "normale"))
            } detail: {
                Chart(mon: mon, series: [.init(metric: .mem, color: .s1)])
                Row(k: "App", v: Fmt.gb(s.memApp)); Row(k: "Riservata al sistema", v: Fmt.gb(s.memWired)); Row(k: "Compressa", v: Fmt.gb(s.memCompressed))
                if let w = s.swapUsed { Row(k: "Swap", v: Fmt.gb(w)) }
                Divider()
                ForEach(s.topMem) { Row(k: $0.name, v: Fmt.gb($0.mem)) }
            }
            if s.gpu != nil || s.gpuWatt != nil {
                Section("gpu", "GPU", "display", s.gpu.map(Fmt.pct) ?? s.gpuWatt.map(Fmt.watt) ?? "–") {
                    Chart(mon: mon, series: [.init(metric: s.gpu != nil ? .gpu : .gpuWatt, color: .s1)], height: 30)
                    if s.gpu != nil, let w = s.gpuWatt { Row(k: "Potenza", v: Fmt.watt(w)) }
                    if let f = s.gpuMHz { Row(k: "Frequenza", v: Metric.gpuMHz.text(f)) }
                } detail: {
                    if let m = s.gpuMem { Row(k: "Memoria in uso", v: Fmt.gb(m)) }
                }
            }
            Section("net", "Rete", "network", "") {
                Chart(mon: mon, series: [.init(metric: .rx, color: .s1), .init(metric: .tx, color: .s2)])
                Row(k: "Download", v: Fmt.rate(s.rx ?? 0), dot: .s1); Row(k: "Upload", v: Fmt.rate(s.tx ?? 0), dot: .s2)
            } detail: {
                if let r = s.rssi { Row(k: "Segnale Wi-Fi", v: Fmt.n(r) + " dBm, " + (r >= -60 ? "ottimo" : r >= -70 ? "buono" : "debole")) }
                if let l = s.linkRate { Row(k: "Velocità del collegamento", v: Fmt.n(l) + " Mbit/s") }
                if let ip = s.ip { Row(k: "IP locale", v: ip) }
            }
            Section("disk", "Disco", "internaldrive", s.diskFree.map { Fmt.disk($0) + " liberi" } ?? "") {
                if let f = s.diskFree, let t = s.diskTotal, t > 0 { Meter(pct: (t - f) / t * 100) }
                Row(k: "Lettura", v: Fmt.rate(s.diskRead ?? 0), dot: .s1); Row(k: "Scrittura", v: Fmt.rate(s.diskWrite ?? 0), dot: .s2)
            } detail: {
                Chart(mon: mon, series: [.init(metric: .diskRead, color: .s1), .init(metric: .diskWrite, color: .s2)])
                if let n = s.nvme {
                    Row(k: "Temperatura SSD", v: Fmt.temp(n.tempC), heat: .ssd(n.tempC)); Row(k: "Usura", v: "\(n.percentUsed)%")
                    Row(k: "Dati scritti", v: Fmt.n(n.tbWritten, 1) + " TB"); Row(k: "Ore di accensione", v: Fmt.n(n.hours))
                } else { Text("L'SSD non risponde alla lettura SMART.").font(.system(size: 11)).foregroundStyle(.secondary) }
            }
            if s.hasBattery {
                Section("bat", "Batteria", "battery.75percent", s.batPct.map(Fmt.pct) ?? "–") {
                    Meter(pct: s.batPct ?? 0)
                    Row(k: s.charging ? "In carica" : s.onAC ? "Alimentatore, non in carica" : "A batteria", v: s.batMinutes.map { Fmt.duration(Double($0) * 60) } ?? "")
                } detail: {
                    if let w = s.batWatt { Row(k: s.charging ? "Ricarica" : "Consumo", v: Fmt.watt(w)) }
                    if let h = s.batHealth { Row(k: "Salute", v: Fmt.pct(h)) }
                    if let c = s.batCycles { Row(k: "Cicli", v: "\(c)") }
                    if let v = s.batVolt { Row(k: "Tensione", v: Fmt.n(v, 2) + " V") }
                }
            }
            if let hot = s.board.max(by: { $0.c < $1.c }) {
                Section("board", "Temperature interne", "thermometer.medium", Fmt.temp(hot.c)) {
                    Row(k: "Punto più caldo", v: hot.name)
                } detail: { ForEach(s.board) { Row(k: $0.name, v: Fmt.temp($0.c)) } }
            }
            if !s.fans.isEmpty {
                Section("fan", "Ventole", "fanblades", Fmt.n(s.fans.max() ?? 0) + " giri/min") { EmptyView() } detail: {
                    ForEach(Array(s.fans.enumerated()), id: \.offset) { i, r in Row(k: "Ventola \(i + 1)", v: Fmt.n(r) + " giri/min") }
                }
            }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var mon: Monitor
    @State private var seconds = 600.0
    var openSettings: () -> Void = {}
    private struct Card: Identifiable { let id: String; let series: [Series] }
    private let cards: [Card] = [
        .init(id: "Uso CPU", series: [.init(metric: .cpu, color: .s1)]),
        .init(id: "Frequenza core P", series: [.init(metric: .cpuGHzP, color: .s1)]),
        .init(id: "Frequenza core E", series: [.init(metric: .cpuGHzE, color: .s1)]),
        .init(id: "Temperatura CPU", series: [.init(metric: .cpuTemp, color: .s1)]),
        .init(id: "Potenza CPU", series: [.init(metric: .cpuWatt, color: .s1)]),
        .init(id: "Uso memoria", series: [.init(metric: .mem, color: .s1)]),
        .init(id: "Rete", series: [.init(metric: .rx, color: .s1), .init(metric: .tx, color: .s2)]),
        .init(id: "Disco", series: [.init(metric: .diskRead, color: .s1), .init(metric: .diskWrite, color: .s2)]),
        .init(id: "Uso GPU", series: [.init(metric: .gpu, color: .s1)]),
        .init(id: "Frequenza GPU", series: [.init(metric: .gpuMHz, color: .s1)]),
        .init(id: "Potenza GPU", series: [.init(metric: .gpuWatt, color: .s1)]),
        .init(id: "Segnale Wi-Fi", series: [.init(metric: .rssi, color: .s1)]),
    ]
    var body: some View {
        ScrollView { content.padding(.horizontal, 14).padding(.bottom, 14) }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Picker("Intervallo", selection: $seconds) {
                    Text("2 min").tag(120.0); Text("10 min").tag(600.0); Text("1 ora").tag(3600.0)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
                Spacer()
                Button("Esporta CSV…", action: export)
                Button("Impostazioni", action: openSettings)
            }
            .glassButton()
            .padding(.horizontal, 12).padding(.vertical, 8)
            .glass(in: Capsule())
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .background(WindowGlass().ignoresSafeArea())
        .frame(minWidth: 620, minHeight: 480)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HangBanner(s: mon.now)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 12)], spacing: 12) {
                ForEach(cards.filter { c in c.series.contains { mon.stats[$0.metric] != nil } }) { c in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Text(c.id).font(.system(size: 12, weight: .semibold))
                            Spacer()
                            ForEach(c.series, id: \.metric) { s in
                                HStack(spacing: 4) {
                                    if c.series.count > 1 {
                                        Circle().fill(s.color).frame(width: 7, height: 7)
                                        Text(s.metric.name.components(separatedBy: " ")[0]).foregroundStyle(.secondary)
                                    }
                                    HeatText(s.metric.value(mon.now).map(s.metric.text) ?? "–", mon.now.heat(s.metric))
                                }.font(.system(size: c.series.count > 1 ? 11 : 14, weight: c.series.count > 1 ? .regular : .semibold)).lineLimit(1)
                            }
                        }
                        Chart(mon: mon, series: c.series, seconds: seconds, height: 96, axis: true)
                    }
                    .padding(12).glassCard()
                }
            }
            VStack(spacing: 0) {
                HStack {
                    Text("Tutti i sensori").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button("Azzera min/max") { mon.resetStats() }.controlSize(.small)
                }.padding(.bottom, 8)
                line("Sensore", ("Ora", .normal), ("Min", .normal), ("Media", .normal), ("Max", .normal)).foregroundStyle(.secondary)
                ForEach(Metric.allCases.filter { mon.stats[$0] != nil }) { m in
                    Divider()
                    let st = mon.stats[m]!
                    line(m.name, (m.value(mon.now).map(m.text) ?? "–", mon.now.heat(m)), (m.text(st.min), m.heat(st.min)), (m.text(st.avg), m.heat(st.avg)), (m.text(st.max), m.heat(st.max)))
                }
            }.padding(12).glassCard()
        }
    }

    func line(_ a: String, _ c: (String, Heat)...) -> some View {
        HStack {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(c.enumerated()), id: \.offset) { HeatText($1.0, $1.1).frame(width: 92, alignment: .trailing) }
        }.font(.system(size: 12)).lineLimit(1).padding(.vertical, 5)
    }

    func export() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "Sensori.csv"
        p.allowedContentTypes = [.commaSeparatedText]
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try mon.csv().write(to: u, atomically: true, encoding: .utf8) } catch { NSAlert(error: error).runModal() }
    }
}

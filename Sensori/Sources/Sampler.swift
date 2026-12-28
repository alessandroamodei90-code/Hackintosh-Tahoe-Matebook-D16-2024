import Foundation
import IOKit
import IOKit.ps
import CoreWLAN

struct Proc: Identifiable { let id: Int; let cpu: Double; let mem: Double; let name: String }

/// Temperatura di un punto interno, con il nome che gli dà il BIOS.
struct BoardTemp: Identifiable { let name: String; let c: Double; var id: String { name } }

enum GPUHang {
    static func last(in names: [String], after boot: Date) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"
        return names.filter { $0.hasSuffix(".gpuRestart") }
            .compactMap { n in n.range(of: #"\d{4}-\d{2}-\d{2}-\d{6}"#, options: .regularExpression).flatMap { r in f.date(from: String(n[r])) } }
            .filter { $0 > boot && $0 < Date().addingTimeInterval(60) }.max()
    }
    /// L'avviso si può nascondere: torna solo se la grafica si blocca di nuovo.
    static let hiddenKey = "gpuHang.hidden"
    static func visible(_ s: Snapshot, hidden: Double) -> Date? { s.gpuHang.flatMap { $0.timeIntervalSince1970 > hidden ? $0 : nil } }
}

/// Una lettura completa. I campi nil sono sensori che non hanno risposto.
struct Snapshot {
    var date = Date()
    var cpu: Double?, user: Double?, system: Double?
    var cores: [Double] = []
    var load: [Double] = []
    var cpuTemp: Double?
    var coreTemps: [Double] = []
    var cpuWatt: Double?, coreWatt: Double?, gpuWatt: Double?, cpuVolt: Double?
    var cpuGHz: Double?, cpuGHzMax: Double?
    var coreGHz: [Double] = [], coreActive: [Double] = []
    var fans: [Double] = []
    var board: [BoardTemp] = []
    var gpu: Double?, gpuMem: Double?
    var gpuMHz: Double?   // 0 = a riposo
    var gpuHang: Date?    // ultimo blocco della grafica dopo l'avvio
    var memTotal = Double(ProcessInfo.processInfo.physicalMemory)
    var memApp = 0.0, memWired = 0.0, memCompressed = 0.0
    var swapUsed: Double?
    var pressure = 1
    var memUsed: Double { memApp + memWired + memCompressed }
    var memPct: Double { memUsed / memTotal * 100 }
    var rx: Double?, tx: Double?
    var rssi: Double?, linkRate: Double?, ip: String?
    var diskRead: Double?, diskWrite: Double?, diskFree: Double?, diskTotal: Double?
    var nvme: hw_nvme?
    var hasBattery = false, onAC = false, charging = false
    var batPct: Double?, batHealth: Double?, batCycles: Int?, batVolt: Double?, batWatt: Double?, batMinutes: Int?
    var uptime: TimeInterval = 0
    var topCPU: [Proc] = [], topMem: [Proc] = []
}

/// Legge l'hardware. Va usato sempre dalla stessa coda seriale.
final class Sampler {
    private var lastTicks: [[UInt64]] = []
    private var lastNet: (UInt64, UInt64)?
    private var lastDisk: (UInt64, UInt64)?
    private var lastTime: TimeInterval?
    private var tick = 0
    private var gpuCounterWorks = false
    private var nvmeMisses = 0
    private var gpuLimited = false
    private var gpuClock: (at: TimeInterval, mhz: Double)?, gpuAwake: (at: TimeInterval, mhz: Double)?
    private var fanMisses = 0, tempMisses = 0, secondFan = false
    private var slow = Snapshot()   // valori letti più di rado
    /// L'elenco dei programmi si vede solo nel pannello: quando è chiuso non si lancia "ps".
    private(set) var wantsProcesses = false

    /// Restituisce l'elenco aggiornato quando qualcuno comincia a guardarlo.
    func setWantsProcesses(_ on: Bool) -> (cpu: [Proc], mem: [Proc])? {
        guard on != wantsProcesses else { return nil }
        wantsProcesses = on
        fanMisses = 0; tempMisses = 0
        guard on else { return nil }
        processes()
        return (slow.topCPU, slow.topMem)
    }

    private func smc(_ k: String) -> Double? {
        var v = 0.0
        return hw_smc_read(k, &v) ? v : nil
    }
    private func smcTemp(_ k: String) -> Double? { smc(k).flatMap { $0 > 1 && $0 < 130 ? $0 : nil } }

    func sample() -> Snapshot {
        var s = Snapshot()
        let now = ProcessInfo.processInfo.systemUptime
        let dt = lastTime.map { now - $0 }
        lastTime = now

        cpu(&s); memory(&s)
        s.cpuTemp = smcTemp("TC0P") ?? smcTemp("TC0E") ?? smcTemp("TC0D")
        s.coreTemps = (0..<16).compactMap { smcTemp("TC" + String($0, radix: 16).uppercased() + "C") }
        // ogni tanto il driver restituisce 0 W: è una lettura mancata, non un valore
        s.cpuWatt = (smc("PCPR") ?? smc("PCPT")).flatMap { $0 > 0 ? $0 : nil }
        s.coreWatt = smc("PCPC") ?? smc("PC0C")
        s.gpuWatt = smc("PCPG")
        s.cpuVolt = smc("VC0C")
        s.fans = (0..<min(Int(smc("FNum") ?? 0), 8)).compactMap { smc("F\($0)Ac") }
        if s.fans.isEmpty { s.fans = huaweiFans() }
        s.board = boardTemps()
        gpu(&s); battery(&s)
        var perf = hw_perf()
        if hw_perf_read(&perf) {
            if perf.avgGHz > 0 {
                s.cpuGHz = perf.avgGHz; s.cpuGHzMax = perf.maxGHz
                s.coreGHz = withUnsafeBytes(of: perf.ghz) { Array($0.bindMemory(to: Double.self).prefix(Int(perf.cpus))) }
                s.coreActive = withUnsafeBytes(of: perf.active) { Array($0.bindMemory(to: Double.self).prefix(Int(perf.cpus))) }
            }
            // media reale sull'intervallo: l'SMC dà letture a zero e picchi falsi
            if perf.pkgW >= 0 { s.cpuWatt = perf.pkgW }
            if perf.coreW >= 0 { s.coreWatt = perf.coreW }
            if perf.gpuW >= 0 { s.gpuWatt = perf.gpuW }
            // tempo con la GPU sveglia: attendibile anche dove il contatore del driver è fermo
            if s.gpu == nil, perf.gpuBusy >= 0 { s.gpu = perf.gpuBusy }
        }
        s.gpuMHz = gpuFrequency(now, busy: s.gpu ?? 0)

        var r: UInt64 = 0, t: UInt64 = 0
        if hw_net_bytes(&r, &t) {
            if let l = lastNet, let dt, dt > 0, r >= l.0, t >= l.1 {
                s.rx = Double(r - l.0) / dt; s.tx = Double(t - l.1) / dt
            }
            lastNet = (r, t)
        }
        if let d = diskBytes() {
            if let l = lastDisk, let dt, dt > 0, d.0 >= l.0, d.1 >= l.1 {
                s.diskRead = Double(d.0 - l.0) / dt; s.diskWrite = Double(d.1 - l.1) / dt
            }
            lastDisk = d
        }
        s.uptime = bootUptime()

        if tick % 3 == 0 { readSlow() }
        tick += 1
        s.nvme = slow.nvme; s.diskFree = slow.diskFree; s.diskTotal = slow.diskTotal
        s.gpuHang = slow.gpuHang
        s.rssi = slow.rssi; s.linkRate = slow.linkRate; s.ip = slow.ip
        // solo per le verifiche: simula una temperatura insieme a --snapshot
        if CommandLine.arguments.contains("--snapshot"), let t = UserDefaults.standard.object(forKey: "fakeTemp") as? String, let v = Double(t) {
            s.cpuTemp = v; s.nvme?.tempC = v - 18
        }
        s.topCPU = slow.topCPU; s.topMem = slow.topMem
        return s
    }

    /// Ogni lettura occupa il controller del portatile: solo a pannello aperto, e dopo 3 errori si smette fino alla riapertura.
    private func huaweiFans() -> [Double] {
        if CommandLine.arguments.contains("--snapshot"), let t = UserDefaults.standard.string(forKey: "fakeFans") {
            return t.split(separator: "/").compactMap { Double($0) }
        }
        guard wantsProcesses, fanMisses < 3 else { return [] }
        var r = [0.0, 0.0]
        let n = Int(hw_fans_read(&r))
        guard n > 0 else { fanMisses += 1; return [] }
        fanMisses = 0
        // se la seconda ventola non esiste il controller può rispondere 0: si mostra dopo averla vista girare
        if n > 1, r[1] > 0 { secondFan = true }
        return Array(r.prefix(secondFan ? n : 1))
    }

    /// 0 = la GPU dorme. Con un driver che limita le letture si legge solo a pannello aperto, al più una volta ogni 4 secondi.
    private func gpuFrequency(_ now: TimeInterval, busy: Double) -> Double? {
        if CommandLine.arguments.contains("--snapshot"), UserDefaults.standard.string(forKey: "fakeFans") != nil { return 1150 }
        guard wantsProcesses || !gpuLimited else { gpuClock = nil; return nil }
        if !gpuLimited || gpuClock.map({ now - $0.at >= 3.9 }) ?? true {
            // La GPU si addormenta anche tra un'immagine e l'altra: se lavora un poco, la si osserva per la durata di un fotogramma (circa 17 ms).
            var best = 0.0
            for i in 0..<(gpuLimited || busy < 2 ? 1 : 16) {
                if i > 0 { usleep(1000) }
                var v = 0.0
                guard hw_gpu_mhz(&v, &gpuLimited) else { gpuClock = nil; return nil }
                best = max(best, v)
                if gpuLimited || best >= 1000 { break }
            }
            gpuClock = (now, best)
            if best > 0 { gpuAwake = (now, best) }
        }
        guard let c = gpuClock else { return nil }
        if c.mhz == 0, busy >= (gpuLimited ? 20 : 5), let a = gpuAwake, now - a.at < (gpuLimited ? 20 : 6) { return a.mhz }
        return c.mhz
    }

    /// Ultimo blocco della grafica dopo l'avvio. A ogni blocco macOS salva un rapporto "Kernel_AAAA-MM-GG-HHMMSS_….gpuRestart".
    private func lastHang() -> Date? {
        var dir = "/Library/Logs/DiagnosticReports"
        if CommandLine.arguments.contains("--snapshot"), let f = UserDefaults.standard.string(forKey: "fakeReports") { dir = f }
        let names = [dir, dir + "/Retired"].flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
        return GPUHang.last(in: names, after: Date().addingTimeInterval(-bootUptime()))
    }

    private func boardTemps() -> [BoardTemp] {
        let names = ["Batteria", "Memoria RAM", "Circuito di ricarica", "Porta USB-C", "Tastiera", "Uscita aria"]
        var t = [Double](repeating: .nan, count: names.count)
        if CommandLine.arguments.contains("--snapshot"), UserDefaults.standard.string(forKey: "fakeFans") != nil { t = [31, 42, 38, 36, 33, 40] }
        else {
            guard wantsProcesses, tempMisses < 3 else { return [] }
            guard hw_board_temps(&t) else { tempMisses += 1; return [] }
            tempMisses = 0
        }
        return zip(names, t).filter { $1.isFinite }.map { BoardTemp(name: $0, c: $1) }
    }

    private func readSlow() {
        var n = hw_nvme()
        if hw_nvme_read(&n) { slow.nvme = n; nvmeMisses = 0 }
        else { nvmeMisses += 1; if nvmeMisses > 3 { slow.nvme = nil } } // occupato per un attimo da un'altra app
        if let a = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()) {
            slow.diskFree = (a[.systemFreeSize] as? NSNumber)?.doubleValue
            slow.diskTotal = (a[.systemSize] as? NSNumber)?.doubleValue
        }
        let wifi = CWWiFiClient.shared().interface()
        let rssi = Double(wifi?.rssiValue() ?? 0)
        slow.rssi = rssi < 0 ? rssi : nil
        slow.linkRate = wifi.map { $0.transmitRate() }.flatMap { $0 > 0 ? $0 : nil }
        slow.ip = localIP()
        slow.gpuHang = lastHang()
        if wantsProcesses || slow.topCPU.isEmpty { processes() }   // la prima volta sempre, così il pannello non si apre vuoto
    }

    private func cpu(_ s: inout Snapshot) {
        var n: natural_t = 0, info: processor_info_array_t?, cnt: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &n, &info, &cnt) == KERN_SUCCESS, let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(cnt) * 4) }
        let now = (0..<Int(n)).map { c in (0..<4).map { UInt64(UInt32(bitPattern: info[c * 4 + $0])) } }
        if lastTicks.count == now.count {
            var tot = 0.0, usr = 0.0, sys = 0.0
            for (a, b) in zip(now, lastTicks) {
                // i contatori sono a 32 bit: la sottrazione gestisce il riavvolgimento
                let d = zip(a, b).map { Double(UInt32(truncatingIfNeeded: $0 &- $1)) }
                let all = d.reduce(0, +)
                s.cores.append(all > 0 ? (all - d[2]) / all * 100 : 0)
                tot += all; usr += d[0] + d[3]; sys += d[1]
            }
            if tot > 0 { s.user = usr / tot * 100; s.system = sys / tot * 100; s.cpu = (usr + sys) / tot * 100 }
        }
        lastTicks = now
        var l = [0.0, 0, 0]
        if getloadavg(&l, 3) == 3 { s.load = l }
    }

    private func memory(_ s: inout Snapshot) {
        var v = vm_statistics64()
        var c = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        let ok = withUnsafeMutablePointer(to: &v) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(c)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &c) }
        }
        if ok == KERN_SUCCESS {
            let p = Double(getpagesize())
            s.memApp = max(0, Double(v.internal_page_count) - Double(v.purgeable_count)) * p
            s.memWired = Double(v.wire_count) * p
            s.memCompressed = Double(v.compressor_page_count) * p
        }
        var sw = xsw_usage(), n = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &sw, &n, nil, 0) == 0 { s.swapUsed = Double(sw.xsu_used) }
        var lvl: Int32 = 1; n = 4
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &lvl, &n, nil, 0) == 0 { s.pressure = Int(lvl) }
    }

    private func services(_ cls: String, _ body: (io_service_t) -> Void) {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let o = IOIteratorNext(it), o != 0 { body(o); IOObjectRelease(o) }
    }
    private func prop(_ o: io_service_t, _ k: String) -> Any? {
        IORegistryEntryCreateCFProperty(o, k as CFString, nil, 0)?.takeRetainedValue()
    }

    private func gpu(_ s: inout Snapshot) {
        services("IOAccelerator") { o in
            guard let p = prop(o, "PerformanceStatistics") as? [String: Any] else { return }
            func num(_ k: String) -> Double? { (p[k] as? NSNumber)?.doubleValue }
            if let u = num("Device Utilization %") ?? num("Device Utilization % at cur p-state") { s.gpu = max(s.gpu ?? 0, min(u, 100)) }
            if let m = num("In use system memory") ?? num("inUseSysMemoryBytes") { s.gpuMem = m }
        }
        // Su alcuni driver il contatore resta a 0 anche sotto carico: finché non
        // si muove almeno una volta non lo mostriamo.
        if (s.gpu ?? 0) > 0 { gpuCounterWorks = true }
        if !gpuCounterWorks { s.gpu = nil }
    }

    private func diskBytes() -> (UInt64, UInt64)? {
        var r: UInt64 = 0, w: UInt64 = 0, found = false
        services("IOBlockStorageDriver") { o in
            // salta le immagini disco, che conterebbero due volte gli stessi byte
            let proto = IORegistryEntrySearchCFProperty(o, kIOServicePlane, "Protocol Characteristics" as CFString, nil,
                                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? [String: Any]
            if proto?["Physical Interconnect"] as? String == "Virtual Interface" { return }
            guard let st = prop(o, "Statistics") as? [String: Any] else { return }
            r += (st["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            w += (st["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            found = true
        }
        return found ? (r, w) : nil
    }

    private func battery(_ s: inout Snapshot) {
        services("AppleSmartBattery") { o in
            func num(_ k: String) -> Double? { (prop(o, k) as? NSNumber)?.doubleValue }
            guard let max = num("AppleRawMaxCapacity") ?? num("MaxCapacity"), max > 0 else { return }
            s.hasBattery = true
            s.onAC = prop(o, "ExternalConnected") as? Bool ?? false
            s.charging = prop(o, "IsCharging") as? Bool ?? false
            s.batPct = systemBatteryPct() ?? (num("AppleRawCurrentCapacity") ?? num("CurrentCapacity")).map { Swift.min(100, $0 / max * 100) }
            s.batHealth = num("DesignCapacity").flatMap { $0 > 0 ? Swift.min(100, max / $0 * 100) : nil }
            s.batCycles = num("CycleCount").map { Int($0) }
            s.batVolt = num("Voltage").map { $0 / 1000 }
            let ma = (prop(o, "Amperage") as? NSNumber)?.int64Value
            // Con l'alimentatore collegato e senza ricarica il driver tiene un valore
            // di corrente vecchio: mostrarlo sarebbe falso.
            if let ma, let v = s.batVolt, !s.onAC || s.charging { s.batWatt = abs(Double(ma)) / 1000 * v }
            if let t = num("TimeRemaining"), t > 0, t < 6000, !s.onAC || s.charging { s.batMinutes = Int(t) }
        }
    }

    /// La stessa percentuale mostrata da macOS.
    private func systemBatteryPct() -> Double? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let c = d[kIOPSCurrentCapacityKey] as? Double, let m = d[kIOPSMaxCapacityKey] as? Double, m > 0 else { continue }
            return c / m * 100
        }
        return nil
    }

    private func bootUptime() -> TimeInterval {
        var tv = timeval(), n = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &n, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - Double(tv.tv_sec)
    }

    private func localIP() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return nil }
        defer { freeifaddrs(head) }
        var p = head
        while let i = p?.pointee {
            if let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.ifa_name).hasPrefix("en") {
                var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: h) }
            }
            p = i.ifa_next
        }
        return nil
    }

    private func processes() {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        p.environment = ["LC_ALL": "C"]
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let list: [Proc] = String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = Int(f[0]), let c = Double(f[1]), let m = Double(f[2]) else { return nil }
            return Proc(id: pid, cpu: c, mem: m * 1024, name: f[3].trimmingCharacters(in: .whitespaces))
        }
        slow.topCPU = Array(list.sorted { $0.cpu > $1.cpu }.prefix(5))
        slow.topMem = Array(list.sorted { $0.mem > $1.mem }.prefix(5))
    }
}

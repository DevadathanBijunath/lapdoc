import AppKit
import Darwin
import Diagnosis

/// Looks at the Mac for a few seconds. Read-only: it never writes, closes or changes anything.
public enum SystemReader {
    static let looks = 3, secondsPerLook = 2.0

    public static func measure() async -> Measurements {
        let start = DispatchTime.now()
        let processesBefore = processes()
        let cpuBefore = cpuTicks()
        var swap = [swapPages()], times = [DispatchTime.now()]
        for _ in 0..<looks {
            try? await Task.sleep(for: .seconds(secondsPerLook))
            swap.append(swapPages()); times.append(.now())
        }
        let cpuAfter = cpuTicks()
        let processesAfter = processes()
        let elapsed = seconds(start, .now())

        // Median, so one short burst (such as this app opening) doesn't decide the answer.
        var rates: [Double] = []
        for i in 1..<swap.count {
            if let a = swap[i-1], let b = swap[i], b >= a { rates.append((b - a) * Double(vm_kernel_page_size) / seconds(times[i-1], times[i])) }
        }
        rates.sort()

        var memory: Measurements.Memory?
        if let total: UInt64 = sysctl("hw.memsize") {
            let level: Int32? = sysctl("kern.memorystatus_vm_pressure_level")
            let usage: xsw_usage? = sysctl("vm.swapusage")
            memory = .init(totalBytes: Double(total), pressure: level.flatMap { .init(rawValue: Int($0)) },
                           swapUsedBytes: usage.map { Double($0.xsu_used) },
                           swapBytesPerSecond: rates.isEmpty ? nil : rates[rates.count / 2])
        }

        var cpu: Measurements.CPU?
        if let a = cpuBefore, let b = cpuAfter, b.total > a.total {
            cpu = .init(cores: ProcessInfo.processInfo.processorCount, busy: (b.busy - a.busy) / (b.total - a.total))
        }

        let boot: timeval? = sysctl("kern.boottime")
        let chip = sysctlString("machdep.cpu.brand_string")
        return Measurements(
            memory: memory, cpu: cpu,
            apps: processesBefore.flatMap { a in processesAfter.map { b in usage(from: a, to: b, elapsed: max(elapsed, 0.1)) } },
            disk: disk(), heat: heat(), lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            uptimeDays: boot.map { Date().timeIntervalSince1970 - Double($0.tv_sec) }.map { $0 / 86_400 },
            startupHelpers: startupHelpers(),
            machine: chip.map { .init(chip: $0, isIntel: $0.contains("Intel")) },
            seconds: elapsed)
    }

    static func seconds(_ a: DispatchTime, _ b: DispatchTime) -> Double { Double(b.uptimeNanoseconds - a.uptimeNanoseconds) / 1e9 }

    // MARK: - Kernel counters

    static func sysctl<T>(_ name: String) -> T? {
        var size = MemoryLayout<T>.size
        let p = UnsafeMutablePointer<T>.allocate(capacity: 1); defer { p.deallocate() }
        guard sysctlbyname(name, p, &size, nil, 0) == 0, size == MemoryLayout<T>.size else { return nil }
        return p.pointee
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    /// Pages moved to and from swap since the Mac started.
    static func swapPages() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        return ok == KERN_SUCCESS ? Double(stats.swapins) + Double(stats.swapouts) : nil
    }

    static func cpuTicks() -> (busy: Double, total: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks, idle = Double(t.2), busy = Double(t.0) + Double(t.1) + Double(t.3)
        return (busy, busy + idle)
    }

    static let host = mach_host_self()

    // MARK: - Processes

    struct Proc { var pid: Int32; var cpuSeconds: Double; var residentBytes: Double; var openSeconds: Double; var path: String }

    /// `ps` ships with macOS and may read every process; an ordinary app may only read its own user's.
    static func processes() -> [Int32: Proc]? {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axo", "pid=,time=,rss=,etime=,comm="]
        task.environment = ["LC_ALL": "C"]
        task.standardOutput = pipe; task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let list = String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap(parse)
        return list.isEmpty ? nil : Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
    }

    static func parse(_ line: Substring) -> Proc? {
        let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard f.count == 5, let pid = Int32(f[0]), let rss = Double(f[2]) else { return nil }
        return Proc(pid: pid, cpuSeconds: cpuTime(f[1]), residentBytes: rss * 1024, openSeconds: cpuTime(f[3]), path: f[4].trimmingCharacters(in: .whitespaces))
    }

    /// "12:34.56" or "1-02:03:04" to seconds.
    static func cpuTime(_ s: Substring) -> Double {
        let days = s.split(separator: "-")
        let clock = days.last!.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        return clock + (days.count == 2 ? (Double(days[0]) ?? 0) * 86_400 : 0)
    }

    /// The "Memory" figure Activity Monitor shows. Only readable for this user's processes.
    static func footprint(_ pid: Int32) -> Double? {
        var info = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return ok == 0 ? Double(info.ri_phys_footprint) : nil
    }

    static let indexers: Set<String> = ["mds", "mds_stores", "mdworker", "mdworker_shared", "mdbulkimport", "photoanalysisd", "mediaanalysisd", "photolibraryd"]
    static func isPage(_ path: String) -> Bool {
        let file = path.split(separator: "/").last ?? ""
        return file.contains("Renderer") || file.contains("Web Content") || file == "plugin-container"
    }
    static let neverQuit: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver"]

    static func usage(from a: [Int32: Proc], to b: [Int32: Proc], elapsed: Double) -> [Measurements.AppUsage] {
        var running: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications { // Tools can start hidden copies of an app; prefer the one the person actually sees.
            if let p = app.bundleURL?.path, running[p]?.activationPolicy != .regular { running[p] = app } }
        let ownApp = Bundle.main.bundlePath, ownPid = getpid()
        let boot: timeval? = sysctl("kern.boottime")
        let asleep = max(0, boot.map { Date().timeIntervalSince1970 - Double($0.tv_sec) - ProcessInfo.processInfo.systemUptime } ?? .infinity)

        var groups: [String: Measurements.AppUsage] = [:]
        for p in b.values where p.pid != ownPid && !(ownApp.hasSuffix(".app") && p.path.hasPrefix(ownApp)) {
            let file = p.path.split(separator: "/").last.map(String.init) ?? p.path
            if file == "ps" || file == ProcessInfo.processInfo.processName { continue }     // not itself, nor another copy of itself
            let cores = max(0, p.cpuSeconds - (a[p.pid]?.cpuSeconds ?? p.cpuSeconds)) / elapsed
            let bundle = outerApp(p.path)
            let app = bundle.flatMap { running[$0] }
            let id = app?.bundleIdentifier

            let kind: Measurements.AppUsage.Kind
            if indexers.contains(file) { kind = .indexing }
            else if let id, Diagnosis.browsers.contains(id) { kind = .browser }
            else if bundle?.hasPrefix("/System/Applications") == true { kind = .app }
            else if p.path.hasPrefix("/System/") || p.path.hasPrefix("/usr/libexec") || p.path.hasPrefix("/usr/sbin") || p.path.hasPrefix("/sbin") || p.path.hasPrefix("/Library/Apple") { kind = .system }
            else { kind = bundle == nil ? .tool : .app }

            let key = bundle ?? file
            let name = app?.localizedName ?? bundle.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") } ?? file
            var g = groups[key] ?? .init(name: name, kind: kind)
            if let app, let id, app.activationPolicy == .regular, !neverQuit.contains(id) { g.bundleID = id }
            g.coresUsed += cores
            if cores > g.hardest?.coresUsed ?? 0 {
                g.hardest = .init(coresUsed: cores, totalCoreSeconds: p.cpuSeconds, openSeconds: p.openSeconds, awakeSeconds: max(0, p.openSeconds - asleep))
            }
            g.memoryBytes += footprint(p.pid) ?? p.residentBytes
            if kind == .browser, isPage(p.path) { g.pageProcesses += 1 }
            groups[key] = g
        }
        // Says nothing about the whole when the work is spread over many parts.
        return groups.values.map { g in var g = g; if (g.hardest?.coresUsed ?? 0) < g.coresUsed * 0.6 { g.hardest = nil }; return g }
    }

    /// "/Applications/A.app/…/B Helper.app/…" → "/Applications/A.app", so helpers count towards their app.
    static func outerApp(_ path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }

    // MARK: - The rest

    static func disk() -> Measurements.Disk? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let plain = v.volumeAvailableCapacity else { return nil }
        return .init(totalBytes: Double(total), freeBytes: max(Double(plain), Double(v.volumeAvailableCapacityForImportantUsage ?? 0)))
    }

    static func heat() -> Measurements.Heat? {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .normal
        case .fair: return .warm
        case .serious: return .hot
        case .critical: return .critical
        @unknown default: return nil
        }
    }

    /// Counts launch files other apps have installed. Apps in the Login Items list are not readable, so this can undercount.
    static func startupHelpers() -> Int? {
        let fm = FileManager.default
        let folders = [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        let lists = folders.compactMap { try? fm.contentsOfDirectory(atPath: $0) }
        guard !lists.isEmpty else { return nil }
        return lists.joined().filter { $0.hasSuffix(".plist") && !$0.hasPrefix("com.apple.") }.count
    }
}

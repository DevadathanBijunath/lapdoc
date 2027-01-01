import AppKit
import Darwin
import Diagnosis

/// Looks at the Mac for a few seconds. Read-only: it never writes, closes or changes anything.
/// Start at `measure`. The list of running programs is in Processes.swift.
public enum SystemReader {
    static let looks = 3
    static let secondsPerLook = 2.0

    public static func measure() async -> Measurements {
        let start = DispatchTime.now()
        let processesBefore = processes()
        let cpuBefore = cpuTicks()
        var swap = [swapPages()]
        var times = [DispatchTime.now()]
        for _ in 0..<looks {
            try? await Task.sleep(for: .seconds(secondsPerLook))
            swap.append(swapPages())
            times.append(.now())
        }
        let cpuAfter = cpuTicks()
        let processesAfter = processes()
        let elapsed = seconds(start, .now())

        var cpu: Measurements.CPU?
        if let before = cpuBefore, let after = cpuAfter, after.total > before.total {
            cpu = .init(
                cores: ProcessInfo.processInfo.processorCount,
                busy: (after.busy - before.busy) / (after.total - before.total))
        }
        var apps: [Measurements.AppUsage]?
        if let before = processesBefore, let after = processesAfter {
            apps = usage(from: before, to: after, elapsed: max(elapsed, 0.1))
        }
        let chip = sysctlString("machdep.cpu.brand_string")
        return Measurements(
            memory: memory(swapBytesPerSecond: middleRate(swap, times)),
            cpu: cpu,
            apps: apps,
            disk: disk(),
            heat: heat(),
            lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            uptimeDays: startTime().map { (Date().timeIntervalSince1970 - $0) / 86_400 },
            startupHelpers: startupHelpers(),
            machine: chip.map { .init(chip: $0, isIntel: $0.contains("Intel")) },
            seconds: elapsed)
    }

    static func seconds(_ from: DispatchTime, _ to: DispatchTime) -> Double {
        Double(to.uptimeNanoseconds - from.uptimeNanoseconds) / 1e9
    }

    /// Bytes a second between memory and the disk. The middle one of the looks, so one short burst
    /// (such as this app opening) doesn't decide the answer.
    private static func middleRate(_ pages: [Double?], _ times: [DispatchTime]) -> Double? {
        var rates: [Double] = []
        for i in 1..<pages.count {
            if let before = pages[i - 1], let after = pages[i], after >= before {
                let bytes = (after - before) * Double(vm_kernel_page_size)
                rates.append(bytes / seconds(times[i - 1], times[i]))
            }
        }
        rates.sort()
        return rates.isEmpty ? nil : rates[rates.count / 2]
    }

    private static func memory(swapBytesPerSecond: Double?) -> Measurements.Memory? {
        guard let total: UInt64 = sysctl("hw.memsize") else { return nil }
        let usage: xsw_usage? = sysctl("vm.swapusage")
        return .init(
            totalBytes: Double(total), pressure: memoryPressure(),
            swapUsedBytes: usage.map { Double($0.xsu_used) },
            swapBytesPerSecond: swapBytesPerSecond)
    }

    // MARK: - Asking the kernel

    static func sysctl<T>(_ name: String) -> T? {
        var size = MemoryLayout<T>.size
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard sysctlbyname(name, value, &size, nil, 0) == 0, size == MemoryLayout<T>.size else { return nil }
        return value.pointee
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var text = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &text, &size, nil, 0) == 0 else { return nil }
        return String(cString: text)
    }

    /// macOS's own verdict: 1 is normal, 2 a warning, 4 critical.
    static func memoryPressure() -> Measurements.Memory.Pressure? {
        let level: Int32? = sysctl("kern.memorystatus_vm_pressure_level")
        return level.flatMap { .init(rawValue: Int($0)) }
    }

    /// When the Mac was started, in seconds since 1970.
    static func startTime() -> Double? {
        let boot: timeval? = sysctl("kern.boottime")
        return boot.map { Double($0.tv_sec) }
    }

    static let host = mach_host_self()

    /// Pages moved to and from swap since the Mac started.
    static func swapPages() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(stats.swapins) + Double(stats.swapouts) : nil
    }

    /// Processor time since the Mac started. Two readings give how busy it was in between.
    static func cpuTicks() -> (busy: Double, total: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = Double(user) + Double(system) + Double(nice)
        return (busy, busy + Double(idle))
    }

    // MARK: - The rest

    static func disk() -> Measurements.Disk? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let wanted: Set<URLResourceKey> = [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? home.resourceValues(forKeys: wanted),
            let total = values.volumeTotalCapacity, let empty = values.volumeAvailableCapacity
        else { return nil }
        let withClearable = values.volumeAvailableCapacityForImportantUsage ?? 0
        return .init(totalBytes: Double(total), freeBytes: max(Double(empty), Double(withClearable)))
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

    /// Counts launch files other apps have installed. Apps in the Login Items list are not readable,
    /// so this can undercount.
    static func startupHelpers() -> Int? {
        let files = FileManager.default
        let folders = [
            NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons",
        ]
        let lists = folders.compactMap { try? files.contentsOfDirectory(atPath: $0) }
        guard !lists.isEmpty else { return nil }
        return lists.joined().filter { $0.hasSuffix(".plist") && !$0.hasPrefix("com.apple.") }.count
    }
}

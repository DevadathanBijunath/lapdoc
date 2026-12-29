import Diagnosis
import Foundation

/// Quick live readings to draw while a check runs. The answer itself comes from `SystemReader.measure`.
public final class Pulse {
    public struct Beat: Equatable, Sendable {
        /// 0...1 across all cores.
        public var busy: Double
        /// Bytes per second between memory and the disk.
        public var swap: Double
        public init(busy: Double, swap: Double) { self.busy = busy; self.swap = swap }
    }
    private var ticks = SystemReader.cpuTicks(), pages = SystemReader.swapPages(), time = DispatchTime.now()
    public init() {}

    public func beat() -> Beat? {
        let t = SystemReader.cpuTicks(), p = SystemReader.swapPages(), now = DispatchTime.now()
        defer { ticks = t; pages = p; time = now }
        guard let a = ticks, let b = t, b.total > a.total, let q = pages, let r = p else { return nil }
        return Beat(busy: (b.busy - a.busy) / (b.total - a.total), swap: max(0, r - q) * Double(vm_kernel_page_size) / max(SystemReader.seconds(time, now), 0.01))
    }
    /// For watching in the background: a handful of counters, and no list of processes.
    public func glance() -> Glance {
        let b = beat(), level: Int32? = SystemReader.sysctl("kern.memorystatus_vm_pressure_level")
        return Glance(pressure: level.flatMap { .init(rawValue: Int($0)) }, busy: b?.busy, swapBytesPerSecond: b?.swap, freeBytes: SystemReader.disk()?.freeBytes, heat: SystemReader.heat())
    }
    public static func disk() -> Measurements.Disk? { SystemReader.disk() }
    public static func heat() -> Measurements.Heat? { SystemReader.heat() }
}

import Diagnosis
import Foundation

/// Quick live readings to draw while a check runs. The answer itself comes from `SystemReader.measure`.
public final class Pulse {
    public struct Beat: Equatable, Sendable {
        /// 0...1 across all cores.
        public var busy: Double
        /// Bytes per second between memory and the disk.
        public var swap: Double
        public init(busy: Double, swap: Double) {
            self.busy = busy
            self.swap = swap
        }
    }
    private var lastTicks = SystemReader.cpuTicks()
    private var lastPages = SystemReader.swapPages()
    private var lastTime = DispatchTime.now()
    public init() {}

    /// What happened since the last beat.
    public func beat() -> Beat? {
        let ticks = SystemReader.cpuTicks()
        let pages = SystemReader.swapPages()
        let now = DispatchTime.now()
        defer {
            lastTicks = ticks
            lastPages = pages
            lastTime = now
        }
        guard let ticks, let lastTicks, ticks.total > lastTicks.total, let pages, let lastPages
        else { return nil }
        let bytes = max(0, pages - lastPages) * Double(vm_kernel_page_size)
        return Beat(
            busy: (ticks.busy - lastTicks.busy) / (ticks.total - lastTicks.total),
            swap: bytes / max(SystemReader.seconds(lastTime, now), 0.01))
    }
    /// For watching in the background: a handful of counters, and no list of processes.
    public func glance() -> Glance {
        let beat = beat()
        return Glance(
            pressure: SystemReader.memoryPressure(), busy: beat?.busy, swapBytesPerSecond: beat?.swap,
            freeBytes: SystemReader.disk()?.freeBytes, heat: SystemReader.heat())
    }
    public static func disk() -> Measurements.Disk? { SystemReader.disk() }
    public static func heat() -> Measurements.Heat? { SystemReader.heat() }
}

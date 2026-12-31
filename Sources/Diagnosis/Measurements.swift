import Foundation

/// One look at the computer: what `SystemReader` fills in and the rules read.
/// Everything is optional. `nil` means "could not read it", which the rules must never treat as "fine".
public struct Measurements: Codable, Equatable, Sendable {
    public var memory: Memory?
    public var cpu: CPU?
    public var apps: [AppUsage]?
    public var disk: Disk?
    public var heat: Heat?
    public var lowPowerMode: Bool?
    public var uptimeDays: Double?
    /// Third-party background helpers registered to start by themselves.
    public var startupHelpers: Int?
    public var machine: Machine?
    /// How long the check watched the computer.
    public var seconds: Double

    public init(
        memory: Memory? = nil, cpu: CPU? = nil, apps: [AppUsage]? = nil, disk: Disk? = nil,
        heat: Heat? = nil, lowPowerMode: Bool? = nil, uptimeDays: Double? = nil,
        startupHelpers: Int? = nil, machine: Machine? = nil, seconds: Double = 6
    ) {
        self.memory = memory
        self.cpu = cpu
        self.apps = apps
        self.disk = disk
        self.heat = heat
        self.lowPowerMode = lowPowerMode
        self.uptimeDays = uptimeDays
        self.startupHelpers = startupHelpers
        self.machine = machine
        self.seconds = seconds
    }

    public struct Memory: Codable, Equatable, Sendable {
        public enum Pressure: Int, Codable, Sendable { case normal = 1, warning = 2, critical = 4 }
        public var totalBytes: Double
        /// macOS's own verdict.
        public var pressure: Pressure?
        public var swapUsedBytes: Double?
        /// Traffic between memory and the disk's swap space, in and out together.
        /// The middle one of several short looks.
        public var swapBytesPerSecond: Double?
        public init(
            totalBytes: Double, pressure: Pressure? = .normal, swapUsedBytes: Double? = 0,
            swapBytesPerSecond: Double? = 0
        ) {
            self.totalBytes = totalBytes
            self.pressure = pressure
            self.swapUsedBytes = swapUsedBytes
            self.swapBytesPerSecond = swapBytesPerSecond
        }
    }

    public struct CPU: Codable, Equatable, Sendable {
        public var cores: Int
        /// 0...1 across all cores.
        public var busy: Double
        public init(cores: Int, busy: Double) {
            self.cores = cores
            self.busy = busy
        }
    }

    public struct AppUsage: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case app, browser, system, indexing, tool }
        public var name: String
        public var kind: Kind
        /// Set only for ordinary open apps that can be asked to quit.
        public var bundleID: String?
        /// 1.0 = one core fully used.
        public var coresUsed: Double
        public var memoryBytes: Double
        /// Browser page processes (tabs, frames, extensions). Not the same as a tab count.
        public var pageProcesses: Int
        /// The part of it doing most of the work, when one part is.
        public var hardest: Worker?
        public init(
            name: String, kind: Kind = .app, bundleID: String? = nil, coresUsed: Double = 0,
            memoryBytes: Double = 0, pageProcesses: Int = 0, hardest: Worker? = nil
        ) {
            self.hardest = hardest
            self.name = name
            self.kind = kind
            self.bundleID = bundleID
            self.coresUsed = coresUsed
            self.memoryBytes = memoryBytes
            self.pageProcesses = pageProcesses
        }
    }

    /// One process, now and over its whole life.
    /// This tells a short burst from something that has been busy for hours.
    public struct Worker: Codable, Equatable, Sendable {
        public var coresUsed: Double
        /// Processor time since it started.
        public var totalCoreSeconds: Double
        public var openSeconds: Double
        /// `openSeconds` without the time the Mac may have been asleep.
        public var awakeSeconds: Double
        public init(coresUsed: Double, totalCoreSeconds: Double, openSeconds: Double, awakeSeconds: Double) {
            self.coresUsed = coresUsed
            self.totalCoreSeconds = totalCoreSeconds
            self.openSeconds = openSeconds
            self.awakeSeconds = awakeSeconds
        }
    }

    public struct Disk: Codable, Equatable, Sendable {
        public var totalBytes: Double
        /// Space macOS can offer, counting files it may clear by itself. This is what Finder shows.
        public var freeBytes: Double
        public init(totalBytes: Double, freeBytes: Double) {
            self.totalBytes = totalBytes
            self.freeBytes = freeBytes
        }
    }

    public enum Heat: String, Codable, Sendable { case normal, warm, hot, critical }

    public struct Machine: Codable, Equatable, Sendable {
        public var chip: String
        public var isIntel: Bool
        public init(chip: String, isIntel: Bool) {
            self.chip = chip
            self.isIntel = isIntel
        }
    }
}

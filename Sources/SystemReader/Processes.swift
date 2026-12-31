import AppKit
import Darwin
import Diagnosis

/// Which programs are running, and how much each app uses with all its helpers counted in.
extension SystemReader {
    struct Proc {
        var pid: Int32
        var cpuSeconds: Double
        var residentBytes: Double
        var openSeconds: Double
        var path: String
    }

    // MARK: - The list

    /// `ps` ships with macOS and may read every process; an ordinary app may only read its own user's.
    static func processes() -> [Int32: Proc]? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["-axo", "pid=,time=,rss=,etime=,comm="]
        task.environment = ["LC_ALL": "C"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let list = String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap(parse)
        return list.isEmpty ? nil : Dictionary(list.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// One line of `ps`: "  123   0:01.50  20480   01:02:03 /Applications/A.app/Contents/MacOS/A".
    static func parse(_ line: Substring) -> Proc? {
        let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard parts.count == 5, let pid = Int32(parts[0]), let kilobytes = Double(parts[2]) else {
            return nil
        }
        return Proc(
            pid: pid, cpuSeconds: cpuTime(parts[1]), residentBytes: kilobytes * 1024,
            openSeconds: cpuTime(parts[3]), path: parts[4].trimmingCharacters(in: .whitespaces))
    }

    /// "12:34.56" or "1-02:03:04" to seconds.
    static func cpuTime(_ text: Substring) -> Double {
        let days = text.split(separator: "-")
        let clock = days.last!.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        return clock + (days.count == 2 ? (Double(days[0]) ?? 0) * 86_400 : 0)
    }

    /// The "Memory" figure Activity Monitor shows. Only readable for this user's processes.
    static func footprint(_ pid: Int32) -> Double? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? Double(info.ri_phys_footprint) : nil
    }

    // MARK: - What each one is

    static let indexers: Set<String> = [
        "mds", "mds_stores", "mdworker", "mdworker_shared", "mdbulkimport", "photoanalysisd",
        "mediaanalysisd", "photolibraryd",
    ]
    static let neverQuit: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver",
    ]
    static let partsOfMacOS = [
        "/System/", "/usr/libexec", "/usr/sbin", "/sbin", "/Library/Apple",
    ]

    /// A process of a browser that shows a page, a frame or an extension.
    static func isPage(_ path: String) -> Bool {
        let file = path.split(separator: "/").last ?? ""
        return file.contains("Renderer") || file.contains("Web Content") || file == "plugin-container"
    }

    /// "/Applications/A.app/…/B Helper.app/…" → "/Applications/A.app".
    /// That way helpers count towards their app.
    static func outerApp(_ path: String) -> String? {
        path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }

    private static func kind(
        file: String, path: String, bundle: String?, id: String?
    ) -> Measurements.AppUsage.Kind {
        if indexers.contains(file) { return .indexing }
        if let id, Diagnosis.browsers.contains(id) { return .browser }
        if bundle?.hasPrefix("/System/Applications") == true { return .app }
        if partsOfMacOS.contains(where: path.hasPrefix) { return .system }
        return bundle == nil ? .tool : .app
    }

    // MARK: - Added up for each app

    /// `before` and `after` are two lists, `elapsed` seconds apart.
    static func usage(
        from before: [Int32: Proc], to after: [Int32: Proc], elapsed: Double
    ) -> [Measurements.AppUsage] {
        let running = runningApps()
        let asleep = secondsAsleep()
        var groups: [String: Measurements.AppUsage] = [:]

        for process in after.values where !isLapDoc(process) {
            let file = lastPart(process.path)
            let bundle = outerApp(process.path)
            let app = bundle.flatMap { running[$0] }
            let id = app?.bundleIdentifier
            let key = bundle ?? file
            let bundleName = bundle.map {
                ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
            }
            let kind = kind(file: file, path: process.path, bundle: bundle, id: id)
            var usage = groups[key] ?? .init(name: app?.localizedName ?? bundleName ?? file, kind: kind)

            if let app, let id, app.activationPolicy == .regular, !neverQuit.contains(id) {
                usage.bundleID = id
            }
            let cpuBefore = before[process.pid]?.cpuSeconds ?? process.cpuSeconds
            let cores = max(0, process.cpuSeconds - cpuBefore) / elapsed
            usage.coresUsed += cores
            if cores > usage.hardest?.coresUsed ?? 0 {
                usage.hardest = .init(
                    coresUsed: cores, totalCoreSeconds: process.cpuSeconds, openSeconds: process.openSeconds,
                    awakeSeconds: max(0, process.openSeconds - asleep))
            }
            usage.memoryBytes += footprint(process.pid) ?? process.residentBytes
            if kind == .browser, isPage(process.path) { usage.pageProcesses += 1 }
            groups[key] = usage
        }
        return groups.values.map { usage in
            // One part says nothing about the whole when the work is spread over many.
            var usage = usage
            if (usage.hardest?.coresUsed ?? 0) < usage.coresUsed * 0.6 { usage.hardest = nil }
            return usage
        }
    }

    private static func lastPart(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Not itself, not the `ps` it started, nor another copy of itself.
    private static func isLapDoc(_ process: Proc) -> Bool {
        let ownApp = Bundle.main.bundlePath
        if process.pid == getpid() { return true }
        if ownApp.hasSuffix(".app"), process.path.hasPrefix(ownApp) { return true }
        return ["ps", ProcessInfo.processInfo.processName].contains(lastPart(process.path))
    }

    /// Open apps by their path. Tools can start hidden copies of an app; prefer the one the person sees.
    private static func runningApps() -> [String: NSRunningApplication] {
        var running: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let path = app.bundleURL?.path, running[path]?.activationPolicy != .regular {
                running[path] = app
            }
        }
        return running
    }

    /// How long the Mac has slept since it started. `systemUptime` stands still while it sleeps.
    private static func secondsAsleep() -> Double {
        guard let started = startTime() else { return .infinity }
        return max(0, Date().timeIntervalSince1970 - started - ProcessInfo.processInfo.systemUptime)
    }
}

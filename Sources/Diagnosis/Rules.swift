import Foundation

/// The rules. Each looks at the readings and gives a finding, or `nil` when there is nothing to say.
///
/// A weight goes from 0 to 100. From `Limit.problem` (40) it is a problem, from 60 the bunny looks sick,
/// from 85 very sick. `diagnose` in Diagnoser.swift runs them all.
extension Diagnoser {

    // MARK: - Memory

    static func memoryFinding(_ m: Measurements) -> Finding? {
        guard let memory = m.memory else { return nil }
        let moving = memory.swapBytesPerSecond ?? 0
        let movesALot = moving >= Limit.swapHeavy
        let movesSome = moving >= Limit.swapSome

        let weight: Int
        let confidence: Confidence
        switch memory.pressure {
        case .critical?: (weight, confidence) = (95, .sure)
        case .warning? where movesALot: (weight, confidence) = (90, .sure)
        case .warning? where movesSome: (weight, confidence) = (75, .likely)
        case .warning?: (weight, confidence) = (62, .likely)
        case _ where movesALot: (weight, confidence) = (80, .likely)
        case _ where movesSome: (weight, confidence) = (50, .maybe)
        default: return oldSwapFinding(memory)
        }

        let isShort = (memory.pressure ?? .normal) != .normal
        let certain = isShort || movesALot
        let needs = certain ? "needs" : "seems to need"
        var evidence = ["This Mac has \(gib(memory.totalBytes)) of memory, and what's open \(needs) more."]
        if movesSome {
            evidence.append(
                "It is moving about \(mb(moving)) every second between memory and the disk, "
                    + "which is much slower.")
        }
        if memory.pressure == .normal {
            evidence.append("macOS says memory is still coping, so I'm less certain.")
        }
        if !movesSome, isShort {
            evidence.append("macOS itself reports that memory is running short.")
        }

        var fix = Fix(
            .openActivityMonitor, "See what's using memory",
            "Opens Activity Monitor. Choose the Memory tab to see the biggest apps. "
                + "Nothing is closed for you.")
        var blamed: Finding.Culprit?
        if let app = biggestInMemory(m, memory) {
            let amount = gib(app.memoryBytes)
            blamed = .init(app, uses: "\(amount) of memory")
            if let id = app.bundleID {
                evidence.append("The biggest open app is \(app.name), using about \(amount).")
                fix = quit(app.name, id)
            } else {
                evidence.append("A program called \(app.name) is using the most, about \(amount).")
            }
        }
        let title =
            !certain
            ? "Memory may be running short"
            : movesALot || memory.pressure == .critical ? "Memory is full" : "Memory is running short"
        return Finding(
            cause: .memoryFull, title: title, evidence: evidence,
            confidence: confidence, weight: weight, fix: fix, app: blamed)
    }

    /// Old swap alone is not a problem: macOS leaves unused things on the disk on purpose.
    private static func oldSwapFinding(_ memory: Measurements.Memory) -> Finding? {
        let used = memory.swapUsedBytes ?? 0
        guard used >= memory.totalBytes * 0.5 else { return nil }
        return Finding(
            cause: .memoryFull, title: "Memory filled up earlier",
            evidence: [
                "\(gib(used)) was moved from memory to the disk at some point.",
                "It isn't causing trouble right now.",
            ],
            confidence: .maybe, weight: 25,
            fix: Fix(.advice, "Close apps you have finished with.", ""))
    }

    /// The app to name, if it is big enough. Something without a window may be the bigger user:
    /// then that is the one to name, rather than an app that isn't to blame.
    private static func biggestInMemory(
        _ m: Measurements, _ memory: Measurements.Memory
    ) -> Measurements.AppUsage? {
        let apps = m.apps ?? []
        let bigEnough = max(0.75 * GiB, memory.totalBytes * 0.1)
        let open = apps.filter { $0.bundleID != nil }.max { $0.memoryBytes < $1.memoryBytes }
        let hidden = apps.filter { $0.bundleID == nil && $0.kind != .system && $0.kind != .indexing }
            .max { $0.memoryBytes < $1.memoryBytes }
        if let hidden, hidden.memoryBytes >= bigEnough, hidden.memoryBytes > (open?.memoryBytes ?? 0) {
            return hidden
        }
        if let open, open.memoryBytes >= bigEnough { return open }
        return nil
    }

    /// Only used when memory is already the trouble.
    static func smallMemoryFinding(_ m: Measurements, sureness: Confidence) -> Finding? {
        guard let memory = m.memory, memory.totalBytes <= 8.5 * GiB else { return nil }
        return Finding(
            cause: .smallMemory, title: "This Mac is small for what's open",
            evidence: [
                "It has \(gib(memory.totalBytes)) of memory, which can't be added to later on most Macs.",
                "It should be quicker with fewer things open at once.",
            ],
            confidence: min(.likely, sureness), weight: 38,
            fix: Fix(.advice, "Keep fewer apps and tabs open at the same time.", ""))
    }

    // MARK: - Processor

    static func cpuFindings(_ m: Measurements) -> [Finding] {
        guard let cpu = m.cpu, cpu.cores > 0 else { return [] }
        let busiest = (m.apps ?? []).filter { $0.kind != .indexing }.sorted { $0.coresUsed > $1.coresUsed }
        var found: [Finding] = []

        if let app = busiest.first(where: { $0.kind != .system }), let finding = busyAppFinding(app, cpu) {
            found.append(finding)
        }
        if let part = busiest.first(where: { $0.kind == .system }),
            let finding = systemBusyFinding(part, cpu)
        {
            found.append(finding)
        }

        let look = Fix(
            .openActivityMonitor, "See what's running",
            "Opens Activity Monitor with everything that's running. Nothing is closed for you.")
        if cpu.busy >= Limit.cpuHigh, !found.contains(where: { $0.weight >= 48 }) {
            found.append(
                Finding(
                    cause: .busyOverall, title: "Too many things are running at once",
                    evidence: ["The processor is \(percent(cpu.busy)) busy, and no single app stands out."],
                    confidence: .likely, weight: 60, fix: look))
        }
        if found.isEmpty, cpu.busy >= Limit.cpuBusy {
            let use = "It is \(percent(cpu.busy)) busy, shared between many things."
            found.append(
                Finding(
                    cause: .busyOverall, title: "The processor is fairly busy",
                    evidence: [use + " There is still some room."],
                    confidence: .maybe, weight: 30, fix: look))
        }
        return found
    }

    private static func busyAppFinding(_ app: Measurements.AppUsage, _ cpu: Measurements.CPU) -> Finding? {
        let share = app.coresUsed / Double(cpu.cores)
        let weight: Int
        if share >= 0.5 {
            weight = 78
        } else if share >= 0.25 {
            weight = cpu.busy >= Limit.cpuBusy ? 58 : 42
        } else if app.coresUsed >= 0.9 {
            weight = 25  // one core kept busy: worth a note
        } else {
            return nil
        }

        let isMild = weight < Limit.problem
        let who = app.kind == .tool ? "A program called \(app.name)" : app.name
        let long = app.hardest.flatMap(howLong)
        let use = "\(percent(share)) of"
        var evidence = ["It is using about \(use) this Mac's processing power."]
        if let long { evidence.append(long) }
        evidence.append(
            isMild
                ? "There is plenty left for other apps, but it will use more battery."
                : "That's fine if you asked it to do something big.")
        let look = Fix(
            .openActivityMonitor, "Look at it in Activity Monitor",
            "Opens Activity Monitor, where \(app.name) is listed. Nothing is closed for you.")
        return Finding(
            cause: .busyApp,
            title: isMild ? "\(who) is working hard" : "\(who) is using a lot of the processor",
            evidence: evidence, confidence: weight >= 78 ? .sure : .likely, weight: weight,
            fix: app.bundleID.map { quit(app.name, $0) } ?? look,
            app: .init(app, uses: "\(use) the processor", howLong: long))
    }

    private static func systemBusyFinding(
        _ part: Measurements.AppUsage, _ cpu: Measurements.CPU
    ) -> Finding? {
        let share = part.coresUsed / Double(cpu.cores)
        guard share >= 0.25 else { return nil }
        return Finding(
            cause: .systemBusy, title: "macOS is busy with its own work",
            evidence: [
                "A part of macOS called \(part.name) is using about \(percent(share)) of the processor.",
                "This usually passes.",
            ],
            confidence: .maybe, weight: cpu.busy >= Limit.cpuBusy ? 48 : 30,
            fix: Fix(.advice, "Give it a few minutes, then check again.", ""))
    }

    /// Busy just now, or for a long time? Only says so when the numbers are clear. Sleep makes the average
    /// look lower, so "a long time" has to hold with sleep counted, and "just now" has to hold without it.
    static func howLong(_ worker: Measurements.Worker) -> String? {
        guard worker.coresUsed >= 0.5, worker.openSeconds > 0 else { return nil }
        if worker.openSeconds < 3 * 60 {
            return "It only started in the last few minutes, so this may pass."
        }
        guard worker.openSeconds >= 10 * 60 else { return nil }
        if worker.totalCoreSeconds / worker.openSeconds >= worker.coresUsed * 0.7 {
            return "It has been about this busy for most of the \(time(worker.openSeconds)) since it started."
        }
        if worker.awakeSeconds >= 10 * 60,
            worker.totalCoreSeconds / worker.awakeSeconds < worker.coresUsed * 0.2
        {
            return "It is usually much quieter than this, so it may be a short burst."
        }
        return nil
    }

    static func oldChipFinding(_ m: Measurements) -> Finding? {
        let isWorkingHard = (m.cpu?.busy ?? 0) >= Limit.cpuBusy
        guard let machine = m.machine, machine.isIntel, isWorkingHard else { return nil }
        return Finding(
            cause: .oldChip, title: "The processor is an older kind",
            evidence: [
                "It has an Intel chip. Apple's last new Intel laptops came out in 2020.",
                "It is working hard right now, so newer, heavier apps will feel slow.",
            ],
            confidence: .likely, weight: 38,
            fix: Fix(.advice, "Use lighter apps where you can.", ""))
    }

    // MARK: - Browser and disk

    static func browserFinding(_ m: Measurements, memoryTrouble: Bool) -> Finding? {
        let browsers = m.apps?.filter { $0.kind == .browser }
        guard let browser = browsers?.max(by: { $0.memoryBytes < $1.memoryBytes }) else { return nil }
        let total = m.memory?.totalBytes ?? .infinity
        let isBig = browser.memoryBytes >= 2 * GiB && browser.memoryBytes >= total * 0.3
        guard browser.pageProcesses >= 40 || isBig else { return nil }
        return Finding(
            cause: .browserHeavy, title: "\(browser.name) has a lot open",
            evidence: [
                "It is running \(browser.pageProcesses) page processes for tabs and extensions, "
                    + "using about \(gib(browser.memoryBytes)) of memory."
            ],
            confidence: memoryTrouble ? .likely : .maybe, weight: memoryTrouble ? 55 : 20,
            fix: Fix(.advice, "Close tabs you don't need in \(browser.name).", ""), app: .init(browser))
    }

    static func diskFinding(_ disk: Measurements.Disk, memoryTrouble: Bool) -> Finding? {
        let weight: Int
        let confidence: Confidence
        if disk.freeBytes < 1.5 * GB {
            (weight, confidence) = (85, .sure)
        } else if disk.freeBytes < Limit.diskTiny {
            (weight, confidence) = (68, .likely)
        } else if disk.freeBytes < Limit.diskLow, disk.freeBytes / disk.totalBytes < 0.1 {
            (weight, confidence) = (45, .maybe)
        } else {
            return nil
        }
        return Finding(
            cause: .diskFull, title: "The disk is almost full",
            evidence: [
                "\(gb(disk.freeBytes)) is free out of \(gb(disk.totalBytes)).",
                memoryTrouble
                    ? "macOS uses that space when memory runs short, so the two can add up."
                    : "macOS needs free space to work, and updates may fail.",
            ],
            confidence: confidence, weight: weight,
            fix: Fix(
                .openStorage, "Open Storage settings",
                "Opens System Settings at Storage, which shows what takes up space. "
                    + "You decide what to remove."))
    }

    // MARK: - Heat, battery and background work

    static func heatFinding(_ m: Measurements) -> Finding? {
        guard let heat = m.heat, heat != .normal else { return nil }
        let advice = Fix(.advice, "Put it on a hard, flat surface and let it cool.", "")
        if heat == .warm {
            return Finding(
                cause: .hot, title: "It's a little warm",
                evidence: ["macOS reports slight warmth. This is normal during heavy work."],
                confidence: .maybe, weight: 20, fix: advice)
        }
        return Finding(
            cause: .hot, title: "It's hot, so it slowed itself down",
            evidence: ["macOS reports high heat. It slows the processor to cool down."],
            confidence: .sure, weight: heat == .critical ? 95 : 82, fix: advice)
    }

    static func lowPowerFinding(_ m: Measurements) -> Finding? {
        guard m.lowPowerMode == true else { return nil }
        return Finding(
            cause: .lowPower, title: "Low Power Mode is on",
            evidence: ["macOS slows the processor in this mode to save battery."],
            confidence: .likely, weight: (m.cpu?.busy ?? 0) >= Limit.cpuBusy ? 60 : 45,
            fix: Fix(
                .openBattery, "Open Battery settings",
                "Opens System Settings at Battery. You can turn Low Power Mode off there. "
                    + "The battery will run down faster."))
    }

    static func indexingFinding(_ m: Measurements) -> Finding? {
        guard let apps = m.apps else { return nil }
        let used = apps.filter { $0.kind == .indexing }.reduce(0) { $0 + $1.coresUsed }
        guard used >= 0.5 else { return nil }
        let share = used / Double(max(m.cpu?.cores ?? 8, 1))
        return Finding(
            cause: .indexing, title: "macOS is sorting your files or photos",
            evidence: [
                "This background work is using about \(percent(share)) of the processor.",
                "It stops by itself when it's done.",
            ],
            confidence: .likely, weight: share >= 0.25 ? 58 : 42,
            fix: Fix(.advice, "Leave the Mac plugged in and let it finish.", ""))
    }

    static func uptimeFinding(_ m: Measurements, memoryTrouble: Bool) -> Finding? {
        guard let days = m.uptimeDays, days >= 14 else { return nil }
        return Finding(
            cause: .longUptime, title: "It has not restarted in a while",
            evidence: [
                "The last restart was \(Int(days)) days ago.",
                "That is fine on its own, but a restart clears out leftovers.",
            ],
            confidence: .maybe, weight: memoryTrouble ? 35 : days >= 30 ? 25 : 15,
            fix: Fix(
                .advice, "Save your work, then restart from the Apple menu.", "Restarting closes every app."))
    }

    static func startupFinding(_ m: Measurements) -> Finding? {
        guard let helpers = m.startupHelpers, helpers >= 12 else { return nil }
        return Finding(
            cause: .startupHelpers, title: "Many helpers start by themselves",
            evidence: [
                "I found \(helpers) background helpers that other apps have set up.",
                "I can't tell how much each one slows things down.",
            ],
            confidence: .maybe, weight: 20,
            fix: Fix(
                .openLoginItems, "Open Login Items",
                "Opens System Settings at Login Items. You choose what stays on. "
                    + "Nothing is changed for you."))
    }

    // MARK: - The usual step

    static func quit(_ name: String, _ id: String) -> Fix {
        Fix(
            .quitApp(bundleID: id, name: name), "Quit \(name)",
            "This asks \(name) to close, the same as choosing Quit yourself. It may ask you to save first. "
                + "If you still need \(name), close some of its windows or tabs instead.")
    }
}

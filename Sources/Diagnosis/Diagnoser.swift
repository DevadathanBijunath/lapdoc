import Foundation

/// Turns readings into an answer. Pure: same readings in, same answer out.
///
/// The thresholds are judgement calls, kept in one place so they can be argued about.
public enum Diagnoser {
    enum Limit {
        static let problem = 40                        // below this a finding is only a side note
        static let swapHeavy = 20.0 * MB, swapSome = 4.0 * MB   // bytes per second
        static let diskTiny = 5.0 * GB, diskLow = 15.0 * GB
        static let cpuHigh = 0.85, cpuBusy = 0.60
    }
    static let KB = 1_000.0, MB = 1_000_000.0, GB = 1_000_000_000.0, GiB = 1_073_741_824.0

    public static func diagnose(_ m: Measurements) -> Diagnosis {
        var found: [Finding] = [], fine: [String] = [], missing: [String] = []

        // Memory first: several other rules depend on it.
        let memory = memoryFinding(m)
        let memoryTrouble = (memory?.weight ?? 0) >= Limit.problem
        if let memory { found.append(memory) }
        if m.memory == nil || (m.memory?.pressure == nil && m.memory?.swapBytesPerSecond == nil) { missing.append("Memory") }
        else if memory == nil { fine.append("Memory") }

        let cpu = cpuFindings(m)
        found += cpu
        if m.cpu == nil { missing.append("Processor") }
        else if cpu.isEmpty { fine.append("Processor") }
        if m.apps == nil { missing.append("Open apps") }

        if let f = browserFinding(m, memoryTrouble: memoryTrouble) { found.append(f) }

        if let d = m.disk, d.totalBytes > 0 {
            if let f = diskFinding(d, memoryTrouble: memoryTrouble) { found.append(f) } else { fine.append("Disk space") }
        } else { missing.append("Disk space") }

        switch m.heat {
        case nil: missing.append("Heat")
        case .normal: fine.append("Heat")
        case let heat?: found.append(heatFinding(heat))
        }

        switch m.lowPowerMode {
        case nil: missing.append("Power mode")
        case false?: fine.append("Power mode")
        case true?: found.append(Finding(
            cause: .lowPower, title: "Low Power Mode is on",
            evidence: ["macOS slows the processor in this mode to save battery."],
            confidence: .likely, weight: (m.cpu?.busy ?? 0) >= Limit.cpuBusy ? 60 : 45,
            fix: Fix(.openBattery, "Open Battery settings", "Opens System Settings at Battery. You can turn Low Power Mode off there. The battery will run down faster.")))
        }

        if let f = indexingFinding(m) { found.append(f) } else if m.apps != nil { fine.append("Search and photo indexing") }

        if let days = m.uptimeDays {
            if days >= 14 {
                found.append(Finding(
                    cause: .longUptime, title: "It has not restarted in a while",
                    evidence: ["The last restart was \(Int(days)) days ago.", "That is fine on its own, but a restart clears out leftovers."],
                    confidence: .maybe, weight: memoryTrouble ? 35 : (days >= 30 ? 25 : 15),
                    fix: Fix(.advice, "Save your work, then restart from the Apple menu.", "Restarting closes every app.")))
            }
        } else { missing.append("Last restart") }

        if let n = m.startupHelpers, n >= 12 {
            found.append(Finding(
                cause: .startupHelpers, title: "Many helpers start by themselves",
                evidence: ["I found \(n) background helpers that other apps have set up.", "I can't tell how much each one slows things down."],
                confidence: .maybe, weight: 20,
                fix: Fix(.openLoginItems, "Open Login Items", "Opens System Settings at Login Items. You choose what stays on. Nothing is changed for you.")))
        } else if m.startupHelpers == nil { missing.append("Startup helpers") }

        // Hardware is only ever blamed when it is visibly the limit right now.
        if let mem = m.memory, memoryTrouble, mem.totalBytes <= 8.5 * GiB {
            found.append(Finding(
                cause: .smallMemory, title: "This Mac is small for what's open",
                evidence: ["It has \(gib(mem.totalBytes)) of memory, which can't be added to later on most Macs.", "It should be quicker with fewer things open at once."],
                confidence: min(.likely, memory?.confidence ?? .maybe), weight: 38,
                fix: Fix(.advice, "Keep fewer apps and tabs open at the same time.", "")))
        }
        if let machine = m.machine, machine.isIntel, (m.cpu?.busy ?? 0) >= Limit.cpuBusy {
            found.append(Finding(
                cause: .oldChip, title: "The processor is an older kind",
                evidence: ["It has an Intel chip. Apple's last new Intel laptops came out in 2020.", "It is working hard right now, so newer, heavier apps will feel slow."],
                confidence: .likely, weight: 38,
                fix: Fix(.advice, "Use lighter apps where you can.", "")))
        }

        found.sort { ($0.weight, $0.confidence, $1.cause.rawValue) > ($1.weight, $1.confidence, $0.cause.rawValue) }
        var result = answer(found: found, fine: fine, missing: missing, m: m)
        if result.verdict != .unsure { result.pile = pile(m, disk: found.first { $0.cause == .diskFull }, diskLeads: found.first?.cause == .diskFull) }
        return result
    }

    // MARK: - The answer

    static func answer(found: [Finding], fine: [String], missing: [String], m: Measurements) -> Diagnosis {
        if let lead = found.first, lead.weight >= Limit.problem {
            let mood: Mood = lead.weight >= 85 ? .verySick : lead.weight >= 60 ? .sick : .tired
            return Diagnosis(verdict: .problem, mood: mood, headline: lead.title, detail: lead.evidence.joined(separator: " "),
                             lead: lead, others: Array(found.dropFirst()), checkedAndFine: fine, couldNotCheck: missing)
        }
        // Without memory and processor readings there is no basis for "all good".
        if missing.contains("Memory") || missing.contains("Processor") {
            return Diagnosis(verdict: .unsure, mood: .sleeping, headline: "I'm not sure",
                             detail: "I couldn't read enough to give you an honest answer. I found nothing wrong in the parts I could check.",
                             lead: nil, others: found, checkedAndFine: fine, couldNotCheck: missing)
        }
        return Diagnosis(verdict: .healthy, mood: .healthy, headline: "Nothing is wrong right now",
                         detail: "I watched for \(Int(m.seconds.rounded())) seconds and saw nothing slowing this Mac. If it feels slow later, check again while it's happening.",
                         lead: nil, others: found, checkedAndFine: fine, couldNotCheck: missing)
    }

    // MARK: - Rules

    static func memoryFinding(_ m: Measurements) -> Finding? {
        guard let mem = m.memory else { return nil }
        let rate = mem.swapBytesPerSecond ?? 0, used = mem.swapUsedBytes ?? 0
        let heavy = rate >= Limit.swapHeavy, some = rate >= Limit.swapSome
        let weight: Int, confidence: Confidence
        switch mem.pressure {
        case .critical?: (weight, confidence) = (95, .sure)
        case .warning? where heavy: (weight, confidence) = (90, .sure)
        case .warning? where some: (weight, confidence) = (75, .likely)
        case .warning?: (weight, confidence) = (62, .likely)
        case _ where heavy: (weight, confidence) = (80, .likely)
        case _ where some: (weight, confidence) = (50, .maybe)
        default:
            // Old swap alone is not a problem: macOS leaves unused things there on purpose.
            guard used >= mem.totalBytes * 0.5 else { return nil }
            return Finding(cause: .memoryFull, title: "Memory filled up earlier",
                evidence: ["\(gib(used)) was moved from memory to the disk at some point.", "It isn't causing trouble right now."],
                confidence: .maybe, weight: 25,
                fix: Fix(.advice, "Close apps you have finished with.", ""))
        }

        let certain = (mem.pressure ?? .normal) != .normal || heavy
        var evidence = ["This Mac has \(gib(mem.totalBytes)) of memory, and what's open \(certain ? "needs" : "seems to need") more."]
        if some { evidence.append("It is moving about \(mb(rate)) every second between memory and the disk, which is much slower.") }
        if mem.pressure == .normal { evidence.append("macOS says memory is still coping, so I'm less certain.") }
        if !some, let p = mem.pressure, p != .normal { evidence.append("macOS itself reports that memory is running short.") }

        let biggest = (m.apps ?? []).filter { $0.bundleID != nil }.max { $0.memoryBytes < $1.memoryBytes }
        var fix = Fix(.openActivityMonitor, "See what's using memory", "Opens Activity Monitor. Choose the Memory tab to see the biggest apps. Nothing is closed for you.")
        var blamed: Finding.Culprit?
        // Something without a window may be the bigger user. Say so rather than point at the wrong app.
        let hidden = (m.apps ?? []).filter { $0.bundleID == nil && $0.kind != .system && $0.kind != .indexing }.max { $0.memoryBytes < $1.memoryBytes }
        if let hidden, hidden.memoryBytes >= max(0.75 * GiB, mem.totalBytes * 0.1), hidden.memoryBytes > (biggest?.memoryBytes ?? 0) {
            evidence.append("A program called \(hidden.name) is using the most, about \(gib(hidden.memoryBytes)).")
            blamed = .init(hidden, uses: "\(gib(hidden.memoryBytes)) of memory")
        } else if let app = biggest, let id = app.bundleID, app.memoryBytes >= max(0.75 * GiB, mem.totalBytes * 0.1) {
            evidence.append("The biggest open app is \(app.name), using about \(gib(app.memoryBytes)).")
            fix = quit(app.name, id)
            blamed = .init(app, uses: "\(gib(app.memoryBytes)) of memory")
        }
        return Finding(cause: .memoryFull, title: !certain ? "Memory may be running short" : heavy || mem.pressure == .critical ? "Memory is full" : "Memory is running short",
                       evidence: evidence, confidence: confidence, weight: weight, fix: fix, app: blamed)
    }

    static func cpuFindings(_ m: Measurements) -> [Finding] {
        guard let cpu = m.cpu, cpu.cores > 0 else { return [] }
        var out: [Finding] = []
        let cores = Double(cpu.cores)
        let apps = (m.apps ?? []).filter { $0.kind != .indexing }.sorted { $0.coresUsed > $1.coresUsed }

        if let top = apps.first(where: { $0.kind != .system }) {
            let share = top.coresUsed / cores
            let weight = share >= 0.5 ? 78 : (share >= 0.25 && cpu.busy >= Limit.cpuBusy) ? 58 : share >= 0.25 ? 42 : top.coresUsed >= 0.9 ? 25 : 0
            if weight > 0 {
                let mild = weight < Limit.problem
                let who = top.kind == .tool ? "A program called \(top.name)" : top.name
                out.append(Finding(
                    cause: .busyApp, title: mild ? "\(who) is working hard" : "\(who) is using a lot of the processor",
                    evidence: ["It is using about \(percent(share)) of this Mac's processing power."]
                        + [top.hardest.flatMap(howLong)].compactMap { $0 }
                        + (mild ? ["There is plenty left for other apps, but it will use more battery."] : ["That's fine if you asked it to do something big."]),
                    confidence: weight >= 78 ? .sure : .likely, weight: weight,
                    fix: top.bundleID.map { quit(top.name, $0) }
                        ?? Fix(.openActivityMonitor, "Look at it in Activity Monitor", "Opens Activity Monitor, where \(top.name) is listed. Nothing is closed for you."),
                    app: .init(top, uses: "\(percent(share)) of the processor", howLong: top.hardest.flatMap(howLong))))
            }
        }
        if let top = apps.first(where: { $0.kind == .system }), top.coresUsed / cores >= 0.25 {
            out.append(Finding(
                cause: .systemBusy, title: "macOS is busy with its own work",
                evidence: ["A part of macOS called \(top.name) is using about \(percent(top.coresUsed / cores)) of the processor.", "This usually passes."],
                confidence: .maybe, weight: cpu.busy >= Limit.cpuBusy ? 48 : 30,
                fix: Fix(.advice, "Give it a few minutes, then check again.", "")))
        }
        if cpu.busy >= Limit.cpuHigh, !out.contains(where: { $0.weight >= 48 }) {
            out.append(Finding(
                cause: .busyOverall, title: "Too many things are running at once",
                evidence: ["The processor is \(percent(cpu.busy)) busy, and no single app stands out."],
                confidence: .likely, weight: 60,
                fix: Fix(.openActivityMonitor, "See what's running", "Opens Activity Monitor with everything that's running. Nothing is closed for you.")))
        }
        if out.isEmpty, cpu.busy >= Limit.cpuBusy {
            out.append(Finding(
                cause: .busyOverall, title: "The processor is fairly busy",
                evidence: ["It is \(percent(cpu.busy)) busy, shared between many things. There is still some room."],
                confidence: .maybe, weight: 30,
                fix: Fix(.openActivityMonitor, "See what's running", "Opens Activity Monitor with everything that's running. Nothing is closed for you.")))
        }
        return out
    }

    /// Busy just now, or for a long time? Only says so when the numbers are clear. Sleep makes the average look lower,
    /// so "a long time" has to hold with sleep counted, and "just now" has to hold without it.
    static func howLong(_ w: Measurements.Worker) -> String? {
        guard w.coresUsed >= 0.5, w.openSeconds > 0 else { return nil }
        if w.openSeconds < 3 * 60 { return "It only started in the last few minutes, so this may pass." }
        guard w.openSeconds >= 10 * 60 else { return nil }
        if w.totalCoreSeconds / w.openSeconds >= w.coresUsed * 0.7 { return "It has been about this busy for most of the \(time(w.openSeconds)) since it started." }
        if w.awakeSeconds >= 10 * 60, w.totalCoreSeconds / w.awakeSeconds < w.coresUsed * 0.2 { return "It is usually much quieter than this, so it may be a short burst." }
        return nil
    }
    static func time(_ s: Double) -> String {
        s < 90 * 60 ? "\(Int((s / 60).rounded())) minutes" : s < 36 * 3600 ? "\(Int((s / 3600).rounded())) hours" : "\(Int((s / 86_400).rounded())) days"
    }

    static func browserFinding(_ m: Measurements, memoryTrouble: Bool) -> Finding? {
        guard let b = m.apps?.filter({ $0.kind == .browser }).max(by: { $0.memoryBytes < $1.memoryBytes }) else { return nil }
        let total = m.memory?.totalBytes ?? .infinity
        guard b.pageProcesses >= 40 || (b.memoryBytes >= 2 * GiB && b.memoryBytes >= total * 0.3) else { return nil }
        return Finding(
            cause: .browserHeavy, title: "\(b.name) has a lot open",
            evidence: ["It is running \(b.pageProcesses) page processes for tabs and extensions, using about \(gib(b.memoryBytes)) of memory."],
            confidence: memoryTrouble ? .likely : .maybe, weight: memoryTrouble ? 55 : 20,
            fix: Fix(.advice, "Close tabs you don't need in \(b.name).", ""), app: .init(b))
    }

    static func diskFinding(_ d: Measurements.Disk, memoryTrouble: Bool) -> Finding? {
        let share = d.freeBytes / d.totalBytes
        let weight: Int
        if d.freeBytes < 1.5 * GB { weight = 85 }
        else if d.freeBytes < Limit.diskTiny { weight = 68 }
        else if d.freeBytes < Limit.diskLow && share < 0.1 { weight = 45 }
        else { return nil }
        return Finding(
            cause: .diskFull, title: "The disk is almost full",
            evidence: ["\(gb(d.freeBytes)) is free out of \(gb(d.totalBytes)).",
                       memoryTrouble ? "macOS uses that space when memory runs short, so the two can add up."
                                     : "macOS needs free space to work, and updates may fail."],
            confidence: weight >= 85 ? .sure : weight >= 60 ? .likely : .maybe, weight: weight,
            fix: Fix(.openStorage, "Open Storage settings", "Opens System Settings at Storage, which shows what takes up space. You decide what to remove."))
    }

    static func heatFinding(_ heat: Measurements.Heat) -> Finding {
        let hot = heat != .warm
        return Finding(
            cause: .hot, title: hot ? "It's hot, so it slowed itself down" : "It's a little warm",
            evidence: [hot ? "macOS reports high heat. It slows the processor to cool down." : "macOS reports slight warmth. This is normal during heavy work."],
            confidence: hot ? .sure : .maybe, weight: heat == .critical ? 95 : hot ? 82 : 20,
            fix: Fix(.advice, "Put it on a hard, flat surface and let it cool.", ""))
    }

    static func indexingFinding(_ m: Measurements) -> Finding? {
        guard let apps = m.apps else { return nil }
        let used = apps.filter { $0.kind == .indexing }.reduce(0) { $0 + $1.coresUsed }
        guard used >= 0.5 else { return nil }
        let share = used / Double(max(m.cpu?.cores ?? 8, 1))
        return Finding(
            cause: .indexing, title: "macOS is sorting your files or photos",
            evidence: ["This background work is using about \(percent(share)) of the processor.", "It stops by itself when it's done."],
            confidence: .likely, weight: share >= 0.25 ? 58 : 42,
            fix: Fix(.advice, "Leave the Mac plugged in and let it finish.", ""))
    }

    static func quit(_ name: String, _ id: String) -> Fix {
        Fix(.quitApp(bundleID: id, name: name), "Quit \(name)",
            "This asks \(name) to close, the same as choosing Quit yourself. It may ask you to save first. If you still need \(name), close some of its windows or tabs instead.")
    }

    // MARK: - Plain numbers

    static func gib(_ b: Double) -> String { trim(b / GiB) + " GB" }        // memory, as macOS counts it
    static func gb(_ b: Double) -> String { trim(b / GB) + " GB" }          // disks, as Finder counts them
    static func mb(_ b: Double) -> String { "\(Int((b / MB).rounded())) MB" }
    static func percent(_ f: Double) -> String { "\(Int((f * 100).rounded()))%" }
    static func trim(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r >= 20 || r == r.rounded() ? "\(Int(r.rounded()))" : String(format: "%.1f", r)
    }
}

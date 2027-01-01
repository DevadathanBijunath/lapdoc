import Foundation

/// Turns readings into an answer. Start here to see how LapDoc decides what is wrong.
///
/// Each rule looks at one thing and gives a `Finding` with a weight, or nothing. The heaviest finding is
/// the answer. The rules are in Rules.swift. Same readings in, same answer out: nothing here reads the Mac.
public enum Diagnoser {
    /// These numbers are judgement calls, kept in one place so they can be argued about.
    enum Limit {
        /// A finding lighter than this is only a side note.
        static let problem = 40
        /// Bytes per second moving between memory and the disk.
        static let swapHeavy = 20.0 * MB
        static let swapSome = 4.0 * MB
        static let diskTiny = 5.0 * GB
        static let diskLow = 15.0 * GB
        static let cpuHigh = 0.85
        static let cpuBusy = 0.60
    }

    public static func diagnose(_ m: Measurements) -> Diagnosis {
        var notes = Notes()

        // Memory first: several other rules depend on it.
        let memory = memoryFinding(m)
        let memoryTrouble = (memory?.weight ?? 0) >= Limit.problem
        let memoryUnknown = m.memory?.pressure == nil && m.memory?.swapBytesPerSecond == nil
        notes.add(memory, "Memory", couldRead: !memoryUnknown)

        notes.add(cpuFindings(m), "Processor", couldRead: m.cpu != nil)
        if m.apps == nil { notes.missing.append("Open apps") }
        notes.add(browserFinding(m, memoryTrouble: memoryTrouble))

        if let disk = m.disk, disk.totalBytes > 0 {
            notes.add(diskFinding(disk, memoryTrouble: memoryTrouble), "Disk space", couldRead: true)
        } else {
            notes.missing.append("Disk space")
        }
        notes.add(heatFinding(m), "Heat", couldRead: m.heat != nil)
        notes.add(lowPowerFinding(m), "Power mode", couldRead: m.lowPowerMode != nil)

        let indexing = indexingFinding(m)
        notes.add(indexing)
        if indexing == nil, m.apps != nil { notes.fine.append("Search and photo indexing") }

        notes.add(uptimeFinding(m, memoryTrouble: memoryTrouble))
        if m.uptimeDays == nil { notes.missing.append("Last restart") }
        notes.add(startupFinding(m))
        if m.startupHelpers == nil { notes.missing.append("Startup helpers") }

        // Hardware is only ever blamed when it is visibly the limit right now.
        if memoryTrouble { notes.add(smallMemoryFinding(m, sureness: memory?.confidence ?? .maybe)) }
        notes.add(oldChipFinding(m))

        // Heaviest first. The name settles a draw, so that the order is always the same.
        notes.found.sort {
            ($0.weight, $0.confidence, $1.cause.rawValue) > ($1.weight, $1.confidence, $0.cause.rawValue)
        }
        var result = conclude(notes, seconds: m.seconds)
        if result.verdict != .unsure {
            result.pile = pile(
                m, disk: notes.found.first { $0.cause == .diskFull },
                diskLeads: notes.found.first?.cause == .diskFull)
        }
        return result
    }

    /// What the rules said, while they run.
    struct Notes {
        var found: [Finding] = []
        var fine: [String] = []
        var missing: [String] = []

        mutating func add(_ finding: Finding?) {
            if let finding { found.append(finding) }
        }
        mutating func add(_ finding: Finding?, _ part: String, couldRead: Bool) {
            add(finding.map { [$0] } ?? [], part, couldRead: couldRead)
        }
        /// A part that could not be read is never called fine.
        mutating func add(_ findings: [Finding], _ part: String, couldRead: Bool) {
            found += findings
            if !couldRead { missing.append(part) } else if findings.isEmpty { fine.append(part) }
        }
    }

    /// The heaviest finding is the answer, if it is heavy enough to be a problem.
    static func conclude(_ notes: Notes, seconds: Double) -> Diagnosis {
        if let lead = notes.found.first, lead.weight >= Limit.problem {
            let mood: Mood = lead.weight >= 85 ? .verySick : lead.weight >= 60 ? .sick : .tired
            return Diagnosis(
                verdict: .problem, mood: mood,
                headline: lead.title,
                detail: lead.evidence.joined(separator: " "),
                lead: lead, others: Array(notes.found.dropFirst()),
                checkedAndFine: notes.fine, couldNotCheck: notes.missing)
        }
        // Without memory and processor readings there is no basis for "all good".
        if notes.missing.contains("Memory") || notes.missing.contains("Processor") {
            return Diagnosis(
                verdict: .unsure, mood: .sleeping,
                headline: "I'm not sure",
                detail: "I couldn't read enough to give you an honest answer. "
                    + "I found nothing wrong in the parts I could check.",
                lead: nil, others: notes.found,
                checkedAndFine: notes.fine, couldNotCheck: notes.missing)
        }
        return Diagnosis(
            verdict: .healthy, mood: .healthy,
            headline: "Nothing is wrong right now",
            detail: "I watched for \(Int(seconds.rounded())) seconds and saw nothing slowing this Mac. "
                + "If it feels slow later, check again while it's happening.",
            lead: nil, others: notes.found,
            checkedAndFine: notes.fine, couldNotCheck: notes.missing)
    }
}

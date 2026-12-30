import Diagnosis
import Foundation
import SwiftUI
import SystemReader

/// Normal launch opens the window. In a terminal, `--print` gives the same answer as text
/// `--json` adds the raw readings, which is handy for bug reports, and `--card file.png` saves the picture.
@main enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--bunny-sheet"), args.indices.contains(i + 1) {
            Task { @MainActor in
                let r = ImageRenderer(content: BunnySheet()); r.scale = 1
                let png = r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
                try? png?.write(to: URL(fileURLWithPath: args[i + 1])); exit(png == nil ? 1 : 0)
            }
            RunLoop.main.run()
        }
        if let i = args.firstIndex(of: "--film"), args.indices.contains(i + 1) {
            Task { @MainActor in exit(Film.save(to: URL(fileURLWithPath: args[i + 1])) ? 0 : 1) }
            RunLoop.main.run()
        }
        guard args.contains("--print") || args.contains("--json") || args.contains("--card") else {
            // Otherwise macOS remembers that the window was closed, and opening LapDoc the next time shows nothing.
            UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")
            return LapDocApp.main()
        }
        Task.detached {
            let m: Measurements
            if let example = Example.named(in: args) { m = example.readings } else { m = await SystemReader.measure() }
            let d = Diagnoser.diagnose(m)
            print(text(d))
            if let i = args.firstIndex(of: "--card"), args.indices.contains(i + 1) {
                let png = await Card(diagnosis: d, machine: Model.describe(m), isExample: Example.named(in: args) != nil).png()
                do { try png?.write(to: URL(fileURLWithPath: args[i + 1])) } catch { print("Couldn't save the picture."); exit(1) }
            }
            if args.contains("--json") {
                let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? e.encode(m) { print(String(decoding: data, as: UTF8.self)) }
            }
            exit(0)
        }
        RunLoop.main.run()      // drawing the card needs a running main loop
    }

    static func text(_ d: Diagnosis) -> String {
        var out = [d.headline]
        if let l = d.lead { out += l.evidence.map { "  " + $0 } + ["  \(l.impact). Fix: \(l.fix.title)"] } else { out.append("  " + d.detail) }
        if !d.others.isEmpty { out.append("\nAlso noticed") }
        for f in d.others { out += ["- \(f.title) (\(f.impact))"] + f.evidence.map { "    " + $0 } + ["    Fix: " + f.fix.title] }
        if !d.checkedAndFine.isEmpty { out.append("\nChecked and fine: " + d.checkedAndFine.joined(separator: ", ")) }
        if !d.couldNotCheck.isEmpty { out.append("Couldn't check: " + d.couldNotCheck.joined(separator: ", ")) }
        return out.joined(separator: "\n")
    }
}

/// Made-up readings for screenshots and design work: `--example memory`. Always labelled in the window.
enum Example: String, CaseIterable {
    case healthy, memory, disk, busy, unsure, several

    static func named(in args: [String]) -> Example? {
        args.firstIndex(of: "--example").flatMap { args.indices.contains($0 + 1) ? Example(rawValue: args[$0 + 1]) : nil }
    }

    /// The same Mac after closing some of its apps.
    func readings(without closed: Set<String>) -> Measurements {
        var m = readings
        m.apps?.removeAll { closed.contains($0.bundleID ?? "") }
        if self == .memory || self == .several, closed.contains("example.browser") { m.memory = .init(totalBytes: 8 * 1_073_741_824, swapUsedBytes: 1e9, swapBytesPerSecond: 0.2e6); m.cpu?.busy = 0.14; m.disk?.freeBytes = 19e9 }
        if self == .busy, closed.contains("example.export") { m.cpu?.busy = 0.12 }
        return m
    }

    var readings: Measurements {
        let gib = 1_073_741_824.0
        var m = Measurements(memory: .init(totalBytes: 8 * gib), cpu: .init(cores: 8, busy: 0.14),
                             apps: [.init(name: "Safari", kind: .browser, bundleID: "example.browser", coresUsed: 0.2, memoryBytes: 1.1 * gib, pageProcesses: 9), .init(name: "Music", bundleID: "example.music", memoryBytes: 0.5 * gib), .init(name: "Notes", bundleID: "example.notes", memoryBytes: 0.3 * gib)],
                             disk: .init(totalBytes: 245e9, freeBytes: 96e9), heat: .normal, lowPowerMode: false, uptimeDays: 4,
                             startupHelpers: 5, machine: .init(chip: "Apple M2", isIntel: false))
        switch self {
        case .healthy: break
        case .memory:
            m.memory = .init(totalBytes: 8 * gib, pressure: .warning, swapUsedBytes: 5 * gib, swapBytesPerSecond: 64e6)
            m.apps = [.init(name: "Safari", kind: .browser, bundleID: "example.browser", coresUsed: 0.6, memoryBytes: 3.2 * gib, pageProcesses: 46), .init(name: "Photos", bundleID: "example.photos", memoryBytes: 1.2 * gib),
                      .init(name: "Music", bundleID: "example.music", memoryBytes: 0.7 * gib), .init(name: "Messages", bundleID: "example.messages", memoryBytes: 0.5 * gib)]
            m.disk = .init(totalBytes: 245e9, freeBytes: 11e9); m.uptimeDays = 23
        case .disk: m.disk = .init(totalBytes: 245e9, freeBytes: 3.1e9)
        case .busy: m.cpu = .init(cores: 8, busy: 0.82); m.apps = [.init(name: "Video Export", bundleID: "example.export", coresUsed: 5.1, memoryBytes: 1 * gib)]
        case .several:      // one app behind three problems, and two more besides
            m.memory = .init(totalBytes: 8 * gib, pressure: .warning, swapUsedBytes: 5 * gib, swapBytesPerSecond: 48e6); m.cpu = .init(cores: 8, busy: 0.71)
            m.apps = [.init(name: "Safari", kind: .browser, bundleID: "example.browser", coresUsed: 2.6, memoryBytes: 3.4 * gib, pageProcesses: 52), .init(name: "Photos", bundleID: "example.photos", coresUsed: 0.6, memoryBytes: 1.1 * gib),
                      .init(name: "Music", bundleID: "example.music", memoryBytes: 0.6 * gib), .init(name: "Messages", bundleID: "example.messages", memoryBytes: 0.4 * gib)]
            m.disk = .init(totalBytes: 245e9, freeBytes: 11e9); m.lowPowerMode = true; m.uptimeDays = 23; m.startupHelpers = 14
        case .unsure: m.memory = nil; m.heat = nil
        }
        return m
    }
}

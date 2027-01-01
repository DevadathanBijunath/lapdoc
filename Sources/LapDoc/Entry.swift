import Diagnosis
import Foundation
import SwiftUI
import SystemReader

/// Where the program begins. Normal launch opens the window. In a terminal, `--print` gives the same answer
/// as text, `--json` adds the raw readings, which is handy for bug reports, and `--card file.png` saves the
/// picture.
@main enum Entry {
    private static let args = CommandLine.arguments
    private static func file(after flag: String) -> URL? {
        guard let i = args.firstIndex(of: flag), args.indices.contains(i + 1) else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    static func main() {
        if let file = file(after: "--bunny-sheet") {
            Task { @MainActor in exit(saveSheet(to: file) ? 0 : 1) }
        } else if let folder = file(after: "--film") {
            Task { @MainActor in exit(Film.save(to: folder) ? 0 : 1) }
        } else if args.contains("--print") || args.contains("--json") || args.contains("--card") {
            Task.detached { await printAnswer() }
        } else {
            // Otherwise macOS remembers that the window was closed, and opening LapDoc the next time shows
            // nothing.
            UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")
            return LapDocApp.main()
        }
        RunLoop.main.run()  // drawing a picture needs a running main loop
    }

    private static func printAnswer() async {
        let example = Example.named(in: args)
        let m: Measurements
        if let example { m = example.readings } else { m = await SystemReader.measure() }
        let d = Diagnoser.diagnose(m)
        print(text(d))
        if let file = file(after: "--card") {
            let card = Card(diagnosis: d, machine: Model.describe(m), isExample: example != nil)
            do { try await card.png()?.write(to: file) } catch {
                print("Couldn't save the picture.")
                exit(1)
            }
        }
        if args.contains("--json") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(m) { print(String(decoding: data, as: UTF8.self)) }
        }
        exit(0)
    }

    @MainActor private static func saveSheet(to file: URL) -> Bool {
        let renderer = ImageRenderer(content: BunnySheet())
        renderer.scale = 1
        guard let png = renderer.cgImage?.png else { return false }
        try? png.write(to: file)
        return true
    }

    static func text(_ d: Diagnosis) -> String {
        var lines = [d.headline]
        if let lead = d.lead {
            lines += lead.evidence.map { "  " + $0 }
            lines.append("  \(lead.impact). Fix: \(lead.fix.title)")
        } else {
            lines.append("  " + d.detail)
        }
        if !d.others.isEmpty { lines.append("\nAlso noticed") }
        for finding in d.others {
            lines.append("- \(finding.title) (\(finding.impact))")
            lines += finding.evidence.map { "    " + $0 }
            lines.append("    Fix: " + finding.fix.title)
        }
        if !d.checkedAndFine.isEmpty {
            lines.append("\nChecked and fine: " + d.checkedAndFine.joined(separator: ", "))
        }
        if !d.couldNotCheck.isEmpty {
            lines.append("Couldn't check: " + d.couldNotCheck.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }
}

extension CGImage {
    var png: Data? { NSBitmapImageRep(cgImage: self).representation(using: .png, properties: [:]) }
}

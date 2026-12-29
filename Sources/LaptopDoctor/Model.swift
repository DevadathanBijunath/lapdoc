import AppKit
import Diagnosis
import SwiftUI
import SystemReader

@MainActor final class Model: ObservableObject {
    enum Phase: Equatable { case ready, checking, done(Diagnosis) }
    @Published var phase = Phase.ready
    @Published var machine: String?
    /// Result of the last fix, in plain words.
    @Published var note: String?
    let example = Example.named(in: CommandLine.arguments)

    var mood: Mood {
        switch phase {
        case .ready: return .sleeping
        case .checking: return .healthy
        case .done(let d): return d.mood
        }
    }

    nonisolated static func describe(_ m: Measurements) -> String {
        [m.machine?.chip, m.memory.map { "\(Int(($0.totalBytes / 1_073_741_824).rounded())) GB memory" }].compactMap { $0 }.joined(separator: ", ")
    }

    func check() {
        guard phase != .checking else { return }
        note = nil
        withAnimation(.easeInOut(duration: 0.4)) { phase = .checking }
        Task {
            let m: Measurements
            if let example { try? await Task.sleep(for: .seconds(1)); m = example.readings }
            else { m = await Task.detached { await SystemReader.measure() }.value }
            let result = Diagnoser.diagnose(m)
            machine = Self.describe(m)
            withAnimation(.easeInOut(duration: 0.4)) { phase = .done(result) }
        }
    }

    /// Runs only after the person confirmed. The strongest thing here is a normal, refusable quit request.
    func perform(_ fix: Fix) {
        switch fix.action {
        case .quitApp(let id, let name): quit(id, name)
        case .openStorage: open("x-apple.systempreferences:com.apple.settings.Storage")
        case .openBattery: open("x-apple.systempreferences:com.apple.Battery-Settings.extension")
        case .openLoginItems: open("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        case .openActivityMonitor: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .advice: break
        }
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private func quit(_ id: String, _ name: String) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.activationPolicy == .regular }
        guard !apps.isEmpty else { note = "\(name) isn't open any more."; return }
        apps.forEach { $0.terminate() }
        note = "Asked \(name) to quit…"
        Task {
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                if apps.allSatisfy(\.isTerminated) { note = "\(name) has closed. Check again to see if that helped."; return }
            }
            note = "\(name) is still open. It may be asking you to save something."
        }
    }
}

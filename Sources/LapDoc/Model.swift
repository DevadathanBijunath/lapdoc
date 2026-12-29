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
    let live = Live()
    /// Example apps the person has "closed".
    private var closedExamples: Set<String> = []
    let example = Example.named(in: CommandLine.arguments)

    nonisolated static func describe(_ m: Measurements) -> String {
        [m.machine?.chip, m.memory.map { "\(Int(($0.totalBytes / 1_073_741_824).rounded())) GB memory" }].compactMap { $0 }.joined(separator: ", ")
    }

    /// `because` is shown with the new answer, when something was just closed.
    func check(because: String? = nil) {
        guard phase != .checking else { return }
        note = nil
        live.start(length: example == nil ? 6 : 3.6, example: example?.readings(without: closedExamples))
        withAnimation(.easeInOut(duration: 0.6)) { phase = .checking }
        Task {
            let m: Measurements
            if let example { try? await Task.sleep(for: .seconds(3.8)); m = example.readings(without: closedExamples) }
            else { m = await Task.detached { await SystemReader.measure() }.value }
            let result = Diagnoser.diagnose(m)
            machine = Self.describe(m)
            note = because
            live.stop()
            withAnimation(.easeInOut(duration: 0.6)) { phase = .done(result) }
        }
    }

    /// Something the background watch found.
    func present(_ d: Diagnosis, _ m: Measurements) {
        guard phase != .checking else { return }
        machine = Self.describe(m); note = nil; phase = .done(d)
    }

    /// Runs only after the person confirmed. The strongest thing here is a normal, refusable quit request.
    /// `closed` hears whether an app that was asked to quit really did.
    func perform(_ fix: Fix, closed: @escaping (Bool) -> Void = { _ in }) {
        switch fix.action {
        case .quitApp(let id, let name): quit(id, name, closed)
        case .openStorage: open("x-apple.systempreferences:com.apple.settings.Storage")
        case .openBattery: open("x-apple.systempreferences:com.apple.Battery-Settings.extension")
        case .openLoginItems: open("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        case .openActivityMonitor: NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .advice: break
        }
    }

    /// Whether closing it helped is something to measure, not to assume. Leaves a moment for the memory to come free.
    private func checkAgain(_ because: String) {
        note = "Closed. Checking again…"
        Task { try? await Task.sleep(for: .seconds(1.6)); check(because: because) }
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private func quit(_ id: String, _ name: String, _ closed: @escaping (Bool) -> Void) {
        if example != nil { closedExamples.insert(id); closed(true); checkAgain("This is an example, so \(name) wasn't really closed."); return }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.activationPolicy == .regular }
        guard !apps.isEmpty else { note = "\(name) isn't open any more."; closed(true); return }
        apps.forEach { $0.terminate() }
        note = "Asked \(name) to quit…"
        Task {
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                if apps.allSatisfy(\.isTerminated) { closed(true); checkAgain("\(name) has closed, so I checked again."); return }
            }
            note = "\(name) is still open. It may be asking you to save something."
            closed(false)
        }
    }
}

import AppKit
import Diagnosis
import SwiftUI
import SystemReader

/// What the window is showing: waiting, checking, or an answer. Every button in the window ends up here.
@MainActor final class Model: ObservableObject {
    enum Phase: Equatable { case ready, checking, done(Diagnosis) }
    @Published var phase = Phase.ready
    @Published var machine: String?
    /// Result of the last fix, in plain words.
    @Published var note: String?
    /// An app picked from the menu to be kicked out. The window asks.
    @Published var picked: Load?
    let live = Live()
    /// Example apps the person has "closed".
    private var closedExamples: Set<String> = []
    let example = Example.named(in: CommandLine.arguments)

    nonisolated static func describe(_ m: Measurements) -> String {
        [m.machine?.chip, m.memory.map { "\(Int(($0.totalBytes / 1_073_741_824).rounded())) GB memory" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// `because` is shown with the new answer, when something was just closed.
    func check(because: String? = nil) {
        guard phase != .checking else { return }
        note = nil
        live.start(length: example == nil ? 6 : 3.6, example: example?.readings(without: closedExamples))
        withAnimation(.easeInOut(duration: 0.6)) { phase = .checking }
        Task {
            var m: Measurements
            if let example {
                try? await Task.sleep(for: .seconds(3.8))
                m = example.readings(without: closedExamples)
            } else {
                m = await Task.detached { await SystemReader.measure() }.value
                m = Trying.limit(m)
            }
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
        machine = Self.describe(m)
        note = nil
        phase = .done(d)
    }

    /// Runs only after the person confirmed. The strongest thing here is a normal, refusable quit request.
    /// `news` hears whether an app that was asked to quit really did.
    func perform(_ fix: Fix, news: @escaping (Leaving.News) -> Void = { _ in }) {
        switch fix.action {
        case .quitApp(let id, let name): quit(id, name, news)
        case .openStorage: open("x-apple.systempreferences:com.apple.settings.Storage")
        case .openBattery: open("x-apple.systempreferences:com.apple.Battery-Settings.extension")
        case .openLoginItems: open("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
        case .openActivityMonitor:
            NSWorkspace.shared.open(
                URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
        case .advice: break
        }
    }

    /// Whether closing it helped is something to measure, not to assume. Leaves time for the kick, and for
    /// the memory to come free.
    private func checkAgain(_ because: String) {
        note = "Closed. Checking again…"
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            check(because: because)
        }
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private func quit(_ id: String, _ name: String, _ news: @escaping (Leaving.News) -> Void) {
        note = "Asked \(name) to quit…"
        if example != nil {
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                closedExamples.insert(id)
                news(.closed)
                checkAgain("This is an example, so \(name) wasn't really closed.")
            }
            return
        }
        Quitter.ask(id, name) { [weak self] n in
            news(n)
            switch n {
            case .closed: self?.checkAgain("\(name) has closed, so I checked again.")
            case .stillOpen: self?.note = Quitter.stillOpen(name)
            }
        }
    }
}

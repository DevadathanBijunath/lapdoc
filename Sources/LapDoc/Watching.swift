import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI
import SystemReader

/// Watches quietly while LapDoc is open, only if the person turned it on.
/// Three steps, each run only when the one before asks for it: a cheap glance, one full check, a closer look
/// at a browser.
@MainActor final class Watching: ObservableObject {
    static let shared = Watching()
    private static let key = "watchInBackground"
    @Published var isOn = UserDefaults.standard.bool(forKey: key) {
        didSet {
            guard isOn != oldValue else { return }
            UserDefaults.standard.set(isOn, forKey: Self.key)
            isOn ? start() : stop()
        }
    }
    /// For the switches. The menu bar item writes its value back after every update, and publishing that
    /// again would never end.
    var toggle: Binding<Bool> { Binding(get: { self.isOn }, set: { if $0 != self.isOn { self.isOn = $0 } }) }
    /// Opens the window with an answer in it.
    var show: (Diagnosis, Measurements) -> Void = { _, _ in }
    private let args = CommandLine.arguments
    private var watcher = Watcher()
    private var pulse = Pulse()
    private var timer: DispatchSourceTimer?
    private var looking = false
    private let card = NoticeWindow()
    /// `--watch-fast` glances every 2 seconds, for trying it out.
    private var every: Double { args.contains("--watch-fast") ? 2 : Watcher.every }

    /// At launch. `--notice` shows the card with example readings.
    func begin() {
        if args.contains("--notice"), let m = Example.named(in: args)?.readings {
            Task {
                try? await Task.sleep(for: .seconds(1))  // after the window is up
                tell(Diagnoser.diagnose(m), m, page: nil)
            }
        }
        if isOn, timer == nil { start() }
    }
    private func start() {
        // Real alerts must not mix with made-up readings.
        guard Example.named(in: args) == nil else { return }
        watcher = Watcher(patience: args.contains("--watch-fast") ? 6 : nil)
        pulse = Pulse()
        let t = DispatchSource.makeTimerSource(queue: .main)
        // Lets macOS group it with other work.
        t.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(Int(every * 200)))
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.glance() } }
        t.resume()
        timer = t
    }
    private func stop() {
        timer?.cancel()
        timer = nil
        card.close()
    }

    private func glance() {
        let g = pulse.glance()
        guard !looking, !NSApp.isActive, watcher.see(g, at: ProcessInfo.processInfo.systemUptime) else {
            return
        }
        looking = true
        Task {
            defer { looking = false }
            let m = await Task.detached(priority: .utility) { await SystemReader.measure() }.value
            let d = Diagnoser.diagnose(m)
            guard isOn, watcher.shouldTell(d, at: ProcessInfo.processInfo.systemUptime) else { return }
            var page: HeavyPage?
            if let id = d.browserToInspect {
                page = await Task.detached(priority: .utility) { await BrowserLook.heaviestPage(in: id) }
                    .value
            }
            guard isOn, !NSApp.isActive else { return }
            let p = DesktopPile(m)
            if p.isWorthAVisit {
                DesktopBunny.shared.come(p, more: page.flatMap { d.about($0) })
            } else {
                tell(d, m, page: page, slowFor: watcher.slowFor(at: ProcessInfo.processInfo.systemUptime))
            }
        }
    }
    private func tell(_ d: Diagnosis, _ m: Measurements, page: HeavyPage?, slowFor: Double = 0) {
        guard let notice = Notice(d, page: page, slowFor: slowFor) else { return }
        card.show(notice, mood: d.mood, isExample: Example.named(in: args) != nil) { [weak self] in
            self?.show(d, m)
        }
    }
}

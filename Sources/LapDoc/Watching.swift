import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI
import SystemReader

/// Watches quietly while LapDoc is open, only if the person turned it on.
/// Three steps, each run only when the one before asks for it: a cheap glance, one full check, a closer look at a browser.
@MainActor final class Watching: ObservableObject {
    static let shared = Watching()
    private static let key = "watchInBackground"
    @Published var isOn = UserDefaults.standard.bool(forKey: key) {
        didSet { guard isOn != oldValue else { return }; UserDefaults.standard.set(isOn, forKey: Self.key); isOn ? start() : stop() }
    }
    /// For the switches. The menu bar item writes its value back after every update, and publishing that again would never end.
    var toggle: Binding<Bool> { Binding(get: { self.isOn }, set: { if $0 != self.isOn { self.isOn = $0 } }) }
    /// Opens the window with an answer in it.
    var show: (Diagnosis, Measurements) -> Void = { _, _ in }
    private let args = CommandLine.arguments
    private var watcher = Watcher(), pulse = Pulse(), timer: DispatchSourceTimer?, looking = false
    private let card = NoticeWindow()
    /// `--watch-fast` glances every 2 seconds, for trying it out.
    private var every: Double { args.contains("--watch-fast") ? 2 : Watcher.every }

    /// At launch. `--notice` shows the card with example readings.
    func begin() {
        if args.contains("--notice"), let m = Example.named(in: args)?.readings {
            Task { try? await Task.sleep(for: .seconds(1)); tell(Diagnoser.diagnose(m), m, page: nil) }      // after the window is up
        }
        if isOn, timer == nil { start() }
    }
    private func start() {
        guard Example.named(in: args) == nil else { return }      // real alerts must not mix with made-up readings
        watcher = Watcher(patience: args.contains("--watch-fast") ? 6 : nil); pulse = Pulse()
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + every, repeating: every, leeway: .milliseconds(Int(every * 200)))     // lets macOS group it with other work
        t.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.glance() } }
        t.resume(); timer = t
    }
    private func stop() { timer?.cancel(); timer = nil; card.close() }

    private func glance() {
        let g = pulse.glance()
        guard !looking, !NSApp.isActive, watcher.see(g, at: ProcessInfo.processInfo.systemUptime) else { return }
        looking = true
        Task {
            defer { looking = false }
            let m = await Task.detached(priority: .utility) { await SystemReader.measure() }.value
            let d = Diagnoser.diagnose(m)
            guard isOn, watcher.shouldTell(d, at: ProcessInfo.processInfo.systemUptime) else { return }
            var page: HeavyPage?
            if let id = d.browserToInspect { page = await Task.detached(priority: .utility) { await BrowserLook.heaviestPage(in: id) }.value }
            guard isOn, !NSApp.isActive else { return }
            let p = DesktopPile(m)
            if p.isWorthAVisit { DesktopBunny.shared.come(p, more: page.flatMap { d.about($0) }) } else { tell(d, m, page: page, slowFor: watcher.slowFor(at: ProcessInfo.processInfo.systemUptime)) }
        }
    }
    private func tell(_ d: Diagnosis, _ m: Measurements, page: HeavyPage?, slowFor: Double = 0) {
        guard let notice = Notice(d, page: page, slowFor: slowFor) else { return }
        card.show(notice, mood: d.mood, isExample: Example.named(in: args) != nil) { [weak self] in self?.show(d, m) }
    }
}

/// A small card in the corner, for trouble that no app can be kicked out for, such as a full disk or heat. It never takes the keyboard, and stays out of full-screen apps.
@MainActor private final class NoticeWindow {
    private var panel: NSPanel?, leave: Task<Void, Never>?

    func show(_ n: Notice, mood: Mood, isExample: Bool, open: @escaping () -> Void) {
        close()
        let view = NoticeView(notice: n, mood: mood, isExample: isExample, open: { [weak self] in self?.close(); open() },
                              dismiss: { [weak self] in self?.close() }, hover: { [weak self] in $0 ? self?.leave?.cancel() : self?.leaveLater(8) })
        let host = NSHostingView(rootView: view)
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.contentView = host
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .floating; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        if let s = NSScreen.main?.visibleFrame { p.setFrameTopLeftPoint(CGPoint(x: s.maxX - p.frame.width - 16, y: s.maxY - 16)) }
        p.alphaValue = 0; p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.3; p.animator().alphaValue = 1 }
        panel = p
        NSAccessibility.post(element: p, notification: .announcementRequested, userInfo: [.announcement: n.title + ". " + n.detail, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        leaveLater(25)
    }
    private func leaveLater(_ seconds: Double) {
        leave?.cancel()
        leave = Task { [weak self] in try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { self?.close() } }
    }
    func close() { leave?.cancel(); panel?.orderOut(nil); panel = nil }
}

struct NoticeView: View {
    let notice: Notice, mood: Mood, isExample: Bool
    var open: () -> Void = {}, dismiss: () -> Void = {}, hover: (Bool) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Canvas { c, s in        // one still picture, so the card costs nothing while it waits
                let b = Bunny(mood: .init(mood), rand: { 0.6 }); for _ in 0..<72 { b.step(1.0 / 60) }
                var c = c
                c.translateBy(x: s.width / 2 - 3, y: s.height * 0.94); c.scaleBy(x: 0.29, y: 0.29)      // wide enough for when it lies flat
                BunnyDrawing(b: b, pencil: Pencil(), c: c).draw()
            }
            .frame(width: 136, height: 118).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                if isExample { Text("Example readings, not this Mac").font(.system(size: 11, weight: .medium)).foregroundStyle(Look.soft) }
                Text(notice.title).font(.system(size: 16, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Text(notice.detail).font(.system(size: 13)).foregroundStyle(Look.soft).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Button("Show Me", action: open).buttonStyle(MainButton())
                    Button("Not Now", action: dismiss).buttonStyle(.plain).font(.system(size: 13, weight: .medium)).padding(.vertical, 8).contentShape(Rectangle())
                }
                .padding(.top, 6)
            }
            .frame(width: 262, alignment: .leading)
        }
        .foregroundStyle(Look.ink).padding(16)
        .background(Scenery.day.sky, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .light)
        .onHover(perform: hover)
    }
}

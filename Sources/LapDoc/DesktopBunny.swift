import AppKit
import BunnyMotion
import Diagnosis
import SwiftUI
import SystemReader

/// The bunny comes to the bottom of the screen when something is urgent, with the biggest apps on its head,
/// and leaves again by itself. `Watching` decides when. Between visits nothing here runs.
///
/// This file is the visit: coming, looking again and leaving. `DesktopStage` draws it and feels the mouse.
@MainActor final class DesktopBunny: ObservableObject {
    static let shared = DesktopBunny()
    private static let spot = "desktopBunnySpot"
    /// It leaves after this many seconds when nobody takes any notice.
    private static let waits = 60.0
    /// It doesn't come out with readings older than this.
    private static let stale = 180.0
    private static let args = CommandLine.arguments
    /// `--desktop` brings it at once, urgent or not.
    private static let isTrial = args.contains("--desktop")

    @Published private(set) var isVisiting = false
    /// For the menu.
    @Published private(set) var apps: [Load] = []
    var openLapDoc: () -> Void = {}
    let stage = DesktopStage()

    /// What it says about the biggest app.
    private var line = ""
    private var watchers: [(NotificationCenter, NSObjectProtocol)] = []
    private var isLocked = false
    private var isAsleep = false
    private var isCovered = false
    /// Goes on for the whole visit, and counts the seconds nobody took notice.
    private var waiting: Task<Void, Never>?
    private var ignored = 0.0
    private var isReading = false
    /// An app was asked to quit, and there is no news yet. One that stays open doesn't keep the bunny here.
    private var isWaitingForApp = false
    private var lastRead = -Double.infinity
    /// Reads again, or leaves, after a while.
    private var next: Task<Void, Never>?
    private var example: Example? { Example.named(in: Self.args) }
    private var closedExamples: Set<String> = []
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    /// At launch. Does nothing unless it is being tried out.
    func begin() {
        guard Self.isTrial else { return }
        Task {
            come(DesktopPile(await measure()))
            tryIt()
        }
    }

    private func measure() async -> Measurements {
        if let example { return example.readings(without: closedExamples) }
        return Trying.limit(await Task.detached(priority: .utility) { await SystemReader.measure() }.value)
    }

    // MARK: - Coming and leaving

    /// `more` replaces what it says about the biggest app, when a closer look found something better to do
    /// than closing it.
    func come(_ pile: DesktopPile, more: String? = nil) {
        guard !isVisiting else { return }
        isVisiting = true
        ignored = 0
        lastRead = now
        start()
        apps = pile.apps
        line = more ?? pile.line
        stage.carry(pile)
        if stage.measuring == nil || Trying.act != nil { stage.say(line, for: more == nil ? 9 : 16) }
        waiting = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(1), tolerance: .seconds(0.3))
                guard !Task.isCancelled, let self else { return }
                if isTimeToGo() { return leave() }
            }
        }
    }

    /// Asked once a second.
    private func isTimeToGo() -> Bool {
        // Behind a locked or covered screen it may still come out, until its news is old.
        if !stage.isVisible { return now - lastRead > Self.stale }
        let hasCompany =
            stage.isBusy || stage.isPointedAt || isWaitingForApp || isReading || stage.measuring != nil
        ignored = hasCompany ? 0 : ignored + 1
        return ignored >= Self.waits
    }

    func repeatIt() { stage.say(line, for: 9) }

    /// Off it goes, until the next time something is urgent.
    func leave() {
        guard isVisiting else { return }
        isVisiting = false
        stop()
        if Self.isTrial { NSApp.terminate(nil) }
    }
    /// They said no, so it doesn't hang about.
    func kept() { after(2.5) { $0.leave() } }

    /// Does one thing later. Whatever was planned before is dropped.
    private func after(_ seconds: Double, _ what: @escaping @MainActor (DesktopBunny) -> Void) {
        next?.cancel()
        next = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { what(self) }
        }
    }

    private func start() {
        stage.owner = self
        if let spot = UserDefaults.standard.array(forKey: Self.spot) as? [Double], spot.count == 2 {
            stage.home = (UInt32(spot[0]), spot[1])
        }
        watchTheScreen()
        stage.setCalm(
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || Self.args.contains("--calm"))
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        isLocked = !stage.isTrial && session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        lookAround()
        refresh()
        if stage.isTrial {
            Task {
                try? await Task.sleep(for: .seconds(1))
                NSApp.windows.filter(\.canBecomeMain).forEach { $0.close() }
            }
        }
    }
    private func stop() {
        waiting?.cancel()
        waiting = nil
        next?.cancel()
        watchers.forEach { $0.0.removeObserver($0.1) }
        watchers = []
        stage.close()
        apps = []
        isCovered = false
        isWaitingForApp = false
        isLocked = false
        isAsleep = false
    }

    // MARK: - When it may be seen

    private func watchTheScreen() {
        let workspace = NSWorkspace.shared.notificationCenter
        let everyone = DistributedNotificationCenter.default()

        on(everyone, .init("com.apple.screenIsLocked")) { bunny, _ in
            bunny.isLocked = true
            bunny.refresh()
        }
        on(everyone, .init("com.apple.screenIsUnlocked")) { bunny, _ in
            bunny.isLocked = false
            bunny.refresh()
        }
        for name in [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            on(workspace, name) { bunny, _ in
                bunny.isAsleep = true
                bunny.refresh()
            }
        }
        for name in [
            NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            on(workspace, name) { bunny, _ in
                bunny.isAsleep = false
                bunny.refresh()
            }
        }
        on(workspace, NSWorkspace.activeSpaceDidChangeNotification) { bunny, _ in bunny.lookAround() }
        on(workspace, NSWorkspace.didActivateApplicationNotification) { bunny, _ in bunny.lookAround() }
        on(workspace, NSWorkspace.didTerminateApplicationNotification) { bunny, note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier { bunny.left(id) }
        }
        on(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { bunny, _ in
            bunny.stage.setCalm(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        }
        on(.default, NSApplication.didChangeScreenParametersNotification) { bunny, _ in
            bunny.stage.stand()
            bunny.lookAround()
        }
    }
    private func on(
        _ center: NotificationCenter, _ name: Notification.Name,
        _ react: @escaping @MainActor (DesktopBunny, Notification) -> Void
    ) {
        let watcher = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { if let self { react(self, note) } }
        }
        watchers.append((center, watcher))
    }

    private func refresh() {
        stage.show(isVisiting && !isLocked && !isAsleep && !isCovered)
    }
    /// Steps aside for anything that covers the whole screen.
    /// Looked at only when the front app or the space changes.
    private func lookAround() {
        stage.stand()
        guard isVisiting, let frame = stage.screen?.frame else { return }
        let windows =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        // This list counts from the top of the first screen, not from the bottom.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let whole = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        isCovered = windows.contains { Self.covers(whole, $0) }
        refresh()
    }
    /// Someone else's ordinary window, not see-through, over all of `whole`.
    private static func covers(_ whole: CGRect, _ window: [String: Any]) -> Bool {
        guard window[kCGWindowOwnerPID as String] as? Int32 != getpid(),
            (window[kCGWindowLayer as String] as? Int ?? 0) == 0,
            (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.5,
            let bounds = window[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds)
        else { return false }
        return frame.insetBy(dx: -1, dy: -1).contains(whole)
    }

    // MARK: - Looking again

    /// Only after an app has closed, to see whether that was enough.
    private func read() {
        guard isVisiting, stage.isVisible, !isReading, !stage.isBusy else { return }
        isReading = true
        lastRead = now
        Task {
            let m = await measure()
            isReading = false
            guard isVisiting else { return }
            guard !stage.isBusy else { return after(10) { $0.read() } }
            let d = Diagnoser.diagnose(m)
            let pile = DesktopPile(m)
            stage.carry(pile)
            apps = pile.apps
            ignored = 0
            if pile.isWorthAVisit {
                line = pile.line
                return stage.say(line)
            }
            line = Self.goodbye(d)
            if d.verdict == .healthy { stage.cheer() }
            stage.say(line)
            after(6) { $0.leave() }
        }
    }
    private static func goodbye(_ d: Diagnosis) -> String {
        if d.verdict == .healthy, d.couldNotCheck.isEmpty {
            return "I looked again, and your Mac is coping now. Bye!"
        }
        return d.isUrgent
            ? "It's still slow, but closing one of these won't fix it. Open LapDoc to see why."
            : "It's not urgent any more. Bye!"
    }

    /// An app closed by itself, or was quit some other way. It just leaves; nobody kicked it.
    private func left(_ id: String) {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard example == nil, stage.asked != id, copies.allSatisfy(\.isTerminated) else { return }
        if apps.contains(where: { $0.id == id }) { after(5) { $0.read() } }
        forget(id)
        stage.left(id)
    }
    /// What it said may not be true any more, so it says nothing about it until the next reading.
    private func forget(_ id: String) {
        guard apps.contains(where: { $0.id == id }) else { return }
        apps.removeAll { $0.id == id }
        line = "Something closed. I'll look again in a moment."
    }

    // MARK: - Kicking

    /// From the menu, so the note may take the keyboard: Return is yes, Escape is no.
    func ask(_ load: Load) { stage.ask(load, keyboard: true) }

    /// They said yes. The app is asked to quit, or stopped at once, and nothing flies until it is really gone.
    func agreed(_ load: Load, force isForced: Bool) {
        guard case .quitApp(let id, let name) = load.fix.action else { return }
        isWaitingForApp = true
        guard example == nil else {
            closedExamples.insert(id)
            Task {
                try? await Task.sleep(for: .seconds(0.9))
                hear(.closed, id, name)
            }
            return
        }
        if isForced { return force(id, name) }
        Quitter.ask(id, name) { [weak self] news in self?.hear(news, id, name) }
    }
    private func hear(_ news: Leaving.News, _ id: String, _ name: String) {
        isWaitingForApp = false
        switch news {
        case .closed:
            forget(id)
            stage.closed(id)
            Quitter.say("\(name) has closed.")
            after(8) { $0.read() }
        case .stillOpen:
            stage.stayed(id)
            stage.offerForce(name) { [weak self] in self?.force(id, name) }
            Quitter.say(Quitter.stillOpen(name))
        }
    }
    /// They chose it in the question, or after the app stayed open.
    func force(_ id: String, _ name: String) {
        Quitter.force(id) { [weak self] isGone in
            if isGone { return self?.hear(.closed, id, name) ?? () }
            self?.isWaitingForApp = false
            self?.stage.stayed(id)
            self?.stage.say(Quitter.couldNotForce(name))
        }
    }

    /// Where the person put it.
    func remember(_ screen: UInt32, _ along: Double) {
        if !Self.isTrial { UserDefaults.standard.set([Double(screen), along], forKey: Self.spot) }
    }

    private func tryIt() {
        guard let act = Trying.act, let load = apps.first else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            await stage.play(act, load)
        }
    }
}

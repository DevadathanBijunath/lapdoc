import AppKit
import Diagnosis

/// Asks an app to quit, the same as choosing Quit in its menu, and says what really happened.
/// It can be refused. Only an app that is still open after that can be forced, and only when the person says so.
@MainActor enum Quitter {
    /// Asked to quit, and still open.
    private static var stuck: [String: [NSRunningApplication]] = [:]
    private static var waiting: [String: Task<Void, Never>] = [:]

    static func ask(_ id: String, _ name: String, news: @escaping (Leaving.News) -> Void) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter {
            $0.activationPolicy == .regular
        }
        let asked = apps.map { $0.terminate() || $0.isTerminated }
        var leaving = Leaving(id: id, name: name, at: ProcessInfo.processInfo.systemUptime)
        // macOS slows down apps it thinks nobody is using, and then the news would come late.
        let awake = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for an app to close")
        stuck[id] = nil
        waiting[id]?.cancel()
        waiting[id] = Task {
            defer { ProcessInfo.processInfo.endActivity(awake) }
            while !leaving.isOver, !Task.isCancelled {
                if let n = leaving.see(
                    isOpen: !apps.allSatisfy(\.isTerminated), wasAsked: !asked.contains(false),
                    at: ProcessInfo.processInfo.systemUptime)
                {
                    stuck[id] = n == .stillOpen ? apps : nil
                    news(n)
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
    /// The last resort: stops it at once, like Force Quit in the Apple menu.
    /// Does nothing unless it was asked to quit first. `done` hears whether it is gone.
    static func force(_ id: String, done: @escaping (Bool) -> Void) {
        guard let apps = stuck.removeValue(forKey: id) else { return done(false) }
        waiting.removeValue(forKey: id)?.cancel()
        Task {
            for app in apps where !app.isTerminated { app.forceTerminate() }
            for _ in 0..<25 {
                if apps.allSatisfy(\.isTerminated) { return done(true) }
                try? await Task.sleep(for: .milliseconds(200))
            }
            done(false)
        }
    }
    static func forceWarning(_ name: String) -> String {
        "This stops \(name) at once, without asking it. You will lose anything you haven't saved in it. "
            + "Look at its window first: it may only be waiting for your answer."
    }
    static func couldNotForce(_ name: String) -> String {
        "I couldn't stop \(name). Restarting your Mac will close it."
    }
    static func stillOpen(_ name: String) -> String {
        "\(name) is still open. It may be asking you to save something."
    }
    static func say(_ s: String) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

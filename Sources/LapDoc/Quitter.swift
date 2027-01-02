import AppKit
import Diagnosis

/// Asks an app to quit, the same as choosing Quit in its menu, and says what really happened.
/// It can be refused. Or stops it at once, when the person chose that. Never a part of macOS.
@MainActor enum Quitter {
    /// Asked to quit, and still open.
    private static var stuck: [String: [NSRunningApplication]] = [:]
    private static var waiting: [String: Task<Void, Never>] = [:]

    private static func open(_ id: String) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).filter {
            $0.activationPolicy == .regular
        }
    }
    static func ask(_ id: String, _ name: String, news: @escaping (Leaving.News) -> Void) {
        let apps = open(id)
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
    /// Stops it at once, like Force Quit in the Apple menu. `done` hears whether it is gone.
    static func force(_ id: String, done: @escaping (Bool) -> Void) {
        guard !Load.isPartOfMacOS(id) else { return done(false) }
        let apps = stuck.removeValue(forKey: id) ?? open(id)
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
    /// Under the question, next to the button for it.
    static let forceNote = "Force quit stops it at once. You will lose anything you haven't saved in it."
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

import AppKit
import Diagnosis

/// Asks an app to quit, the same as choosing Quit in its menu, and says what really happened. It can be refused, and there is no stronger way in here.
@MainActor enum Quitter {
    static func ask(_ id: String, _ name: String, news: @escaping (Leaving.News) -> Void) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0.activationPolicy == .regular }
        let asked = apps.map { $0.terminate() || $0.isTerminated }
        var leaving = Leaving(id: id, name: name, at: ProcessInfo.processInfo.systemUptime)
        // macOS slows down apps it thinks nobody is using, and then the news would come late.
        let awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for an app to close")
        Task {
            defer { ProcessInfo.processInfo.endActivity(awake) }
            while !leaving.isOver {
                if let n = leaving.see(isOpen: !apps.allSatisfy(\.isTerminated), wasAsked: !asked.contains(false), at: ProcessInfo.processInfo.systemUptime) { news(n) }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
    static func stillOpen(_ name: String) -> String { "\(name) is still open. It may be asking you to save something." }
    static func say(_ s: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

/// For trying things out. `--only-app id` leaves every other app out of the readings, so a test can never ask one of the person's own apps to quit.
/// `--try kick`, `throw`, `keep` or `throw-keep` then plays it without a mouse.
enum Trying {
    private static func value(_ flag: String) -> String? {
        let a = CommandLine.arguments
        return a.firstIndex(of: flag).flatMap { a.indices.contains($0 + 1) ? a[$0 + 1] : nil }
    }
    static let only = value("--only-app")
    static var act: String? { only != nil || Example.named(in: CommandLine.arguments) != nil ? value("--try") : nil }
    static func limit(_ m: Measurements) -> Measurements {
        guard let only else { return m }
        var m = m; m.apps?.removeAll { $0.bundleID != only }; return m
    }
}

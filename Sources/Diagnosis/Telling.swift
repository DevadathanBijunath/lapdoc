import Foundation

/// What to say when LapDoc speaks up by itself.

extension Diagnosis {
    /// Bad enough to interrupt someone. Memory that is only running a little short, or a disk that is only
    /// getting full, can wait until they ask.
    public var isUrgent: Bool {
        guard let lead, lead.confidence >= .likely, lead.weight >= 70 else { return false }
        return [.memoryFull, .busyApp, .diskFull, .hot].contains(lead.cause)
    }

    public static let browsers: Set<String> = [
        "com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "org.chromium.Chromium",
    ]
    /// The browser worth a closer look, if a browser is part of the trouble.
    /// Otherwise that check never runs.
    public var browserToInspect: String? {
        guard let lead, [.memoryFull, .busyApp, .browserHeavy].contains(lead.cause),
            case .quitApp(let id, _) = lead.fix.action, Self.browsers.contains(id)
        else { return nil }
        return id
    }
    /// What the bunny says when one page stands out: closing that is kinder than closing the whole browser.
    public func about(_ page: HeavyPage) -> String? { page.advice.map { "\(answer.headline). \($0)" } }
}

/// The page process using the most in one browser.
public struct HeavyPage: Equatable, Sendable {
    public var browser: String
    public var bundleID: String
    public var memoryBytes: Double
    public var coresUsed: Double
    public init(browser: String, bundleID: String, memoryBytes: Double, coresUsed: Double) {
        self.browser = browser
        self.bundleID = bundleID
        self.memoryBytes = memoryBytes
        self.coresUsed = coresUsed
    }

    /// `nil` when no single page stands out. macOS doesn't say which tab a process belongs to,
    /// so this points at the place that does.
    var advice: String? {
        var uses: [String] = []
        if memoryBytes >= 0.7 * Diagnoser.GiB {
            uses.append("about \(Diagnoser.gib(memoryBytes)) of memory")
        }
        if coresUsed >= 0.7 { uses.append("a lot of the processor") }
        guard !uses.isEmpty else { return nil }
        let place =
            switch bundleID {
            case "com.google.Chrome": "To see which one, choose Window, then Task Manager, in Chrome."
            case "org.mozilla.firefox": "To see which one, open about:processes in Firefox."
            default: "Try closing tabs you don't need."
            }
        return "One page or extension in \(browser) is using \(uses.joined(separator: " and ")). \(place)"
    }
}

/// What the small card in the corner says.
public struct Notice: Equatable, Sendable {
    public var title: String
    public var detail: String

    public init?(_ d: Diagnosis, page: HeavyPage? = nil, slowFor: Double = 0) {
        guard let lead = d.lead else { return nil }
        var sentences: [String] = []
        if slowFor >= 120 {
            sentences.append("Your Mac has been struggling for about \(Diagnoser.time(slowFor)).")
        }
        if let advice = page?.advice {
            sentences.append(advice)
        } else {
            // For these two, the last line names what is behind it.
            let namesItLast = lead.cause == .memoryFull || lead.cause == .busyOverall
            if let why = namesItLast ? lead.evidence.last : lead.evidence.first { sentences.append(why) }
            if let step = Self.step(lead.fix, inBrowser: d.browserToInspect != nil) { sentences.append(step) }
        }
        title = lead.title
        detail = sentences.joined(separator: " ")
    }

    private static func step(_ fix: Fix, inBrowser: Bool) -> String? {
        switch fix.action {
        case .advice: fix.title
        case .quitApp(_, let name):
            inBrowser
                ? "Closing tabs you don't need in \(name) could help."
                : "Closing \(name) could help, if you've finished with it."
        default: nil
        }
    }
}

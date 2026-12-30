import Foundation

/// A few cheap readings, taken now and then while watching in the background.
public struct Glance: Equatable, Sendable {
    public var pressure: Measurements.Memory.Pressure?
    /// Averaged since the last glance.
    public var busy: Double?, swapBytesPerSecond: Double?
    public var freeBytes: Double?
    public var heat: Measurements.Heat?
    public init(pressure: Measurements.Memory.Pressure? = nil, busy: Double? = nil, swapBytesPerSecond: Double? = nil, freeBytes: Double? = nil, heat: Measurements.Heat? = nil) {
        self.pressure = pressure; self.busy = busy; self.swapBytesPerSecond = swapBytesPerSecond; self.freeBytes = freeBytes; self.heat = heat
    }
    /// Worth a closer look if it lasts. It is not an answer yet.
    var looksSlow: Bool {
        (pressure ?? .normal) != .normal || (busy ?? 0) >= Diagnoser.Limit.cpuBusy || (swapBytesPerSecond ?? 0) >= Diagnoser.Limit.swapSome
            || (freeBytes ?? .infinity) < Diagnoser.Limit.diskTiny || heat == .hot || heat == .critical
    }
}

/// Decides when a full check is worth its cost, and when a person is worth interrupting. Pure, like the rules.
public struct Watcher: Sendable {
    public static let every = 30.0
    static let patience = 3 * 60.0              // it has to stay slow this long, so a short burst is ignored
    static let restAfterLook = 10 * 60.0        // nothing worth saying was found
    static let restAfterTelling = 60 * 60.0
    static let sameAgain = 6 * 60 * 60.0        // the same cause, such as a full disk
    private let patience: Double
    private var slowSince: Double?, restUntil = -Double.infinity
    private var told: [Cause: Double] = [:]
    public init(patience: Double? = nil) { self.patience = patience ?? Self.patience }

    /// How long it has looked slow without a break.
    public func slowFor(at now: Double) -> Double { slowSince.map { now - $0 } ?? 0 }

    /// True when it is time for one full check. `now` is in seconds, from any fixed start.
    public mutating func see(_ g: Glance, at now: Double) -> Bool {
        slowSince = g.looksSlow ? slowSince ?? now : nil
        guard slowSince != nil, slowFor(at: now) >= patience, now >= restUntil else { return false }
        restUntil = now + Self.restAfterLook
        return true
    }

    /// True when the answer is clear and useful enough to interrupt someone.
    public mutating func shouldTell(_ d: Diagnosis, at now: Double) -> Bool {
        guard d.isUrgent, let lead = d.lead,
              now - (told[lead.cause] ?? -.infinity) >= Self.sameAgain else { return false }
        told[lead.cause] = now; restUntil = now + Self.restAfterTelling
        return true
    }
}

/// The page process using the most in one browser.
public struct HeavyPage: Equatable, Sendable {
    public var browser: String, bundleID: String
    public var memoryBytes: Double, coresUsed: Double
    public init(browser: String, bundleID: String, memoryBytes: Double, coresUsed: Double) {
        self.browser = browser; self.bundleID = bundleID; self.memoryBytes = memoryBytes; self.coresUsed = coresUsed
    }
    /// `nil` when no single page stands out. macOS doesn't say which tab a process belongs to, so this points at the place that does.
    var advice: String? {
        let big = memoryBytes >= 0.7 * Diagnoser.GiB, busy = coresUsed >= 0.7
        guard big || busy else { return nil }
        let use = [big ? "about \(Diagnoser.gib(memoryBytes)) of memory" : nil, busy ? "a lot of the processor" : nil].compactMap { $0 }.joined(separator: " and ")
        let place = switch bundleID {
        case "com.google.Chrome": " To see which one, choose Window, then Task Manager, in Chrome."
        case "org.mozilla.firefox": " To see which one, open about:processes in Firefox."
        default: " Try closing tabs you don't need."
        }
        return "One page or extension in \(browser) is using \(use)." + place
    }
}

/// What the small card says.
public struct Notice: Equatable, Sendable {
    public var title: String, detail: String
    public init?(_ d: Diagnosis, page: HeavyPage? = nil, slowFor: Double = 0) {
        guard let lead = d.lead else { return nil }
        title = lead.title
        let long = slowFor >= 120 ? "Your Mac has been struggling for about \(Diagnoser.time(slowFor))." : nil
        if let advice = page?.advice { detail = [long, advice].compactMap { $0 }.joined(separator: " "); return }
        let why = lead.cause == .memoryFull || lead.cause == .busyOverall ? lead.evidence.last : lead.evidence.first
        let next: String? = switch lead.fix.action {
        case .advice: lead.fix.title
        case .quitApp(_, let name) where d.browserToInspect != nil: "Closing tabs you don't need in \(name) could help."
        case .quitApp(_, let name): "Closing \(name) could help, if you've finished with it."
        default: nil
        }
        detail = [long, why, next].compactMap { $0 }.joined(separator: " ")
    }
}

extension Diagnosis {
    /// Bad enough to interrupt someone. Memory that is only running a little short, or a disk that is only getting full, can wait until they ask.
    public var isUrgent: Bool {
        guard let lead, lead.confidence >= .likely, lead.weight >= 70 else { return false }
        return [.memoryFull, .busyApp, .diskFull, .hot].contains(lead.cause)
    }
    public static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "org.chromium.Chromium"]
    /// What the bunny says when one page stands out: closing that is kinder than closing the whole browser.
    public func about(_ page: HeavyPage) -> String? { page.advice.map { "\(answer.headline). \($0)" } }
    /// The browser worth a closer look, if a browser is part of the trouble. Otherwise that check never runs.
    public var browserToInspect: String? {
        guard let lead, [.memoryFull, .busyApp, .browserHeavy].contains(lead.cause), case .quitApp(let id, _) = lead.fix.action, Self.browsers.contains(id) else { return nil }
        return id
    }
}

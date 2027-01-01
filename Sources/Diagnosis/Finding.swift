import Foundation

/// The things that can make a computer slow, or explain why it feels slow.
public enum Cause: String, Codable, CaseIterable, Sendable {
    case memoryFull, busyApp, busyOverall, systemBusy, browserHeavy, diskFull, hot, lowPower
    case indexing, longUptime, startupHelpers, smallMemory, oldChip
}

public enum Confidence: Int, Codable, Comparable, Sendable {
    case maybe, likely, sure
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// How sure the app is that this is slowing the computer (not how sure it is of the reading).
extension Finding {
    public var impact: String {
        switch confidence {
        case .sure: return "Slowing it down"
        case .likely: return "Probably slowing it"
        case .maybe: return weight >= Diagnoser.Limit.problem ? "Might be slowing it" : "Just a note"
        }
    }
}

/// One safe step. Nothing LapDoc suggests can delete a file or force an app to close.
public struct Fix: Codable, Equatable, Sendable {
    public enum Action: Codable, Equatable, Sendable {
        case quitApp(bundleID: String, name: String)
        case openStorage, openBattery, openLoginItems, openActivityMonitor
        /// Something the person does; there is no button.
        case advice
    }
    public var action: Action
    /// Button label, or the advice itself.
    public var title: String
    /// What will happen, shown before anything does.
    public var explanation: String
    public init(_ action: Action, _ title: String, _ explanation: String) {
        self.action = action
        self.title = title
        self.explanation = explanation
    }
}

public struct Finding: Codable, Equatable, Identifiable, Sendable {
    public var id: Cause { cause }
    public var cause: Cause
    public var title: String
    public var evidence: [String]
    public var confidence: Confidence
    /// 0...100: how much this is likely to slow the computer right now. Used only for ordering and mood.
    public var weight: Int
    public var fix: Fix
    /// The app or program behind it, if there is one.
    public var app: Culprit?

    public struct Culprit: Codable, Equatable, Sendable {
        /// The same for every finding about the same app.
        public var id: String
        public var name: String
        /// What it takes up, such as "3.2 GB of memory". `nil` when it just has a lot open.
        public var uses: String?
        public var howLong: String?
        init(_ a: Measurements.AppUsage, uses: String? = nil, howLong: String? = nil) {
            id = a.bundleID ?? a.name
            name = a.name
            self.uses = uses
            self.howLong = howLong
        }
    }
}

public enum Mood: String, Codable, CaseIterable, Sendable {
    case healthy, tired, sick, verySick = "very-sick", sleeping
}

public struct Diagnosis: Codable, Equatable, Sendable {
    public enum Verdict: String, Codable, Sendable { case problem, healthy, unsure }
    public var verdict: Verdict
    public var mood: Mood
    public var headline: String
    public var detail: String
    /// The one answer. `nil` when nothing is wrong or there was too little to go on.
    public var lead: Finding?
    public var others: [Finding]
    public var checkedAndFine: [String]
    public var couldNotCheck: [String]
    /// What to stack on the bunny, biggest first.
    public var pile: [Load] = []
}

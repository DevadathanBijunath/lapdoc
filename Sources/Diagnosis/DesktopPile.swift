import Foundation

/// What the bunny on the desktop carries and says.
public struct DesktopPile: Equatable, Sendable {
    public static let most = 4
    public var apps: [Load]
    public var mood: Mood
    /// One line, shown only when asked for or when something changed.
    public var line: String
    /// It is urgent, and one of these apps is what the check blames. Only then does the bunny come:
    /// otherwise there is nothing to kick.
    public private(set) var isWorthAVisit = false

    public init(_ m: Measurements) {
        let d = Diagnoser.diagnose(m)
        mood = d.mood
        apps = Array(Diagnoser.loads(m).filter(\.canBeKicked).prefix(Self.most))
        line = Self.line(m, d, biggest: apps.first)
        if let blamed = d.lead?.app {
            isWorthAVisit = d.isUrgent && apps.contains { $0.id == blamed.id }
        }
    }

    private static func line(_ m: Measurements, _ d: Diagnosis, biggest: Load?) -> String {
        guard m.apps != nil, m.memory != nil else { return "I couldn't read which apps are open." }
        guard let app = biggest else { return "None of your apps is taking much right now." }

        // An app is only blamed when the check itself blames it.
        if let lead = d.lead, lead.isProblem {
            let headline = d.answer.headline
            guard lead.app?.id == app.id, lead.confidence >= .likely else {
                return "\(headline). Open LapDoc to see why."
            }
            return headline.contains(app.name)
                ? "\(headline)." : "\(headline). \(app.name) is the biggest part of it."
        }
        let what =
            app.isBusy
            ? "\(app.name) is working hard: \(app.amount)."
            : "\(app.name) holds the most memory of these: \(app.amount)."
        // Only said when everything could be checked.
        let isCoping = d.verdict == .healthy && d.couldNotCheck.isEmpty
        return isCoping ? what + " Your Mac is coping." : what
    }
}

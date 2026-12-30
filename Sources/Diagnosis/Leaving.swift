import Foundation

/// An app that was asked to quit. Nothing here can close it: it only decides what may be said and shown.
/// The bunny kicks when, and only when, this says `closed`.
public struct Leaving: Equatable, Sendable {
    public enum News: Equatable, Sendable { case closed, stillOpen }
    /// How long to wait before saying it is still open, and how long to go on watching after that.
    public static let patience = 8.0, watch = 180.0
    public let id: String, name: String
    private let since: Double
    private var told = false, over = false
    public init(id: String, name: String, at time: Double) { self.id = id; self.name = name; since = time }
    public var isOver: Bool { over }

    /// `wasAsked` is false when macOS would not even pass the request on. Gives each piece of news once.
    public mutating func see(isOpen: Bool, wasAsked: Bool = true, at time: Double) -> News? {
        guard !over else { return nil }
        if !isOpen { over = true; return .closed }
        if time - since >= Self.watch || !wasAsked { over = true }
        if !told, over || time - since >= Self.patience { told = true; return .stillOpen }
        return nil
    }
}

/// What the bunny on the desktop carries and says.
public struct DesktopPile: Equatable, Sendable {
    public var apps: [Load]
    public var mood: Mood
    /// One line, shown only when asked for or when something changed.
    public var line: String
    public static let most = 4
    /// It is urgent, and one of these apps is what the check blames. Only then does the bunny come: otherwise there is nothing to kick.
    public private(set) var isWorthAVisit = false

    public init(_ m: Measurements) {
        let d = Diagnoser.diagnose(m)
        mood = d.mood
        apps = Array(Diagnoser.loads(m).filter(\.canBeKicked).prefix(Self.most))
        let ids = apps.map(\.id)
        isWorthAVisit = d.isUrgent && (d.lead?.app.map { ids.contains($0.id) } ?? false)
        guard m.apps != nil, m.memory != nil else { line = "I couldn't read which apps are open."; return }
        guard let top = apps.first else { line = "None of your apps is taking much right now."; return }
        // An app is only blamed when the check itself blames it.
        if let lead = d.lead, lead.weight >= Diagnoser.Limit.problem {
            if lead.app?.id == top.id, lead.confidence >= .likely { line = "\(d.answer.headline)." + (d.answer.headline.contains(top.name) ? "" : " \(top.name) is the biggest part of it.") }
            else { line = "\(d.answer.headline). Open LapDoc to see why." }
            return
        }
        let calm = d.verdict == .healthy && d.couldNotCheck.isEmpty ? " Your Mac is coping." : ""      // only said when it was checked
        line = (top.isBusy ? "\(top.name) is working hard: \(top.amount)." : "\(top.name) holds the most memory of these: \(top.amount).") + calm
    }
}

extension Load {
    /// Only an ordinary open app that can be asked to quit. Never a part of macOS, a program without a window, or the disk.
    public var canBeKicked: Bool {
        guard kind == .app, case .quitApp(let id, _) = fix.action else { return false }
        return !Self.never.contains(id)
    }
    static let never: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow", "com.apple.systemuiserver", "com.apple.controlcenter", "com.apple.notificationcenterui", "com.apple.WindowManager"]
}

import Foundation

/// The answer as a person should meet it: one problem first, then what else, then the small print.
/// Nothing from the diagnosis is dropped. It is only put where it can be opened.
public struct Answer: Equatable, Sendable {
    public var headline: String
    /// Short, and always shown.
    public var reason: String
    /// Shown without a click whenever the main answer could be wrong.
    public var doubt: String?
    /// The main step. An `advice` step is something to do, so it has no button of its own.
    public var fix: Fix?
    /// Other real problems, one entry for each app.
    public var more: [Topic]
    public var details: Details

    public struct Topic: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var reasons: [String]
        public var fixes: [Fix]
    }
    public struct Details: Equatable, Sendable {
        /// The full evidence for the main answer, and how sure it is.
        public var why: [String]
        public var sureness: String?
        /// Things that are not a problem by themselves.
        public var tips: [Topic]
        public var fine: [String], missing: [String]
    }
}

extension Confidence {
    public var sentence: String {
        switch self {
        case .sure: "I'm sure this is slowing it down."
        case .likely: "This is probably the main reason."
        case .maybe: "This could be the reason, but I'm not certain."
        }
    }
}

extension Diagnosis {
    public var answer: Answer {
        let isProblem = { (f: Finding) in f.weight >= Diagnoser.Limit.problem }
        // Everything about the main app belongs to the main answer, so it is never listed again below.
        let mine = lead.map { l in others.filter { $0.app != nil && $0.app?.id == l.app?.id } } ?? []
        var groups: [[Finding]] = []
        for f in others where !mine.contains(f) {
            if let id = f.app?.id, let i = groups.firstIndex(where: { $0[0].app?.id == id }) { groups[i].append(f) } else { groups.append([f]) }
        }
        let problems = groups.filter { $0.contains(where: isProblem) }, notes = groups.filter { !$0.contains(where: isProblem) }

        let parts = detail.range(of: ". ").map { [String(detail[..<$0.lowerBound]) + ".", String(detail[$0.upperBound...])] } ?? [detail]
        let blind = couldNotCheck.contains { ["Memory", "Processor", "Open apps"].contains($0) }
        let doubt: String? = if let lead {
            lead.confidence == .maybe ? lead.confidence.sentence : blind ? "I couldn't check everything, so there may be another reason." : nil
        } else { verdict == .healthy && !couldNotCheck.isEmpty ? "I couldn't check everything." : nil }

        return Answer(
            headline: headline,
            reason: lead.map { Self.reason($0, mine.filter(isProblem)) } ?? parts[0],
            doubt: doubt, fix: lead?.fix, more: problems.map(Self.topic),
            details: .init(why: lead.map { l in l.evidence + mine.flatMap { $0.evidence + ($0.fix.action == .advice ? [$0.fix.title] : []) } } ?? Array(parts.dropFirst()),
                           sureness: lead?.confidence.sentence, tips: notes.map(Self.topic), fine: checkedAndFine, missing: couldNotCheck))
    }

    /// "Safari is using about 3.2 GB of memory and has a lot open."
    static func reason(_ lead: Finding, _ same: [Finding]) -> String {
        guard let app = lead.app else { return lead.evidence.first ?? "" }
        let all = [lead] + same, uses = all.compactMap { $0.app?.uses }
        guard !uses.isEmpty else { return lead.evidence.first ?? "" }
        var does = "is using about " + uses.joined(separator: " and ")
        if uses.count < all.count { does += (uses.count == 1 ? " and " : ", and ") + "has a lot open" }
        return (["\(lead.title.contains(app.name) ? "It" : app.name) \(does)."] + all.compactMap { $0.app?.howLong }).joined(separator: " ")
    }

    static func topic(_ group: [Finding]) -> Answer.Topic {
        let first = group[0]
        var fixes: [Fix] = []
        for f in group where !fixes.contains(f.fix) { fixes.append(f.fix) }
        let title = group.count > 1 ? "\(first.app?.name ?? first.title): \(group.count) things" : first.title
        return .init(id: first.app.map { "app:" + $0.id } ?? first.cause.rawValue, title: title,
                     reasons: group.flatMap(\.evidence) + (first.confidence == .maybe && first.weight >= Diagnoser.Limit.problem ? ["I'm not certain this is slowing it down."] : []),
                     fixes: fixes)
    }
}

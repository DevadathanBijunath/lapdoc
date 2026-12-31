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
        public var fine: [String]
        public var missing: [String]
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

extension Finding {
    var isProblem: Bool { weight >= Diagnoser.Limit.problem }
}

extension Diagnosis {
    public var answer: Answer {
        // Everything about the main app belongs to the main answer, so it is never listed again below.
        let sameApp = others.filter { $0.app != nil && $0.app?.id == lead?.app?.id }
        let groups = Self.groupedByApp(others.filter { !sameApp.contains($0) })
        let problems = groups.filter { $0.contains(where: \.isProblem) }
        let tips = groups.filter { !$0.contains(where: \.isProblem) }

        // Without a problem, `detail` is one sentence to show and maybe more to open.
        let sentences = Self.firstSentenceAndRest(detail)
        var why = Array(sentences.dropFirst())
        if let lead {
            why = lead.evidence
            for finding in sameApp {
                why += finding.evidence
                if finding.fix.action == .advice { why.append(finding.fix.title) }
            }
        }
        return Answer(
            headline: headline,
            reason: lead.map { Self.reason($0, sameApp.filter(\.isProblem)) } ?? sentences[0],
            doubt: doubt,
            fix: lead?.fix,
            more: problems.map(Self.topic),
            details: .init(
                why: why, sureness: lead?.confidence.sentence, tips: tips.map(Self.topic),
                fine: checkedAndFine, missing: couldNotCheck))
    }

    private var doubt: String? {
        guard let lead else {
            return verdict == .healthy && !couldNotCheck.isEmpty ? "I couldn't check everything." : nil
        }
        if lead.confidence == .maybe { return lead.confidence.sentence }
        let missedSomethingBig = couldNotCheck.contains { ["Memory", "Processor", "Open apps"].contains($0) }
        return missedSomethingBig ? "I couldn't check everything, so there may be another reason." : nil
    }

    private static func groupedByApp(_ findings: [Finding]) -> [[Finding]] {
        var groups: [[Finding]] = []
        for finding in findings {
            if let id = finding.app?.id, let i = groups.firstIndex(where: { $0[0].app?.id == id }) {
                groups[i].append(finding)
            } else {
                groups.append([finding])
            }
        }
        return groups
    }

    private static func firstSentenceAndRest(_ text: String) -> [String] {
        guard let end = text.range(of: ". ") else { return [text] }
        return [text[..<end.lowerBound] + ".", String(text[end.upperBound...])]
    }

    /// "Safari is using about 3.2 GB of memory and has a lot open."
    static func reason(_ lead: Finding, _ sameApp: [Finding]) -> String {
        let all = [lead] + sameApp
        let uses = all.compactMap { $0.app?.uses }
        guard let app = lead.app, !uses.isEmpty else { return lead.evidence.first ?? "" }
        var does = "is using about " + uses.joined(separator: " and ")
        if uses.count < all.count {
            does += (uses.count == 1 ? " and " : ", and ") + "has a lot open"
        }
        let who = lead.title.contains(app.name) ? "It" : app.name
        return (["\(who) \(does)."] + all.compactMap { $0.app?.howLong }).joined(separator: " ")
    }

    /// One entry for everything about one app, or for one other thing.
    static func topic(_ group: [Finding]) -> Answer.Topic {
        let first = group[0]
        var fixes: [Fix] = []
        for finding in group where !fixes.contains(finding.fix) { fixes.append(finding.fix) }
        var reasons = group.flatMap(\.evidence)
        if first.confidence == .maybe, first.isProblem {
            reasons.append("I'm not certain this is slowing it down.")
        }
        return .init(
            id: first.app.map { "app:" + $0.id } ?? first.cause.rawValue,
            title: group.count > 1
                ? "\(first.app?.name ?? first.title): \(group.count) things" : first.title,
            reasons: reasons,
            fixes: fixes)
    }
}

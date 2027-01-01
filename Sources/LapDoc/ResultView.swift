import Diagnosis
import SwiftUI

/// One headline, one short reason, one button. Everything else opens on a click.
struct ResultView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.accessibilityReduceMotion) private var still
    let d: Diagnosis
    let ask: (Fix) -> Void
    let share: () -> Void
    /// Asks before an app is forced to quit.
    let force: (Model.Stuck) -> Void
    @State private var showMore = false
    @State private var showDetails = false
    @State private var open: String?

    var body: some View {
        let a = d.answer
        GeometryReader { g in
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        main(a)
                        if !a.more.isEmpty { more(a.more, scroll).padding(.top, 26) }
                        links(a, scroll).padding(.top, a.more.isEmpty ? 26 : 14).id("links")
                        if showDetails {
                            DetailsView(details: a.details, ask: ask).padding(.top, 14).transition(.opacity)
                        }
                    }
                    .foregroundStyle(Look.ink)
                    .frame(maxWidth: 480, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A fixed start, so the headline doesn't move when something opens below it.
                    .padding(.top, max(44, g.size.height * 0.25))
                    .padding(.bottom, 40)
                    .padding(.leading, 24)
                    .padding(.trailing, 22)
                }
                .scrollIndicators(.automatic)
            }
        }
        .padding(.leading, -24)  // room for the panels' shadow
        .onAppear {  // `--open more` or `--open details`, for pictures
            let args = CommandLine.arguments
            guard let i = args.firstIndex(of: "--open"), args.indices.contains(i + 1) else { return }
            showDetails = args[i + 1] == "details"
            showMore = args[i + 1] == "more"
            open = showMore ? d.answer.more.last?.id : nil
        }
        .onChange(of: d) { _, _ in
            showMore = false
            showDetails = false
            open = nil
        }
    }

    @ViewBuilder private func main(_ a: Answer) -> some View {
        if model.example != nil {
            Text("Example readings, not this Mac")
                .font(.system(size: 12, weight: .medium))
                .padding(.bottom, 8)
        }
        Text(a.headline)
            .font(.system(size: 42, weight: .bold))
            .tracking(-1.1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        Text(a.reason)
            .font(.system(size: 17))
            .lineSpacing(4)
            .foregroundStyle(Look.soft)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
        if let doubt = a.doubt {
            Text(doubt)
                .font(.system(size: 15, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        if let fix = a.fix, fix.action == .advice {
            Text(fix.title)
                .font(.system(size: 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        Group {
            if let fix = a.fix, fix.action != .advice {
                Button(fix.title + "…") { ask(fix) }
            } else {
                Button("Check Again") { model.check() }
            }
        }
        .buttonStyle(MainButton())
        .keyboardShortcut(.return, modifiers: .command)
        .padding(.top, 22)
        if let note = model.note {
            Text(note)
                .font(.system(size: 14, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        if let stuck = model.stuck {
            Button("Force Quit \(stuck.name)…") { force(stuck) }
                .buttonStyle(PanelButton())
                .padding(.top, 10)
        }
    }

    // MARK: - Other problems

    private func more(_ topics: [Answer.Topic], _ scroll: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Disclosure(
                title: topics.count == 1 ? "1 more thing" : "\(topics.count) more things", isOpen: showMore,
                size: 15
            ) {
                change {
                    showMore.toggle()
                    // One alone needs no second click.
                    open = showMore && topics.count == 1 ? topics[0].id : nil
                }
                if showMore { reveal("more", scroll) }
            }
            .keyboardShortcut("e").help("Show the other problems (⌘E)")
            if showMore {
                VStack(spacing: 0) {
                    ForEach(Array(topics.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider().overlay(Look.ink.opacity(0.05)).padding(.horizontal, 16) }
                        TopicRow(
                            topic: t, isOpen: open == t.id,
                            key: i < 9 ? KeyEquivalent(Character("\(i + 1)")) : nil,
                            toggle: {
                                change { open = open == t.id ? nil : t.id }
                                reveal(t.id, scroll)
                            }, ask: ask
                        ).id(t.id)
                    }
                }
                .glass(16).padding(.top, 8).id("more").transition(.opacity)
            }
        }
    }

    // MARK: - Quiet links

    private func links(_ a: Answer, _ scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 20) {
            Disclosure(title: "Details", isOpen: showDetails, size: 13) {
                change { showDetails.toggle() }
                if showDetails { reveal("links", scroll, at: 0.1) }
            }
            .keyboardShortcut("d").help("How sure I am, tips, and what I checked (⌘D)")
            if let fix = a.fix, fix.action != .advice {
                Button("Check Again") { model.check() }.buttonStyle(LinkButton())
            }
            Button("Save as Image…", action: share)
                .buttonStyle(LinkButton())
                .keyboardShortcut("s")
        }
    }

    private func change(_ what: () -> Void) { withAnimation(still ? nil : .easeOut(duration: 0.2), what) }
    /// Scrolls only as far as needed to show what was just opened.
    private func reveal(_ id: String, _ scroll: ScrollViewProxy, at y: Double? = nil) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0.02 : 0.22)) {
            change { scroll.scrollTo(id, anchor: y.map { UnitPoint(x: 0, y: $0) }) }
        }
    }
}

/// A line of text that opens something below it.
private struct Disclosure: View {
    let title: String
    let isOpen: Bool
    let size: CGFloat
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Image(systemName: "chevron.down")
                    .font(.system(size: size * 0.68, weight: .bold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(LinkButton(size: size)).accessibilityValue(isOpen ? "Open" : "Closed")
    }
}

/// Sits on a glass panel, where another glass button would vanish.
private struct PanelButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(Look.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Look.ink.opacity(c.isPressed ? 0.18 : 0.1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct LinkButton: ButtonStyle {
    var size: CGFloat = 13
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: size, weight: .semibold))
            .foregroundStyle(Look.ink.opacity(c.isPressed ? 0.6 : 1))
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, 7).contentShape(Rectangle())
    }
}

private struct TopicRow: View {
    let topic: Answer.Topic
    let isOpen: Bool
    var side: CGFloat = 16
    /// With Command, opens this row.
    var key: KeyEquivalent?
    let toggle: () -> Void
    let ask: (Fix) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack {
                    Text(topic.title)
                        .font(.system(size: 14, weight: .medium))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Look.faint)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, side)
                .padding(.vertical, side == 0 ? 9 : 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            .keyboardShortcut(key.map { KeyboardShortcut($0) })
            if isOpen {
                TopicBody(topic: topic, ask: ask).padding(.horizontal, side).padding(.bottom, 14).transition(
                    .opacity)
            }
        }
    }
}

/// Why, and what to do about it.
private struct TopicBody: View {
    let topic: Answer.Topic
    let ask: (Fix) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(topic.reasons, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            ForEach(topic.fixes, id: \.title) { f in
                if f.action == .advice {
                    Text(f.title).fontWeight(.semibold).foregroundStyle(Look.ink).fixedSize(
                        horizontal: false, vertical: true
                    ).padding(.top, 3)
                } else {
                    Button(f.title + "…") { ask(f) }.buttonStyle(PanelButton()).padding(.top, 6)
                }
            }
        }
        .font(.system(size: 13)).lineSpacing(2).foregroundStyle(Look.soft)
    }
}

private struct DetailsView: View {
    let details: Answer.Details
    let ask: (Fix) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var open: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !details.why.isEmpty || details.sureness != nil {
                part("About this answer") {
                    if let s = details.sureness { line(s).fontWeight(.semibold) }
                    ForEach(details.why, id: \.self) { line($0) }
                }
            }
            if !details.tips.isEmpty {
                part("Small things") {
                    VStack(spacing: 0) {
                        ForEach(details.tips) { t in
                            if t.id != details.tips.first?.id { Divider().overlay(Look.ink.opacity(0.05)) }
                            TopicRow(
                                topic: t, isOpen: open == t.id, side: 0,
                                toggle: {
                                    withAnimation(still ? nil : .easeOut(duration: 0.2)) {
                                        open = open == t.id ? nil : t.id
                                    }
                                }, ask: ask)
                        }
                    }
                    .padding(.vertical, -4)
                }
            }
            if !details.fine.isEmpty { part("Checked and fine") { line(list(details.fine)) } }
            if !details.missing.isEmpty { part("Couldn't check") { line(list(details.missing)) } }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).glass(16)
    }
    private func part(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Look.faint)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func line(_ s: String) -> some View {
        Text(s).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Look.soft).fixedSize(
            horizontal: false, vertical: true)
    }
    private func list(_ s: [String]) -> String {
        ([s[0]] + s.dropFirst().map { $0.lowercased() }).joined(separator: ", ") + "."
    }
}

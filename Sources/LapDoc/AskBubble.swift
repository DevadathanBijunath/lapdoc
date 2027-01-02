import Diagnosis
import SwiftUI

/// The bunny's paper note.
struct Paper: ViewModifier {
    func body(content: Content) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 20, bottomLeadingRadius: 25, bottomTrailingRadius: 19, topTrailingRadius: 24,
            style: .continuous)
        content.foregroundStyle(Look.ink).background(Color(red: 1, green: 0.992, blue: 0.973), in: shape)
            .overlay(shape.strokeBorder(BunnyDrawing.line, lineWidth: 2.5)).environment(\.colorScheme, .light)
    }
}

/// Asked before anything is kicked out. Return is quit, Escape is keep.
struct AskBubble: View {
    enum Answer { case quit, force, keep }
    static let size = CGSize(width: 312, height: 198)
    let load: Load
    let answer: (Answer) -> Void
    @AccessibilityFocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Kick out \(load.name)?")
                .font(.system(size: 16, weight: .bold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($focused)
            Text("It uses \(load.amount). I'll ask it to quit the normal way, so save your work first.")
                .font(.system(size: 13))
                .lineSpacing(2)
                .foregroundStyle(Look.soft)
                .fixedSize(horizontal: false, vertical: true)
            Text(Quitter.forceNote)
                .font(.system(size: 13))
                .lineSpacing(2)
                .foregroundStyle(Look.soft)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Quit") { answer(.quit) }
                    .buttonStyle(NoteButton(main: true))
                    .keyboardShortcut(.defaultAction)
                Button("Force quit") { answer(.force) }
                    .buttonStyle(NoteButton())
                Button("Keep it") { answer(.keep) }
                    .buttonStyle(NoteButton())
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 14)
        .frame(width: Self.size.width, alignment: .leading)
        .modifier(Paper())
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
        .onAppear { focused = true }
    }
}

/// A note with two buttons. "No" is the strong one: a "yes" here can lose somebody's work.
struct AskNote: View {
    var title: String?
    let words: String
    let yes: String
    let no: String
    let answer: (Bool) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let title {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(words)
                .font(.system(size: 13, weight: title == nil ? .semibold : .regular))
                .lineSpacing(2)
                .foregroundStyle(title == nil ? Look.ink : Look.soft)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(no) { answer(false) }.buttonStyle(NoteButton(main: true))
                Button(yes) { answer(true) }.buttonStyle(NoteButton())
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 14)
        .frame(width: 264, alignment: .leading)
        .modifier(Paper())
        .accessibilityElement(children: .contain)
    }
}

struct NoteButton: ButtonStyle {
    var main = false
    func makeBody(configuration c: Configuration) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 13, bottomLeadingRadius: 17, bottomTrailingRadius: 13, topTrailingRadius: 16,
            style: .continuous)
        c.label.font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(main ? .white : Look.ink)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .background(main ? BunnyDrawing.line : .white, in: shape)
            .overlay(shape.strokeBorder(BunnyDrawing.line, lineWidth: 2))
            .contentShape(shape)
            .offset(y: c.isPressed ? 1.5 : 0)
    }
}

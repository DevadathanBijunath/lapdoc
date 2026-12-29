import SwiftUI

/// Flat paper and one blue pencil, to match the bunny. The bunny is white, so the paper never is.
enum Look {
    static let paper = Color(red: 0.953, green: 0.937, blue: 0.902)     // #F3EFE6
    static let ink = Color(red: 0.118, green: 0.169, blue: 0.361)       // the bunny's blue, a little darker for reading
    static let soft = ink.opacity(0.84)
    static let faint = ink.opacity(0.72)
    static let accent = Color(red: 0.596, green: 0.333, blue: 0.031)    // the caramel ear, darkened for small text
}

extension View {
    /// Real Liquid Glass on macOS 26, a frosted panel before that.
    @ViewBuilder func glass(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) { glassEffect(.regular.tint(.white.opacity(0.35)), in: shape) }
        else { background(.white.opacity(0.6), in: shape).overlay(shape.strokeBorder(.white)) }
    }
}

struct MainButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(BunnyDrawing.line.opacity(c.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(Look.ink.opacity(c.isPressed ? 0.6 : 1))
            .padding(.horizontal, 15).padding(.vertical, 8).glass(17).contentShape(Capsule())
    }
}

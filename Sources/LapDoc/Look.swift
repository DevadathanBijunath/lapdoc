import SwiftUI

/// One blue pencil on flat colour, to match the bunny. The bunny is white, so nothing behind it ever is.
enum Look {
    // The bunny's blue, a little darker for reading.
    static let ink = Color(red: 0.118, green: 0.169, blue: 0.361)
    static let soft = ink.opacity(0.84)
    static let faint = ink.opacity(0.72)
}

extension View {
    /// Real Liquid Glass on macOS 26, a frosted panel before that.
    @ViewBuilder func glass(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular.tint(.white.opacity(0.35)), in: shape)
        } else {
            background(.white.opacity(0.6), in: shape).overlay(shape.strokeBorder(.white))
        }
    }
}

struct MainButton: ButtonStyle {
    /// On the night sky a blue button would vanish.
    var night = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(night ? Look.ink : .white)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(
                (night ? BunnyDrawing.caramel : BunnyDrawing.line).opacity(c.isPressed ? 0.8 : 1),
                in: Capsule()
            )
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(
            Look.ink.opacity(c.isPressed ? 0.6 : 1)
        )
        .padding(.horizontal, 15).padding(.vertical, 8).glass(17).contentShape(Capsule())
    }
}

import SwiftUI

enum Look {
    static let sageLight = Color(red: 0.898, green: 0.941, blue: 0.925)
    static let sage = Color(red: 0.773, green: 0.851, blue: 0.827)
    static let paper = Color(red: 0.969, green: 0.957, blue: 0.925)
    static let ink = Color(red: 0.133, green: 0.184, blue: 0.173)
    static let soft = ink.opacity(0.80)
    static let faint = ink.opacity(0.70)
    static let accent = Color(red: 0.525, green: 0.294, blue: 0.110)   // the caramel ear, darkened so small text stays readable
}

/// Soft light behind the character. Drawn once, never animated: this app must not slow a slow Mac.
struct Backdrop: View {
    let lightAt: UnitPoint
    var reach: CGFloat = 520
    var body: some View {
        ZStack {
            LinearGradient(colors: [Look.sageLight, Look.sage], startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: lightAt, startRadius: 0, endRadius: reach)
        }
    }
}

extension View {
    /// Real Liquid Glass on macOS 26, a frosted panel before that.
    @ViewBuilder func glass(_ radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) { glassEffect(.regular.tint(Look.paper.opacity(0.55)), in: shape) }
        else { background(Look.paper.opacity(0.75), in: shape).overlay(shape.strokeBorder(.white.opacity(0.7))) }
    }
}

struct MainButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 14, weight: .semibold)).foregroundStyle(Look.paper)
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(Look.ink.opacity(c.isPressed ? 0.8 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: .medium)).foregroundStyle(Look.ink.opacity(c.isPressed ? 0.6 : 1))
            .padding(.horizontal, 15).padding(.vertical, 8).glass(17).contentShape(Capsule())
    }
}

import BunnyMotion
import Diagnosis
import SwiftUI

/// The place the bunny lives in. Flat inks, like a two-colour print, and it changes with the answer.
enum Scenery: Equatable {
    case night, day, fever, fog

    init(_ phase: Model.Phase) {
        switch phase {
        case .ready: self = .night
        case .checking: self = .day
        case .done(let d): self = Scenery(d)
        }
    }
    init(_ d: Diagnosis) { self = d.verdict == .problem ? .fever : d.verdict == .healthy ? .day : .fog }

    var sky: Color {
        switch self {
        case .night: Color(red: 0.141, green: 0.196, blue: 0.424)
        case .day: Color(red: 0.733, green: 0.847, blue: 0.957)
        case .fever: Color(red: 0.976, green: 0.812, blue: 0.753)
        case .fog: Color(red: 0.835, green: 0.859, blue: 0.918)
        }
    }
    var ground: Color {
        switch self {
        case .night: Color(red: 0.106, green: 0.153, blue: 0.345)
        case .day: Color(red: 0.612, green: 0.773, blue: 0.918)
        case .fever: Color(red: 0.949, green: 0.690, blue: 0.624)
        case .fog: Color(red: 0.745, green: 0.784, blue: 0.871)
        }
    }
    var ink: Color { self == .night ? .white : Look.ink }
}

/// The ground.
struct Hill: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.height * 0.80))
        p.addCurve(
            to: CGPoint(x: r.width, y: r.height * 0.86),
            control1: CGPoint(x: r.width * 0.3, y: r.height * 0.745),
            control2: CGPoint(x: r.width * 0.62, y: r.height * 0.87))
        p.addLine(to: CGPoint(x: r.width, y: r.height))
        p.addLine(to: CGPoint(x: 0, y: r.height))
        p.closeSubpath()
        return p
    }
}

/// Sky, ground, and at night the stars and the moon.
struct SceneryView: View {
    let scenery: Scenery
    /// Where the stars are, as parts of the width and height, and how big.
    private static let stars: [(Double, Double, Double)] = [
        (0.06, 0.16, 5), (0.15, 0.34, 3), (0.24, 0.12, 4), (0.36, 0.27, 6), (0.47, 0.09, 3), (0.58, 0.2, 4),
        (0.69, 0.1, 5), (0.94, 0.42, 4), (0.78, 0.44, 3), (0.9, 0.62, 3), (0.41, 0.49, 3), (0.05, 0.53, 4),
    ]

    var body: some View {
        ZStack {
            scenery.sky
            Canvas { c, size in
                drawStars(c, size)
                drawMoon(c, size)
            }
            .opacity(scenery == .night ? 1 : 0)
            .offset(y: scenery == .night ? 0 : 60)
            Hill().fill(scenery.ground)
        }
        .accessibilityHidden(true)
    }
    /// Little hand-drawn crosses.
    private func drawStars(_ c: GraphicsContext, _ size: CGSize) {
        let pencil = Pencil()
        for (i, (x, y, r)) in Self.stars.enumerated() {
            for turn in [0.2, 0.2 + .pi / 2] {
                let p = Point(x * size.width, y * size.height)
                let d = Point(cos(turn), sin(turn)) * r
                let line = smooth([p - d, p, p + d], closed: false, 4)
                fill(c, pencil.strokes(line, seed: 90 + i, width: 2.2, frame: 0), .white.opacity(0.75))
            }
        }
    }
    /// A disc with a round bite taken out.
    private func drawMoon(_ c: GraphicsContext, _ size: CGSize) {
        let m = Point(size.width * 0.86, size.height * 0.105)
        var bite = Path(CGRect(origin: .zero, size: size))
        bite.addEllipse(in: CGRect(x: m.x - 50, y: m.y - 42, width: 62, height: 62))
        var c = c
        c.clip(to: bite, style: FillStyle(eoFill: true))
        fill(c, [smooth(oval(m, 34, 34), closed: true)], BunnyDrawing.caramel)
    }
    private func fill(_ c: GraphicsContext, _ strokes: [[Point]], _ color: Color) {
        for s in strokes {
            var p = Path()
            p.addLines(s.map { CGPoint(x: $0.x, y: $0.y) })
            p.closeSubpath()
            c.fill(p, with: .color(color))
        }
    }
}

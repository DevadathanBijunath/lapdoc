import BunnyMotion
import SwiftUI

/// Every mood and movement on one sheet, for checking the drawing: `--bunny-sheet file.png`.
struct BunnySheet: View {
    static let shots: [(Bunny.Mood, Move?, Double)] =
        Bunny.Mood.allCases.map { ($0, nil, 1.2) } + [
            (.healthy, .binky, 0.36), (.healthy, .binky, 0.55), (.healthy, .binky, 0.86),
            (.healthy, .hop, 0.25), (.healthy, .look, 0.7),
            (.healthy, .earFlick, 0.12), (.healthy, .groom, 1.0), (.healthy, .thump, 0.1),
            (.healthy, .boop, 0.15), (.healthy, .wave, 0.9),
            (.tired, .yawn, 1.1), (.tired, .nod, 1.6), (.sick, .sneeze, 1.05), (.sick, .sneeze, 1.22),
            (.sick, .shiver, 0.5),
            (.verySick, .peek, 0.7), (.verySick, .sigh, 1.1), (.sleeping, .stir, 0.5),
            (.sleeping, .dream, 0.35),
        ]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(300), spacing: 0), count: 5), spacing: 0) {
            ForEach(Self.shots.indices, id: \.self) { i in cell(Self.shots[i]) }
            Canvas { c, s in
                let b = Bunny(rand: { 0.6 })
                b.pull(Point(90, -150))
                for _ in 0..<40 { b.step(1.0 / 60) }
                paint(b, c, s)
            }.frame(width: 300, height: 330)
        }
        .frame(width: 1500).background(Scenery.day.sky)
    }
    private func cell(_ s: (Bunny.Mood, Move?, Double)) -> some View {
        Canvas { c, size in
            let b = Bunny(mood: s.0, rand: { 0.6 })
            if let m = s.1 { b.play(m) }
            for _ in 0..<Int(s.2 * 60) { b.step(1.0 / 60) }
            paint(b, c, size)
        }
        .frame(width: 300, height: 330)
        .overlay(alignment: .bottom) {
            Text(s.1.map { "\($0.rawValue) \(s.2)" } ?? s.0.rawValue).font(.system(size: 13)).foregroundStyle(
                Look.ink
            ).padding(6)
        }
    }
    private func paint(_ b: Bunny, _ c: GraphicsContext, _ s: CGSize) {
        var c = c
        c.translateBy(x: s.width / 2, y: s.height * 0.86)
        c.scaleBy(x: 0.6, y: 0.6)
        BunnyDrawing(b: b, pencil: Pencil(), c: c).draw()
    }
}

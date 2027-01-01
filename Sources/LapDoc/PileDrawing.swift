import BunnyMotion
import Diagnosis
import SwiftUI

/// The things on the bunny, each like a sticker with a pencil line round it.
@MainActor struct PileDrawing {
    let pile: Pile
    let loads: [String: Load]
    let pencil: Pencil
    let frame: Int
    let c: GraphicsContext
    var named = true
    var wholeNames = false
    /// Which things to draw; the desktop bunny draws what flies in a window of its own.
    var shows: (Pile.Item) -> Bool = { _ in true }
    /// Points per unit when the names go on paper slips, and whether those go on the left.
    var slips: (scale: Double, left: Bool)?
    /// Things above this height fade in.
    var ceiling: Double?

    func draw() {
        for (i, item) in pile.items.enumerated() where item.phase != .waiting && shows(item) {
            guard let load = loads[item.id] else { continue }
            var c = c
            c.opacity = item.alpha * (ceiling.map { min(1, max(0, (item.at.y - $0) / 120)) } ?? 1)
            if named, item.phase != .leaving {
                label(load, item, c, lift: i == 0 && item.phase == .stacked ? item.half * 0.3 : 0)
            }
            c.translateBy(x: item.at.x, y: item.at.y)
            c.rotate(by: .radians(item.angle))
            c.scaleBy(x: item.scale, y: item.scale)
            sticker(load, item.half, c)
            ink(outline(item.half), 110 + i * 5, c, closed: true)
        }
    }
    /// The picture with its shadow. `h` is half its size, here and below.
    private func sticker(_ load: Load, _ h: Double, _ c: GraphicsContext) {
        let square = CGRect(x: -h, y: -h, width: h * 2, height: h * 2)
        let shape = Path(roundedRect: square, cornerRadius: h * 0.46, style: .continuous)
        c.fill(shape.offsetBy(dx: 5, dy: 5), with: .color(BunnyDrawing.line.opacity(0.22)))
        if let icon = Icons.image(for: load) {
            c.draw(icon, in: square)
        } else if load.kind == .disk {
            drive(h, c, shape)
        } else {
            box(h, c, shape)
        }
    }

    /// Where something hit the edge: white scratches with a pencil line in them. `px` is one point in units.
    func cracks(px: Double) {
        for k in pile.cracks {
            var c = c
            c.opacity = k.alpha
            var p = Path()
            for r in k.rays { p.addLines(r.map { CGPoint(x: $0.x, y: $0.y) }) }
            for (w, color) in [(5.0, Color.white), (1.6, BunnyDrawing.line)] {
                c.stroke(
                    p, with: .color(color),
                    style: StrokeStyle(lineWidth: w * px, lineCap: .round, lineJoin: .round))
            }
        }
    }
    /// How far the whole picture jumps after a hard hit.
    static func jolt(_ pile: Pile, _ t: Double) -> CGPoint {
        let s = pile.shake * pile.shake
        return s > 0 ? CGPoint(x: sin(t * 83) * 13 * s, y: cos(t * 71) * 11 * s) : .zero
    }

    private func outline(_ h: Double) -> [Point] {
        let k = h * 0.8
        let m = h * 0.985
        return smooth(
            [
                [-k * 0.6, -m], [k * 0.6, -m], [k, -k * 1.1], [m, -k * 0.6], [m, k * 0.6], [k, k * 1.1],
                [k * 0.6, m], [-k * 0.6, m], [-k, k * 1.1], [-m, k * 0.6], [-m, -k * 0.6], [-k, -k * 1.1],
            ], closed: true, 5)
    }
    private func ink(
        _ p: [Point], _ seed: Int, _ c: GraphicsContext, _ width: Double = Pencil.width, closed: Bool = false
    ) {
        var out = Path()
        for s in pencil.strokes(p, seed: seed, width: width, closed: closed, frame: frame) {
            out.addLines(s.map { CGPoint(x: $0.x, y: $0.y) })
            out.closeSubpath()
        }
        c.fill(out, with: .color(BunnyDrawing.line))
    }
    /// A program without an icon comes in a cardboard box.
    private func box(_ h: Double, _ c: GraphicsContext, _ p: Path) {
        c.fill(p, with: .color(BunnyDrawing.caramel))
        c.fill(
            Path(CGRect(x: -h * 0.16, y: -h, width: h * 0.32, height: h * 0.8)),
            with: .color(.white.opacity(0.75)))
        ink(
            smooth([[-h * 0.95, -h * 0.28], [0, -h * 0.24], [h * 0.95, -h * 0.29]], closed: false), 160, c,
            2.6)
        ink(
            smooth([[-h * 0.6, h * 0.35], [-h * 0.42, h * 0.5], [-h * 0.6, h * 0.65]], closed: false), 161, c,
            2.6)
        ink(smooth([[-h * 0.28, h * 0.66], [h * 0.1, h * 0.65]], closed: false), 162, c, 2.6)
    }
    /// A drawer so full that paper sticks out.
    private func drive(_ h: Double, _ c: GraphicsContext, _ p: Path) {
        c.fill(p, with: .color(BunnyDrawing.ice))
        for (x, t) in [(-0.45, -0.1), (0.02, 0.06), (0.42, 0.14)] {
            var q = c
            q.translateBy(x: h * x, y: -h * 0.42)
            q.rotate(by: .radians(t))
            let r = CGRect(x: -h * 0.24, y: -h * 0.4, width: h * 0.48, height: h * 0.8)
            q.fill(Path(r), with: .color(.white))
            ink(smooth([[r.minX, r.maxY], [r.minX, r.minY]], closed: false), 171, q, 2.2)
            ink(smooth([[r.minX, r.minY], [r.maxX, r.minY]], closed: false), 172, q, 2.2)
            ink(smooth([[r.maxX, r.minY], [r.maxX, r.maxY]], closed: false), 173, q, 2.2)
        }
        var low = c
        low.clip(to: p)
        low.fill(
            Path(CGRect(x: -h, y: -h * 0.05, width: h * 2, height: h * 1.1)), with: .color(BunnyDrawing.ice))
        ink(
            smooth([[-h * 0.97, -h * 0.05], [0, -h * 0.02], [h * 0.97, -h * 0.05]], closed: false), 174, c, 3)
        ink(smooth([[-h * 0.25, h * 0.42], [0, h * 0.5], [h * 0.25, h * 0.42]], closed: false), 175, c, 3)
    }

    /// The name next to it, on a paper slip on the desktop. The lowest thing's name sits a little higher.
    private func label(_ load: Load, _ item: Pile.Item, _ c: GraphicsContext, lift: Double) {
        guard item.landed, item.phase == .stacked else { return }
        let gap = item.half * 1.08 + 12
        if let slips {
            guard let (image, size) = Icons.slip(for: load) else { return }
            let w = size.width / slips.scale
            let h = size.height / slips.scale
            let x = slips.left ? item.at.x - gap - w : item.at.x + gap
            return c.draw(image, in: CGRect(x: x, y: item.at.y - h / 2, width: w, height: h))
        }
        guard let (image, size) = Icons.label(for: load, whole: wholeNames) else { return }
        let y = item.at.y - size.height / 2 - lift
        c.draw(image, in: CGRect(x: item.at.x + gap, y: y, width: size.width, height: size.height))
    }
}
